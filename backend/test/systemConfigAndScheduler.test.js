import assert from 'node:assert/strict';
import test from 'node:test';
import Fastify from 'fastify';
import jwt from '@fastify/jwt';
import rateLimit from '@fastify/rate-limit';
import adminRoutes from '../src/routes/adminRoutes.js';
import { msUntilNextRun, timeWindowKey } from '../src/services/inventoryExpiryScheduler.js';

async function buildTestApp() {
  const app = Fastify();
  await app.register(rateLimit, { global: false, max: 100, timeWindow: '1 minute' });
  await app.register(jwt, { secret: 'test-secret' });
  app.decorate('authSessions', { has: async () => true, touch: async () => {} });
  app.decorate('prisma', {
    systemConfig: {
      findMany: async () => [],
    },
  });
  await app.register(adminRoutes, { prefix: '/admin' });
  return app;
}

test('system-configs endpoints reject store admins and store staff', async () => {
  const app = await buildTestApp();
  const storeAdminToken = app.jwt.sign({
    id: 12,
    role: 2,
    storeId: 5,
    phone: '13300000000',
    jti: 'store-admin-session',
  });
  const superAdminToken = app.jwt.sign({
    id: 1,
    role: 0,
    storeId: null,
    phone: '13000000000',
    jti: 'super-admin-session',
  });

  for (const [method, url] of [
    ['GET', '/admin/system-configs'],
    ['PUT', '/admin/system-configs'],
    ['POST', '/admin/system-configs/trigger-expiry-scan'],
  ]) {
    const denied = await app.inject({
      method,
      url,
      headers: { authorization: `Bearer ${storeAdminToken}` },
      payload: method === 'PUT' ? { enable_captcha: '0' } : undefined,
    });
    assert.equal(denied.statusCode, 403, `${method} ${url} should reject store admin`);
  }

  const allowed = await app.inject({
    method: 'GET',
    url: '/admin/system-configs',
    headers: { authorization: `Bearer ${superAdminToken}` },
  });
  assert.equal(allowed.statusCode, 200);

  await app.close();
});

test('msUntilNextRun respects 00:00 and 00:30 instead of falling back to 08:00', () => {
  const base = new Date('2026-10-12T23:45:00');
  const delayMidnight = msUntilNextRun('00:00', base);
  assert.equal(delayMidnight, 15 * 60 * 1000);

  const delayHalfPast = msUntilNextRun('00:30', base);
  assert.equal(delayHalfPast, 45 * 60 * 1000);
});

test('timeWindowKey uses Asia/Shanghai calendar date for daily dedup', () => {
  // 2026-10-12 01:00:00 CST is 2026-10-11 17:00:00 UTC
  const earlyMorningCst = new Date('2026-10-11T17:00:00Z');
  assert.equal(timeWindowKey('daily', earlyMorningCst), '2026-10-12');
  assert.equal(timeWindowKey('monthly', earlyMorningCst), '2026-10');
});
