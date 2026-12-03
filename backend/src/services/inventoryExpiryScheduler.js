import { publishRobotNotificationEventSafely } from './robotNotificationService.js';
import { getSystemConfigValue } from './systemConfigService.js';

const EXPIRY_THRESHOLDS = [
  { eventCode: 'EXPIRY_REMINDER_1M', days: 30 },
  { eventCode: 'EXPIRY_REMINDER_3M', days: 90 },
  { eventCode: 'EXPIRY_REMINDER_6M', days: 180 },
];

function shanghaiYmd(date) {
  return new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Asia/Shanghai',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).format(date);
}

// eventKey 时间窗口后缀：按日/周/月去重，利用 RobotNotificationEvent.eventKey 唯一性
export function timeWindowKey(frequency, now) {
  const ymd = shanghaiYmd(now || new Date());
  const [year, month, day] = ymd.split('-').map(Number);
  if (frequency === 'weekly') {
    const localDate = new Date(Date.UTC(year, month - 1, day));
    const dayNum = localDate.getUTCDay() || 7;
    localDate.setUTCDate(localDate.getUTCDate() + 4 - dayNum);
    const yearStart = new Date(Date.UTC(localDate.getUTCFullYear(), 0, 1));
    const week = Math.ceil((((localDate - yearStart) / 86400000) + 1) / 7);
    return `${localDate.getUTCFullYear()}-W${String(week).padStart(2, '0')}`;
  }
  if (frequency === 'monthly') {
    return `${year}-${String(month).padStart(2, '0')}`;
  }
  // daily (default)
  return ymd;
}

function dateOnly(d) {
  if (!d) return '-';
  return new Date(d).toISOString().slice(0, 10);
}

function daysUntil(expiryDate) {
  const now = new Date();
  now.setHours(0, 0, 0, 0);
  const exp = new Date(expiryDate);
  exp.setHours(0, 0, 0, 0);
  return Math.ceil((exp - now) / 86400000);
}

/**
 * Run expiry reminder checks for all active batches.
 * Reads `expiry_reminder_frequency` config (daily/weekly/monthly).
 * Uses eventKey dedup so same batch+threshold+window fires only once.
 */
export async function runExpiryReminderScan(prisma, logger = console) {
  const frequency = (await getSystemConfigValue(prisma, 'expiry_reminder_frequency')) || 'daily';
  const windowKey = timeWindowKey(frequency);

  const now = new Date();
  const maxDays = 180;
  const maxExpiryDate = new Date(now.getTime() + maxDays * 86400000);

  // Only batches with quantity > 0 and expiry date within 6 months
  const batches = await prisma.e6PharmacyInventoryBatch.findMany({
    where: {
      expiryDate: { lte: maxExpiryDate, gte: now },
      quantity: { gt: 0 },
    },
    include: {
      product: { select: { id: true, name: true, productCode: true, specification: true, manufacturer: true, unit: true, retailPrice: true } },
      store: { select: { id: true, name: true } },
    },
  });

  logger.info?.(`[ExpiryScheduler] Found ${batches.length} active batches within 6 months`);

  let fired = 0;
  for (const batch of batches) {
    const days = daysUntil(batch.expiryDate);
    const priceStr = batch.product?.retailPrice !== null && batch.product?.retailPrice !== undefined ? String(Number(batch.product.retailPrice)) : '-';

    for (const { eventCode, days: threshold } of EXPIRY_THRESHOLDS) {
      if (days > threshold) continue;

      const eventKey = `${eventCode}:${batch.id}:${windowKey}`;
      await publishRobotNotificationEventSafely(prisma, {
        eventKey,
        eventCode,
        businessId: batch.productId,
        primaryStoreId: batch.storeId,
        relatedStoreIds: [batch.storeId],
        occurredAt: now,
        variables: {
          storeName: batch.store?.name || '-',
          eventTime: now.toLocaleString('zh-CN', { hour12: false, timeZone: 'Asia/Shanghai' }),
          operatorName: '-',
          productName: batch.product?.name || '-',
          productCode: batch.product?.productCode || '-',
          specification: batch.product?.specification || '-',
          manufacturer: batch.product?.manufacturer || '-',
          price: priceStr,
          retailPrice: priceStr,
          batchNo: batch.batchNo || '-',
          inboundDate: dateOnly(batch.inboundDate),
          expiryDate: dateOnly(batch.expiryDate),
          daysLeft: String(days),
          quantity: String(Number(batch.quantity)),
          unit: batch.product?.unit || '',
          locationName: batch.locationName || '-',
        },
      }).catch((err) => logger.warn?.({ err, batchId: batch.id, eventCode }, 'Expiry reminder publish failed'));

      fired++;
      // Only send for the most urgent threshold that applies
      break;
    }
  }

  logger.info?.(`[ExpiryScheduler] Fired ${fired} expiry reminder events (window: ${windowKey})`);
  return { scanned: batches.length, fired, windowKey };
}

/**
 * Calculate milliseconds until next scheduled run time (HH:MM, e.g. "08:00").
 */
export function msUntilNextRun(timeStr, now = new Date()) {
  const match = /^(\d{1,2}):(\d{1,2})$/.exec(String(timeStr || '08:00').trim());
  const rawH = match ? Number(match[1]) : 8;
  const rawM = match ? Number(match[2]) : 0;
  const hh = Number.isInteger(rawH) && rawH >= 0 && rawH <= 23 ? rawH : 8;
  const mm = Number.isInteger(rawM) && rawM >= 0 && rawM <= 59 ? rawM : 0;
  const next = new Date(now);
  next.setHours(hh, mm, 0, 0);
  if (next <= now) next.setDate(next.getDate() + 1);
  return next - now;
}

let activeReschedule = null;

export async function rescheduleExpiryReminderScheduler() {
  if (typeof activeReschedule === 'function') {
    await activeReschedule();
  }
}

export function startExpiryReminderScheduler(fastify) {
  let timer = null;
  let closed = false;

  async function scheduleNext() {
    if (closed) return;
    if (timer) {
      clearTimeout(timer);
      timer = null;
    }
    try {
      const timeStr = (await getSystemConfigValue(fastify.prisma, 'expiry_reminder_time')) || '08:00';
      if (closed) return;
      const delay = msUntilNextRun(timeStr);
      fastify.log.info({ nextRunIn: `${Math.round(delay / 60000)} min`, time: timeStr }, '[ExpiryScheduler] Next expiry reminder run scheduled');
      timer = setTimeout(async () => {
        try {
          await runExpiryReminderScan(fastify.prisma, fastify.log);
        } catch (err) {
          fastify.log.error({ err }, '[ExpiryScheduler] Scan failed');
        }
        scheduleNext(); // schedule next day's run
      }, delay);
      timer.unref?.();
    } catch (err) {
      fastify.log.error({ err }, '[ExpiryScheduler] Failed to schedule');
    }
  }

  activeReschedule = scheduleNext;
  scheduleNext();

  fastify.addHook('onClose', async () => {
    closed = true;
    if (activeReschedule === scheduleNext) activeReschedule = null;
    if (timer) {
      clearTimeout(timer);
      timer = null;
    }
  });
}
