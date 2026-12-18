import ExcelJS from "exceljs";
import { Prisma } from "@prisma/client";
import { AppError } from "../utils/appError.js";
import { isStoreStaff } from "../constants/roles.js";
import { assertManager, businessScope, resolveBusinessStoreId } from "./permissionService.js";
import { toPositiveInt } from "../utils/validators.js";

export const CHECK_STATUS = Object.freeze({
  UNCOUNTED: 0,
  MATCH_PENDING_REVIEW: 1,
  PENDING_RECOUNT: 2,
  RECOUNT_MATCH_PENDING_REVIEW: 3,
  PENDING_ADJUSTMENT: 4,
  NEW_BATCH: 5,
  CONFIRMED: 6,
});

function roundQty(value) {
  return Math.round(Number(value || 0) * 1000) / 1000;
}

function quantity(value) {
  if (value === undefined || value === null || typeof value === "boolean" || String(value).trim() === "") {
    throw new AppError("盘点数量必须是大于等于0的数字", 400);
  }
  const result = Number(value);
  if (!Number.isFinite(result) || result < 0) throw new AppError("盘点数量必须是大于等于0的数字", 400);
  return roundQty(result);
}

function text(value) {
  return String(value ?? "").trim();
}

function normalizeCategoryCodes(value) {
  const values = Array.isArray(value) ? value : (value === undefined || value === null || value === "" ? [] : [value]);
  return [...new Set(values.map(text).filter(Boolean))].slice(0, 200);
}

function productFilter(categoryCodes, keyword = "") {
  const filter = {};
  if (categoryCodes.length) filter.categoryCode = { in: categoryCodes };
  if (keyword) filter.OR = [
    { productCode: { contains: keyword } },
    { name: { contains: keyword } },
    { barcode: { contains: keyword } },
  ];
  return filter;
}

function itemKey(productId, batchNo, locationName) {
  return `${productId}|${text(batchNo)}|${text(locationName)}`;
}

function currentSystem(item) {
  return item.recountQty !== null && item.recountQty !== undefined
    ? Number(item.recountSystemQty || 0)
    : Number(item.systemQty || 0);
}

function effectiveCount(item) {
  return item.recountQty !== null && item.recountQty !== undefined
    ? Number(item.recountQty)
    : item.firstCountQty === null || item.firstCountQty === undefined
      ? null
      : Number(item.firstCountQty);
}

function isRecountReady(item) {
  return Number(item.checkStatus || 0) === CHECK_STATUS.PENDING_RECOUNT
    && Number(item.reviewStatus || 0) === 1
    && (item.recountQty === null || item.recountQty === undefined);
}

function canEditInitialRecord(item, actor) {
  if (!actor || item.firstCountQty === null || item.firstCountQty === undefined) return false;
  if (item.recountQty !== null && item.recountQty !== undefined) return false;
  const reviewStatus = Number(item.reviewStatus || 0);
  return (reviewStatus === 0 || reviewStatus === 2) && Number(item.firstCountedBy) === Number(actor.id);
}

function canEditRecountRecord(item, actor) {
  if (!actor || item.recountQty === null || item.recountQty === undefined) return false;
  const reviewStatus = Number(item.reviewStatus || 0);
  return (reviewStatus === 0 || reviewStatus === 2) && Number(item.recountedBy) === Number(actor.id);
}

function normalizeItem(item, counted = true, actor = null) {
  const countedQty = effectiveCount(item);
  const systemQty = currentSystem(item);
  const difference = countedQty === null ? null : roundQty(countedQty - systemQty);
  const needsAdjustment = countedQty !== null && (
    difference !== 0 || Number(item.locationStatus || 0) === 1 || (Number(item.systemQty) === 0 && countedQty > 0)
  );
  const normalized = {
    id: item.id ?? null,
    checkId: item.checkId,
    storeId: item.storeId,
    productId: item.productId,
    product: item.product || null,
    price: item.price === null || item.price === undefined
      ? (item.product?.retailPrice === null || item.product?.retailPrice === undefined ? null : Number(item.product.retailPrice))
      : Number(item.price),
    batchNo: item.batchNo || "",
    systemLocationCode: item.systemLocationCode || "",
    systemLocationName: item.systemLocationName || "",
    countLocationCode: item.countLocationCode || null,
    countLocationName: item.countLocationName || null,
    systemQty: Number(item.systemQty || 0),
    firstCountQty: item.firstCountQty === null || item.firstCountQty === undefined ? null : Number(item.firstCountQty),
    firstCountedAt: item.firstCountedAt,
    firstCountedBy: item.firstCountedBy,
    recountQty: item.recountQty === null || item.recountQty === undefined ? null : Number(item.recountQty),
    recountSystemQty: item.recountSystemQty === null || item.recountSystemQty === undefined ? null : Number(item.recountSystemQty),
    recountedAt: item.recountedAt,
    recountedBy: item.recountedBy,
    locationStatus: Number(item.locationStatus || 0),
    checkStatus: Number(item.checkStatus || 0),
    reviewStatus: Number(item.reviewStatus || 0),
    reviewedBy: item.reviewedBy,
    reviewedAt: item.reviewedAt,
    remark: item.remark || "",
    counted,
    effectiveCount: countedQty,
    difference,
    needsAdjustment,
    needsRecount: isRecountReady(item),
    canEditInitial: canEditInitialRecord(item, actor),
    canEditRecount: canEditRecountRecord(item, actor),
  };
  return redactInventoryForStoreStaff(normalized, actor);
}

function redactInventoryForStoreStaff(item, actor) {
  if (!isStoreStaff(actor)) return item;
  const { systemQty, recountSystemQty, quantity, difference, ...redacted } = item;
  return redacted;
}

const productInclude = {
  select: {
    id: true, productCode: true, name: true, barcode: true,
    specification: true, dosageForm: true, manufacturer: true, categoryAttribute: true, unit: true, retailPrice: true,
  },
};

function addInventoryPrices(rows) {
  return rows.map((row) => ({
    ...row,
    price: row.product?.retailPrice === null || row.product?.retailPrice === undefined
      ? null
      : Number(row.product.retailPrice),
  }));
}

async function getCheck(prisma, actor, id) {
  const checkId = toPositiveInt(id, 0);
  if (!checkId) throw new AppError("盘点单号不正确", 400);
  const check = await prisma.ydGoodsCheck.findFirst({
    where: { id: checkId, ...businessScope(actor) },
    include: { store: { select: { id: true, name: true, code: true } } },
  });
  if (!check) throw new AppError("盘点单不存在或无权访问", 404);
  return check;
}

export async function listGoodsChecks(prisma, actor, query = {}) {
  const page = toPositiveInt(query.page, 1);
  const pageSize = Math.min(toPositiveInt(query.pageSize, 20), 100);
  const where = { ...businessScope(actor, query.storeId) };
  if (query.status !== undefined && query.status !== null && query.status !== "") {
    const parsedStatus = Number(query.status);
    if (!Number.isInteger(parsedStatus) || parsedStatus < 0 || parsedStatus > 2) {
      throw new AppError("盘点状态不正确", 400);
    }
    where.status = parsedStatus;
  }
  const [checks, total] = await Promise.all([
    prisma.ydGoodsCheck.findMany({
      where, include: { store: { select: { id: true, name: true, code: true } } },
      orderBy: { createdAt: "desc" }, skip: (page - 1) * pageSize, take: pageSize,
    }),
    prisma.ydGoodsCheck.count({ where }),
  ]);
  return {
    list: await Promise.all(checks.map(async (check) => {
      const [itemTotal, missingCount, counted, pendingRecount, confirmed, adjustment] = await Promise.all([
        prisma.ydGoodsCheckItem.count({ where: { checkId: check.id, storeId: check.storeId } }),
        countMissingCandidates(prisma, check),
        prisma.ydGoodsCheckItem.count({ where: { checkId: check.id, firstCountQty: { not: null } } }),
        prisma.ydGoodsCheckItem.count({ where: { checkId: check.id, checkStatus: CHECK_STATUS.PENDING_RECOUNT, reviewStatus: 1 } }),
        prisma.ydGoodsCheckItem.count({ where: { checkId: check.id, reviewStatus: 1 } }),
        countAdjustmentItems(prisma, check.id, check.storeId),
      ]);
      return { ...check, summary: { total: itemTotal + missingCount, counted, missing: missingCount, pendingRecount, adjustment, confirmed } };
    })),
    pagination: { page, pageSize, total, pages: Math.ceil(total / pageSize) },
  };
}

export async function createGoodsCheck(prisma, actor, payload = {}) {
  assertManager(actor);
  const storeId = await resolveBusinessStoreId(prisma, actor, payload.storeId);
  const checkName = text(payload.checkName);
  if (!checkName) throw new AppError("盘点名称不能为空", 400);
  const checkType = Number(payload.checkType || 1);
  if (!Number.isInteger(checkType) || checkType < 1 || checkType > 3) throw new AppError("盘点类型不正确", 400);
  const categoryCodes = normalizeCategoryCodes(payload.categoryCodes);
  return prisma.ydGoodsCheck.create({
    data: { storeId, checkName, checkType, categoryCodes: categoryCodes.length ? categoryCodes : null, status: 0, createdBy: Number(actor.id) },
    include: { store: { select: { id: true, name: true, code: true } } },
  });
}

function validateCheckFields(payload = {}) {
  const checkName = text(payload.checkName);
  if (!checkName) throw new AppError("盘点名称不能为空", 400);
  const checkType = Number(payload.checkType || 1);
  if (!Number.isInteger(checkType) || checkType < 1 || checkType > 3) throw new AppError("盘点类型不正确", 400);
  return { checkName, checkType, categoryCodes: normalizeCategoryCodes(payload.categoryCodes) };
}

export async function updateGoodsCheck(prisma, actor, id, payload = {}) {
  assertManager(actor);
  const check = await getCheck(prisma, actor, id);
  const { checkName, checkType, categoryCodes } = validateCheckFields(payload);
  const requestedStoreId = payload.storeId === undefined ? check.storeId : await resolveBusinessStoreId(prisma, actor, payload.storeId);
  return prisma.$transaction(async (tx) => {
    const hasItems = await tx.ydGoodsCheckItem.count({ where: { checkId: check.id } });
    if (hasItems && requestedStoreId !== check.storeId) throw new AppError("已有盘点记录，不能修改所属门店", 400);
    return tx.ydGoodsCheck.update({
      where: { id: check.id },
      data: { storeId: requestedStoreId, checkName, checkType, categoryCodes: categoryCodes.length ? categoryCodes : null },
      include: { store: { select: { id: true, name: true, code: true } } },
    });
  });
}

export async function deleteGoodsCheck(prisma, actor, id) {
  assertManager(actor);
  const check = await getCheck(prisma, actor, id);
  await prisma.$transaction(async (tx) => {
    await tx.ydGoodsCheckItem.deleteMany({ where: { checkId: check.id } });
    await tx.ydGoodsCheck.delete({ where: { id: check.id } });
  });
  return { id: check.id };
}

export async function getGoodsCheck(prisma, actor, id, query = {}) {
  const check = await getCheck(prisma, actor, id);
  if (text(query.items) === "0") {
    return { ...check, items: [], summary: null, pagination: { page: 1, pageSize: 0, total: 0, pages: 0 } };
  }
  const status = text(query.status);
  const keyword = text(query.keyword);
  const page = toPositiveInt(query.page, 1);
  const pageSize = Math.min(toPositiveInt(query.pageSize, 10), 100);
  const offset = (page - 1) * pageSize;
  const includeSummary = text(query.summary) !== "0";
  const keywordProductFilter = keyword
    ? {
      OR: [
        { productCode: { contains: keyword } },
        { name: { contains: keyword } },
        { barcode: { contains: keyword } },
      ],
    }
    : null;
  const itemBaseWhere = {
    checkId: check.id,
    storeId: check.storeId,
    ...(keywordProductFilter ? { product: keywordProductFilter } : {}),
  };
  if (status === "counted") itemBaseWhere.firstCountQty = { not: null };
  if (status === "mine") itemBaseWhere.OR = [{ firstCountedBy: Number(actor.id) }, { recountedBy: Number(actor.id) }];
  if (status === "recount") {
    itemBaseWhere.checkStatus = CHECK_STATUS.PENDING_RECOUNT;
    itemBaseWhere.reviewStatus = 1;
  }

  const [itemCount, summary] = await Promise.all([
    status === "missing" || status === "adjustment"
      ? Promise.resolve(0)
      : prisma.ydGoodsCheckItem.count({ where: itemBaseWhere }),
    includeSummary
      ? Promise.all([
        prisma.ydGoodsCheckItem.count({ where: { checkId: check.id, storeId: check.storeId } }),
        countMissingCandidates(prisma, check),
        prisma.ydGoodsCheckItem.count({ where: { checkId: check.id, firstCountQty: { not: null } } }),
        prisma.ydGoodsCheckItem.count({ where: { checkId: check.id, checkStatus: CHECK_STATUS.PENDING_RECOUNT, reviewStatus: 1 } }),
        prisma.ydGoodsCheckItem.count({ where: { checkId: check.id, OR: [{ firstCountedBy: Number(actor.id) }, { recountedBy: Number(actor.id) }] } }),
        countAdjustmentItems(prisma, check.id, check.storeId),
      ]).then(([allItemCount, missingCount, counted, pendingRecount, mine, adjustment]) => ({
        total: allItemCount + missingCount,
        counted,
        missing: missingCount,
        pendingRecount,
        adjustment,
        mine,
      }))
      : Promise.resolve(null),
  ]);

  let filteredTotal = itemCount;
  let rows = [];
  if (status === "missing") {
    filteredTotal = keyword
      ? await countMissingCandidates(prisma, check, keyword)
      : (summary ? summary.missing : await countMissingCandidates(prisma, check));
    rows = await missingCandidatePage(prisma, check, page, pageSize, keyword, actor);
  } else if (status === "adjustment") {
    filteredTotal = keyword
      ? await countAdjustmentItems(prisma, check.id, check.storeId, keyword)
      : (summary ? summary.adjustment : await countAdjustmentItems(prisma, check.id, check.storeId));
    const ids = await adjustmentItemIds(prisma, check.id, check.storeId, offset, pageSize, keyword);
    if (ids.length) {
      const found = await prisma.ydGoodsCheckItem.findMany({ where: { id: { in: ids } }, include: { product: productInclude } });
      const byId = new Map(found.map((row) => [row.id, row]));
      rows = ids.map((itemId) => byId.get(itemId)).filter(Boolean);
    }
  } else if (status === "") {
    const missingForFilter = keyword
      ? await countMissingCandidates(prisma, check, keyword)
      : (summary ? summary.missing : await countMissingCandidates(prisma, check));
    filteredTotal = itemCount + missingForFilter;
    const existingTake = offset < itemCount ? Math.min(pageSize, itemCount - offset) : 0;
    const existingRows = existingTake
      ? await prisma.ydGoodsCheckItem.findMany({
        where: itemBaseWhere,
        include: { product: productInclude },
        orderBy: [{ productId: "asc" }, { batchNo: "asc" }, { systemLocationName: "asc" }],
        skip: offset,
        take: existingTake,
      })
      : [];
    const missingTake = pageSize - existingRows.length;
    const missingOffset = Math.max(0, offset - itemCount);
    const missingRows = missingTake && missingOffset < missingForFilter
      ? await missingCandidateSlice(prisma, check, missingOffset, missingTake, keyword, actor)
      : [];
    rows = existingRows.concat(missingRows);
  } else {
    rows = await prisma.ydGoodsCheckItem.findMany({
      where: itemBaseWhere,
      include: { product: productInclude },
      orderBy: [{ productId: "asc" }, { batchNo: "asc" }, { systemLocationName: "asc" }],
      skip: offset,
      take: pageSize,
    });
  }
  const items = status === "missing"
    ? rows
    : status === ""
      ? rows.map((item) => item.__missingCandidate ? item : normalizeItem(addInventoryPrices([item])[0], true, actor))
      : addInventoryPrices(rows).map((item) => normalizeItem(item, true, actor));
  return {
    ...check,
    items,
    summary,
    pagination: { page, pageSize, total: filteredTotal, pages: Math.ceil(filteredTotal / pageSize) },
  };
}

function missingSqlWhere(check, keyword = "") {
  const categoryCodes = normalizeCategoryCodes(check.categoryCodes);
  const filters = [Prisma.sql`i.store_id = ${check.storeId}`, Prisma.sql`i.quantity > 0`];
  if (categoryCodes.length) filters.push(Prisma.sql`p.category_code IN (${Prisma.join(categoryCodes)})`);
  if (keyword) {
    const value = `%${keyword}%`;
    filters.push(Prisma.sql`(p.product_code LIKE ${value} OR p.name LIKE ${value} OR p.barcode LIKE ${value})`);
  }
  filters.push(Prisma.sql`NOT EXISTS (
    SELECT 1 FROM yd_goods_check_item c
    WHERE c.check_id = ${check.id}
      AND c.store_id = ${check.storeId}
      AND c.product_id = i.product_id
      AND c.batch_no = i.batch_no
      AND c.system_location_name = i.location_name
  )`);
  return Prisma.join(filters, " AND ");
}

async function countMissingCandidates(prisma, check, keyword = "") {
  const [row] = await prisma.$queryRaw(Prisma.sql`
    SELECT COUNT(*) AS total
    FROM e6_pharmacy_inventory_batches i
    INNER JOIN e6_pharmacy_products p ON p.id = i.product_id
    WHERE ${missingSqlWhere(check, keyword)}
  `);
  return Number(row?.total || 0);
}

async function missingCandidatePage(prisma, check, page, pageSize, keyword = "", actor = null) {
  const offset = (page - 1) * pageSize;
  return missingCandidateSlice(prisma, check, offset, pageSize, keyword, actor);
}

async function missingCandidateSlice(prisma, check, offset, pageSize, keyword = "", actor = null) {
  const rows = await prisma.$queryRaw(Prisma.sql`
    SELECT i.product_id AS productId, i.batch_no AS batchNo,
      i.location_code AS systemLocationCode, i.location_name AS systemLocationName,
      i.quantity AS systemQty, p.id AS product_id, p.product_code AS productCode, p.name,
      p.barcode, p.specification, p.dosage_form AS dosageForm, p.manufacturer,
      p.category_attribute AS categoryAttribute, p.unit, p.retail_price AS retailPrice
    FROM e6_pharmacy_inventory_batches i
    INNER JOIN e6_pharmacy_products p ON p.id = i.product_id
    WHERE ${missingSqlWhere(check, keyword)}
    ORDER BY i.product_id ASC, i.batch_no ASC, i.location_name ASC
    LIMIT ${pageSize} OFFSET ${offset}
  `);
  return rows.map((row) => ({
    ...normalizeItem({
      checkId: check.id,
      storeId: check.storeId,
      productId: Number(row.productId),
      product: {
        id: Number(row.product_id), productCode: row.productCode, name: row.name, barcode: row.barcode,
        specification: row.specification, dosageForm: row.dosageForm, manufacturer: row.manufacturer,
        categoryAttribute: row.categoryAttribute, unit: row.unit, retailPrice: row.retailPrice,
      },
      batchNo: row.batchNo,
      systemLocationCode: row.systemLocationCode || "",
      systemLocationName: row.systemLocationName || "",
      systemQty: row.systemQty,
      firstCountQty: null,
      checkStatus: CHECK_STATUS.UNCOUNTED,
    }, false, actor),
    __missingCandidate: true,
  }));
}

const adjustmentPredicate = Prisma.sql`(
  c.location_status = 1
  OR (c.system_qty = 0 AND c.first_count_qty > 0)
  OR (c.recount_qty IS NOT NULL AND c.recount_qty <> COALESCE(c.recount_system_qty, 0))
  OR (c.recount_qty IS NULL AND c.first_count_qty IS NOT NULL AND c.first_count_qty <> c.system_qty)
)`;

function adjustmentKeywordSql(keyword = "") {
  if (!keyword) return Prisma.sql`1 = 1`;
  const value = `%${keyword}%`;
  return Prisma.sql`(p.product_code LIKE ${value} OR p.name LIKE ${value} OR p.barcode LIKE ${value})`;
}

async function countAdjustmentItems(prisma, checkId, storeId, keyword = "") {
  const [row] = await prisma.$queryRaw(Prisma.sql`
    SELECT COUNT(*) AS total
    FROM yd_goods_check_item c
    INNER JOIN e6_pharmacy_products p ON p.id = c.product_id
    WHERE c.store_id = ${storeId} AND c.check_id = ${checkId} AND ${adjustmentPredicate} AND ${adjustmentKeywordSql(keyword)}
  `);
  return Number(row?.total || 0);
}

async function adjustmentItemIds(prisma, checkId, storeId, offset, pageSize, keyword = "") {
  const rows = await prisma.$queryRaw(Prisma.sql`
    SELECT c.id FROM yd_goods_check_item c
    INNER JOIN e6_pharmacy_products p ON p.id = c.product_id
    WHERE c.store_id = ${storeId} AND c.check_id = ${checkId} AND ${adjustmentPredicate} AND ${adjustmentKeywordSql(keyword)}
    ORDER BY c.product_id ASC, c.batch_no ASC, c.system_location_name ASC
    LIMIT ${pageSize} OFFSET ${offset}
  `);
  return rows.map((row) => Number(row.id));
}

async function inventorySnapshot(prisma, check, productId, batchNo, locationCode, locationName) {
  const where = { storeId: check.storeId, productId, batchNo };
  if (locationName !== undefined && locationName !== null) {
    where.locationName = text(locationName);
  } else if (locationCode !== undefined && locationCode !== null) {
    where.locationCode = text(locationCode);
  }
  const rows = await prisma.e6PharmacyInventoryBatch.findMany({ where, orderBy: { id: "asc" } });
  if (!rows.length) {
    return {
      quantity: 0,
      locationCode: text(locationCode) || "",
      locationName: text(locationName) || "",
    };
  }
  if (rows.length === 1) {
    return {
      quantity: roundQty(rows[0].quantity || 0),
      locationCode: rows[0].locationCode || "",
      locationName: rows[0].locationName || "",
    };
  }
  return {
    quantity: roundQty(rows.reduce((sum, row) => sum + Number(row.quantity || 0), 0)),
    locationCode: rows[0].locationCode || "",
    locationName: rows[0].locationName || "",
  };
}

function hasOwnPayloadField(payload, keys) {
  return keys.some((key) => Object.prototype.hasOwnProperty.call(payload, key) && payload[key] !== undefined);
}

async function resolveCountLocation(
  prisma,
  storeId,
  payload,
  systemLocationCode,
  systemLocationName,
  fallback = null,
  { allowLegacyAliases = false } = {},
) {
  const codeKeys = allowLegacyAliases ? ["countLocationCode", "locationCode"] : ["countLocationCode"];
  const nameKeys = allowLegacyAliases ? ["countLocationName", "locationName"] : ["countLocationName"];
  const hasCodeField = hasOwnPayloadField(payload, codeKeys);
  const hasNameField = hasOwnPayloadField(payload, nameKeys);
  if (!hasCodeField && !hasNameField) {
    if (fallback) {
      return {
        countLocationCode: fallback.countLocationCode ?? null,
        countLocationName: fallback.countLocationName ?? null,
        locationStatus: Number(fallback.locationStatus || 0),
      };
    }
    return { countLocationCode: null, countLocationName: null, locationStatus: 0 };
  }

  let requestedCode = hasCodeField
    ? text(allowLegacyAliases ? (payload.countLocationCode ?? payload.locationCode) : payload.countLocationCode)
    : "";
  let requestedName = hasNameField
    ? text(allowLegacyAliases ? (payload.countLocationName ?? payload.locationName) : payload.countLocationName)
    : "";

  if (!requestedCode && !requestedName) {
    return { countLocationCode: null, countLocationName: null, locationStatus: 0 };
  }

  let resolvedCode = requestedCode;
  let resolvedName = requestedName;

  if (resolvedCode) {
    let loc = await prisma.e6PharmacyLocation.findFirst({ where: { storeId, code: resolvedCode } });
    if (!loc && resolvedCode.includes("-")) {
      const parsedCode = text(resolvedCode.split("-")[0]);
      if (parsedCode) {
        loc = await prisma.e6PharmacyLocation.findFirst({ where: { storeId, code: parsedCode } });
        if (loc) resolvedCode = loc.code;
      }
    }
    if (loc) {
      resolvedCode = loc.code;
      resolvedName = loc.name;
    }
  } else if (resolvedName) {
    let loc = await prisma.e6PharmacyLocation.findFirst({ where: { storeId, name: resolvedName } });
    if (!loc && resolvedName.includes("-")) {
      const [prefixCode, ...rest] = resolvedName.split("-");
      const suffixName = text(rest.join("-"));
      loc = await prisma.e6PharmacyLocation.findFirst({
        where: {
          storeId,
          OR: [{ code: text(prefixCode) }, ...(suffixName ? [{ name: suffixName }] : [])],
        },
      });
    }
    if (loc) {
      resolvedCode = loc.code;
      resolvedName = loc.name;
    }
  }

  const sysCode = text(systemLocationCode);
  const sysName = text(systemLocationName);
  const matchesSystem = (resolvedCode && sysCode && resolvedCode === sysCode)
    || (resolvedName && sysName && resolvedName === sysName && (!resolvedCode || !sysCode));

  if (matchesSystem) {
    return { countLocationCode: null, countLocationName: null, locationStatus: 0 };
  }
  return {
    countLocationCode: resolvedCode || null,
    countLocationName: resolvedName || null,
    locationStatus: resolvedCode || resolvedName ? 1 : 0,
  };
}

function checkStatusForInitial(systemQty, countedQty) {
  const sys = roundQty(systemQty);
  const cnt = roundQty(countedQty);
  if (sys === 0 && cnt > 0) return CHECK_STATUS.NEW_BATCH;
  return cnt === sys ? CHECK_STATUS.MATCH_PENDING_REVIEW : CHECK_STATUS.PENDING_RECOUNT;
}

export async function addInitialCount(prisma, actor, checkId, payload = {}) {
  const check = await getCheck(prisma, actor, checkId);
  if (Number(check.status) === 2) throw new AppError("盘点单已完成", 400);
  const requestedItemId = toPositiveInt(payload.itemId ?? payload.checkItemId, 0);
  const requestedItem = requestedItemId
    ? await prisma.ydGoodsCheckItem.findFirst({ where: { id: requestedItemId, checkId: check.id } })
    : null;
  if (requestedItemId && !requestedItem) throw new AppError("盘点明细不存在或不属于当前盘点单", 404);
  if (requestedItem && (
    requestedItem.firstCountQty === null || requestedItem.firstCountQty === undefined
    || (requestedItem.recountQty !== null && requestedItem.recountQty !== undefined)
    || ![0, 2].includes(Number(requestedItem.reviewStatus || 0))
    || Number(requestedItem.firstCountedBy) !== Number(actor.id)
  )) throw new AppError("只能修改本人未进入复盘且未通过复核的初盘记录", 403);
  const productId = toPositiveInt(payload.productId, 0);
  if (!productId) throw new AppError("请选择商品", 400);
  if (requestedItem && Number(requestedItem.productId) !== productId) throw new AppError("不能修改盘点记录的商品", 400);
  const product = await prisma.e6PharmacyProduct.findUnique({ where: { id: productId } });
  if (!product) throw new AppError("商品不存在或不属于该门店", 404);
  const categoryCodes = normalizeCategoryCodes(check.categoryCodes);
  if (categoryCodes.length && !categoryCodes.includes(text(product.categoryCode))) {
    throw new AppError("该商品不在当前盘点分类范围内", 400);
  }
  const batchNo = text(payload.batchNo ?? requestedItem?.batchNo);
  if (requestedItem && batchNo !== text(requestedItem.batchNo)) throw new AppError("不能修改盘点记录的批号", 400);
  const requestedLocationName = requestedItem
    ? requestedItem.systemLocationName
    : payload.locationName === undefined ? undefined : text(payload.locationName);
  const requestedLocationCode = requestedItem
    ? requestedItem.systemLocationCode
    : payload.locationCode === undefined ? undefined : text(payload.locationCode);

  const snapshot = await inventorySnapshot(
    prisma,
    check,
    productId,
    batchNo,
    requestedLocationCode,
    requestedLocationName,
  );
  const firstCountQty = quantity(payload.firstCountQty ?? payload.countQty);
  if (snapshot.quantity <= 0 && firstCountQty <= 0) {
    throw new AppError("当前批次无库存，无需盘点", 400);
  }

  const systemLocationCode = snapshot.locationCode || "";
  const systemLocationName = snapshot.locationName || "";
  const systemQty = roundQty(snapshot.quantity);

  const existingPrecheck = requestedItem || await prisma.ydGoodsCheckItem.findFirst({
    where: { checkId: check.id, productId, batchNo, systemLocationName },
  });
  const locData = await resolveCountLocation(
    prisma,
    check.storeId,
    payload,
    systemLocationCode,
    systemLocationName,
    existingPrecheck,
  );

  const item = await prisma.$transaction(async (tx) => {
    const freshCheck = await tx.ydGoodsCheck.findUnique({ where: { id: check.id } });
    if (!freshCheck || Number(freshCheck.status) === 2) throw new AppError("盘点单已完成", 400);

    const existing = requestedItemId
      ? await tx.ydGoodsCheckItem.findFirst({ where: { id: requestedItemId, checkId: check.id } })
      : await tx.ydGoodsCheckItem.findFirst({ where: { checkId: check.id, productId, batchNo, systemLocationName } });
    if (existing?.firstCountQty !== null && existing?.firstCountQty !== undefined) {
      if (existing.recountQty !== null && existing.recountQty !== undefined) {
        throw new AppError("该记录已进入复盘，不能修改初盘", 403);
      }
      if (![0, 2].includes(Number(existing.reviewStatus || 0)) || Number(existing.firstCountedBy) !== Number(actor.id)) {
        throw new AppError("该记录已被其他盘点员录入或已复核，不能修改", 403);
      }
    }

    const data = {
      checkId: check.id,
      storeId: check.storeId,
      productId,
      batchNo,
      systemLocationCode,
      systemLocationName,
      ...locData,
      systemQty,
      firstCountQty,
      firstCountedAt: new Date(),
      firstCountedBy: Number(actor.id),
      recountQty: null,
      recountSystemQty: null,
      recountedAt: null,
      recountedBy: null,
      checkStatus: checkStatusForInitial(systemQty, firstCountQty),
      reviewStatus: 0,
      reviewedBy: null,
      reviewedAt: null,
    };

    const saved = existing
      ? await tx.ydGoodsCheckItem.update({ where: { id: existing.id }, data, include: { product: productInclude } })
      : await tx.ydGoodsCheckItem.create({ data, include: { product: productInclude } });

    await tx.ydGoodsCheck.updateMany({
      where: { id: check.id, status: { not: 2 } },
      data: { status: 1, startedAt: freshCheck.startedAt || new Date() },
    });
    return saved;
  });
  return normalizeItem(item, true, actor);
}

export async function recountGoodsCheckItem(prisma, actor, itemId, payload = {}) {
  const id = toPositiveInt(itemId, 0);
  if (!id) throw new AppError("盘点明细不正确", 400);
  const item = await prisma.ydGoodsCheckItem.findUnique({ where: { id }, include: { check: true } });
  if (!item) throw new AppError("盘点明细不存在", 404);
  const check = await getCheck(prisma, actor, item.checkId);
  if (Number(check.status) === 2) throw new AppError("盘点单已完成", 400);
  const hasRecount = item.recountQty !== null && item.recountQty !== undefined;
  if (!hasRecount) {
    if (Number(item.checkStatus) !== CHECK_STATUS.PENDING_RECOUNT || Number(item.reviewStatus || 0) !== 1) {
      throw new AppError("初盘记录复核通过后才能进行复盘", 403);
    }
  } else {
    if (![0, 2].includes(Number(item.reviewStatus || 0))) throw new AppError("该复盘记录已复核，不能修改", 403);
    if (Number(item.recountedBy) !== Number(actor.id)) throw new AppError("只能修改本人未通过复核的复盘记录", 403);
  }
  const recountQty = quantity(payload.recountQty ?? payload.countQty);
  const snapshot = await inventorySnapshot(prisma, item.check, item.productId, item.batchNo, undefined, item.systemLocationName);
  if (snapshot.quantity <= 0 && Number(item.systemQty || 0) <= 0 && recountQty <= 0) {
    throw new AppError("当前批次无库存，无需盘点", 400);
  }
  const recountSystemQty = roundQty(snapshot.quantity);
  const status = recountQty === recountSystemQty ? CHECK_STATUS.RECOUNT_MATCH_PENDING_REVIEW : CHECK_STATUS.PENDING_ADJUSTMENT;
  const locData = await resolveCountLocation(
    prisma,
    check.storeId,
    payload,
    item.systemLocationCode,
    item.systemLocationName,
    item,
  );

  const updated = await prisma.$transaction(async (tx) => {
    const freshCheck = await tx.ydGoodsCheck.findUnique({ where: { id: check.id } });
    if (!freshCheck || Number(freshCheck.status) === 2) throw new AppError("盘点单已完成", 400);
    const guardWhere = !hasRecount
      ? { id, checkStatus: CHECK_STATUS.PENDING_RECOUNT, reviewStatus: 1, recountQty: null }
      : { id, reviewStatus: { in: [0, 2] }, recountedBy: Number(actor.id) };
    const result = await tx.ydGoodsCheckItem.updateMany({
      where: guardWhere,
      data: {
        recountQty,
        recountSystemQty,
        recountedAt: new Date(),
        recountedBy: Number(actor.id),
        checkStatus: status,
        reviewStatus: 0,
        reviewedBy: null,
        reviewedAt: null,
        ...locData,
      },
    });
    if (!result.count) throw new AppError("盘点记录状态已变化，请刷新后重试", 409);
    return tx.ydGoodsCheckItem.findUnique({ where: { id }, include: { product: productInclude } });
  });
  return normalizeItem(updated, true, actor);
}

export async function updateGoodsCheckLocation(prisma, actor, itemId, payload = {}) {
  const id = toPositiveInt(itemId, 0);
  if (!id) throw new AppError("盘点明细不正确", 400);
  const item = await prisma.ydGoodsCheckItem.findUnique({ where: { id }, include: { check: true } });
  if (!item) throw new AppError("盘点明细不存在", 404);
  const check = await getCheck(prisma, actor, item.checkId);
  if (Number(check.status) === 2) throw new AppError("盘点单已完成", 400);
  if (item.firstCountQty === null || item.firstCountQty === undefined) throw new AppError("请先录入初盘数量后再修改货位", 400);
  if (Number(item.reviewStatus || 0) === 1) throw new AppError("该记录已复核，不能修改货位", 403);
  if (isStoreStaff(actor) && Number(item.firstCountedBy) !== Number(actor.id) && Number(item.recountedBy) !== Number(actor.id)) {
    throw new AppError("只能修改本人录入记录的货位", 403);
  }

  const locData = await resolveCountLocation(
    prisma,
    check.storeId,
    payload,
    item.systemLocationCode,
    item.systemLocationName,
    null,
    { allowLegacyAliases: true },
  );
  const updated = await prisma.ydGoodsCheckItem.update({
    where: { id },
    data: locData,
    include: { product: productInclude },
  });
  return normalizeItem(updated, true, actor);
}

export async function reviewGoodsCheckItem(prisma, actor, itemId, payload = {}) {
  assertManager(actor);
  const id = toPositiveInt(itemId, 0);
  if (!id) throw new AppError("盘点明细不正确", 400);
  const item = await prisma.ydGoodsCheckItem.findUnique({ where: { id } });
  if (!item) throw new AppError("盘点明细不存在", 404);
  const check = await getCheck(prisma, actor, item.checkId);
  if (Number(check.status) === 2) throw new AppError("盘点单已完成", 400);
  if (item.firstCountQty === null || item.firstCountQty === undefined) throw new AppError("只能复核已完成盘点的记录", 400);
  if (Number(item.reviewStatus || 0) === 1) throw new AppError("该记录已经复核", 409);
  if ((item.firstCountedBy && Number(item.firstCountedBy) === Number(actor.id)) || (item.recountedBy && Number(item.recountedBy) === Number(actor.id))) throw new AppError("需要第二名盘点员确认", 400);
  const approved = payload.approved === false || Number(payload.reviewStatus) === 2 ? false : true;
  const isInitialRecountGate = Number(item.checkStatus) === CHECK_STATUS.PENDING_RECOUNT && item.recountQty === null;
  const updated = await prisma.$transaction(async (tx) => {
    const result = await tx.ydGoodsCheckItem.updateMany({
      where: { id, reviewStatus: { not: 1 } },
      data: {
        reviewStatus: approved ? 1 : 2,
        reviewedBy: Number(actor.id),
        reviewedAt: new Date(),
        ...(approved && !isInitialRecountGate ? { checkStatus: CHECK_STATUS.CONFIRMED } : {}),
      },
    });
    if (!result.count) throw new AppError("该记录已经复核，请刷新后重试", 409);
    return tx.ydGoodsCheckItem.findUnique({ where: { id }, include: { product: productInclude } });
  });
  return normalizeItem(updated, true, actor);
}

export async function reviewGoodsCheckItems(prisma, actor, itemIds, payload = {}) {
  assertManager(actor);
  const ids = [...new Set((Array.isArray(itemIds) ? itemIds : []).map((value) => toPositiveInt(value, 0)).filter(Boolean))];
  if (!ids.length) throw new AppError("请选择需要复核的盘点记录", 400);
  const items = await prisma.ydGoodsCheckItem.findMany({ where: { id: { in: ids } } });
  if (items.length !== ids.length) throw new AppError("部分盘点记录不存在", 404);
  const checkId = toPositiveInt(payload.checkId, 0);
  if (checkId && items.some((item) => Number(item.checkId) !== checkId)) throw new AppError("盘点记录不属于当前盘点单", 400);
  const checkCache = new Map();
  for (const item of items) {
    let check = checkCache.get(item.checkId);
    if (!check) {
      check = await getCheck(prisma, actor, item.checkId);
      checkCache.set(item.checkId, check);
    }
    if (Number(check.status) === 2) throw new AppError("盘点单已完成", 400);
    if (item.firstCountQty === null || item.firstCountQty === undefined) throw new AppError("只能复核已完成盘点的记录", 400);
    if (Number(item.reviewStatus) === 1) throw new AppError("部分记录已经确认，请刷新后重试", 409);
    if ((item.firstCountedBy && Number(item.firstCountedBy) === Number(actor.id)) || (item.recountedBy && Number(item.recountedBy) === Number(actor.id))) throw new AppError("需要第二名盘点员确认", 400);
  }
  const approved = !(payload.approved === false || Number(payload.reviewStatus) === 2);
  await prisma.$transaction(async (tx) => {
    for (const item of items) {
      const isInitialRecountGate = Number(item.checkStatus) === CHECK_STATUS.PENDING_RECOUNT && item.recountQty === null;
      const res = await tx.ydGoodsCheckItem.updateMany({
        where: { id: item.id, reviewStatus: { not: 1 } },
        data: {
          reviewStatus: approved ? 1 : 2,
          reviewedBy: Number(actor.id),
          reviewedAt: new Date(),
          ...(approved && !isInitialRecountGate ? { checkStatus: CHECK_STATUS.CONFIRMED } : {}),
        },
      });
      if (!res.count) throw new AppError("部分记录已经确认，请刷新后重试", 409);
    }
  });
  return { count: items.length, approved };
}

export async function listGoodsCheckItems(prisma, actor, checkId, query = {}) {
  const check = await getCheck(prisma, actor, checkId);
  const where = { checkId: check.id };
  const keyword = text(query.keyword);
  if (keyword) where.product = { OR: [{ productCode: { contains: keyword } }, { name: { contains: keyword } }, { barcode: { contains: keyword } }] };
  if (query.batchNo) where.batchNo = { contains: text(query.batchNo) };
  if (query.locationName) where.OR = [{ systemLocationName: { contains: text(query.locationName) } }, { countLocationName: { contains: text(query.locationName) } }];
  const checkStatus = query.checkStatus ?? query.check_status;
  const missingRequested = String(checkStatus ?? "") === "missing" || text(query.status) === "missing";
  if (checkStatus !== undefined && checkStatus !== "" && !missingRequested) {
    const parsedCheckStatus = Number(checkStatus);
    if (!Number.isInteger(parsedCheckStatus) || !Object.values(CHECK_STATUS).includes(parsedCheckStatus)) {
      throw new AppError("盘点状态参数不正确", 400);
    }
    where.checkStatus = parsedCheckStatus;
    if (parsedCheckStatus === CHECK_STATUS.PENDING_RECOUNT) where.reviewStatus = 1;
  }
  const locationStatus = query.locationStatus ?? query.location_status;
  let parsedLocationStatus = null;
  if (locationStatus !== undefined && locationStatus !== "") {
    parsedLocationStatus = Number(locationStatus);
    if (![0, 1].includes(parsedLocationStatus)) throw new AppError("货位状态参数不正确", 400);
    where.locationStatus = parsedLocationStatus;
  }

  const status = missingRequested ? "missing" : text(query.status);
  if (status === "missing") {
    if (parsedLocationStatus === 1) {
      const page = toPositiveInt(query.page, 1); const pageSize = Math.min(toPositiveInt(query.pageSize, 50), 200);
      return { list: [], pagination: { page, pageSize, total: 0, pages: 0 } };
    }
    const allCheckedRows = await prisma.ydGoodsCheckItem.findMany({
      where: { checkId: check.id, storeId: check.storeId },
      select: { productId: true, batchNo: true, systemLocationName: true },
    });
    const missing = await missingCandidates(
      prisma,
      check,
      allCheckedRows,
      keyword,
      actor,
      text(query.batchNo),
      text(query.locationName),
    );
    const page = toPositiveInt(query.page, 1); const pageSize = Math.min(toPositiveInt(query.pageSize, 50), 200);
    return { list: missing.slice((page - 1) * pageSize, page * pageSize), pagination: { page, pageSize, total: missing.length, pages: Math.ceil(missing.length / pageSize) } };
  }

  const rows = await prisma.ydGoodsCheckItem.findMany({ where, include: { product: productInclude }, orderBy: [{ productId: "asc" }, { batchNo: "asc" }, { systemLocationName: "asc" }] });
  const pricedRows = addInventoryPrices(rows);
  let list = pricedRows.map((item) => normalizeItem(item, true, actor));
  if (status === "recount") list = list.filter((row) => row.checkStatus === CHECK_STATUS.PENDING_RECOUNT && row.reviewStatus === 1);
  if (status === "adjustment") list = list.filter((row) => row.needsAdjustment);
  if (status === "unreviewed") list = list.filter((row) => row.reviewStatus === 0 && row.firstCountQty !== null);
  if (status === "new") list = list.filter((row) => row.checkStatus === CHECK_STATUS.NEW_BATCH);
  const page = toPositiveInt(query.page, 1); const pageSize = Math.min(toPositiveInt(query.pageSize, 50), 200); const total = list.length;
  return { list: list.slice((page - 1) * pageSize, page * pageSize), pagination: { page, pageSize, total, pages: Math.ceil(total / pageSize) } };
}

async function missingCandidates(prisma, check, rows, keyword, actor = null, batchNo = "", locationName = "") {
  const categoryCodes = normalizeCategoryCodes(check.categoryCodes);
  const productWhere = productFilter(categoryCodes, keyword);
  const invWhere = { storeId: check.storeId, quantity: { gt: 0 } };
  if (Object.keys(productWhere).length) invWhere.product = productWhere;
  if (batchNo) invWhere.batchNo = { contains: batchNo };
  if (locationName) invWhere.locationName = { contains: locationName };
  const inventories = await prisma.e6PharmacyInventoryBatch.findMany({ where: invWhere, include: { product: productInclude }, orderBy: [{ productId: "asc" }, { batchNo: "asc" }, { locationName: "asc" }] });
  const counted = new Set(rows.map((row) => itemKey(row.productId, row.batchNo, row.systemLocationName)));
  return inventories
    .filter((row) => !counted.has(itemKey(row.productId, row.batchNo, row.locationName)))
    .map((row) => normalizeItem({
      checkId: check.id,
      storeId: check.storeId,
      productId: row.productId,
      product: row.product,
      batchNo: row.batchNo,
      systemLocationCode: row.locationCode,
      systemLocationName: row.locationName,
      systemQty: row.quantity,
      firstCountQty: null,
      checkStatus: 0,
    }, false, actor));
}

export async function listGoodsCheckCandidates(prisma, actor, checkId, query = {}) {
  const check = await getCheck(prisma, actor, checkId);
  const keyword = text(query.keyword);
  const myCounted = isStoreStaff(actor) && (query.myCounted === true || text(query.myCounted) === "1");
  const countedOnly = query.countedOnly === true || text(query.countedOnly) === "1";
  const categoryCodes = normalizeCategoryCodes(check.categoryCodes);
  const productWhere = productFilter(categoryCodes, keyword);
  const inventories = await prisma.e6PharmacyInventoryBatch.findMany({
    where: { storeId: check.storeId, quantity: { gt: 0 }, ...(Object.keys(productWhere).length ? { product: productWhere } : {}) },
    include: { product: productInclude },
    orderBy: [{ productId: "asc" }, { batchNo: "asc" }, { locationName: "asc" }],
  });
  const rows = await prisma.ydGoodsCheckItem.findMany({
    where: {
      checkId: check.id,
      ...(Object.keys(productWhere).length ? { product: productWhere } : {}),
    },
    select: {
      id: true, productId: true, batchNo: true, systemLocationCode: true, systemLocationName: true,
      countLocationCode: true, countLocationName: true, systemQty: true, firstCountQty: true,
      recountQty: true, recountSystemQty: true, locationStatus: true, checkStatus: true, reviewStatus: true,
      firstCountedBy: true, recountedBy: true,
      product: { select: productInclude.select },
    },
    orderBy: [{ productId: "asc" }, { batchNo: "asc" }, { systemLocationName: "asc" }],
  });
  const visibleRows = myCounted
    ? rows.filter((row) => Number(row.firstCountedBy) === Number(actor.id) || Number(row.recountedBy) === Number(actor.id))
    : rows;
  const itemsByKey = new Map(visibleRows.map((row) => [itemKey(row.productId, row.batchNo, row.systemLocationName), row]));
  const matchedKeys = new Set();

  const buildCandidate = (invRow, item) => {
    const firstCountQty = item?.firstCountQty === null || item?.firstCountQty === undefined ? null : Number(item.firstCountQty);
    const recountQty = item?.recountQty === null || item?.recountQty === undefined ? null : Number(item.recountQty);
    const recountSystemQty = item?.recountSystemQty === null || item?.recountSystemQty === undefined ? null : Number(item.recountSystemQty);
    const sysQty = item ? Number(item.systemQty || 0) : Number(invRow?.quantity || 0);
    const effQty = recountQty !== null ? recountQty : firstCountQty;
    const effSysQty = recountQty !== null ? Number(recountSystemQty || 0) : sysQty;
    const difference = effQty === null ? null : roundQty(effQty - effSysQty);
    const locationStatus = item ? Number(item.locationStatus || 0) : 0;
    const needsAdjustment = effQty !== null && (difference !== 0 || locationStatus === 1 || (sysQty === 0 && effQty > 0));
    const product = invRow?.product || item?.product || null;
    const retailPrice = product?.retailPrice === null || product?.retailPrice === undefined ? null : Number(product.retailPrice);
    return {
      ...(invRow || { id: item.id, checkId: check.id, storeId: check.storeId, productId: item.productId, product, batchNo: item.batchNo, productionDate: null, expiryDate: null }),
      price: retailPrice,
      quantity: Number(invRow?.quantity || 0),
      counted: Boolean(item && firstCountQty !== null),
      checkItemId: item?.id || null,
      systemLocationCode: item?.systemLocationCode || invRow?.locationCode || "",
      systemLocationName: item?.systemLocationName || invRow?.locationName || "",
      locationCode: invRow?.locationCode || item?.systemLocationCode || "",
      locationName: invRow?.locationName || item?.systemLocationName || "",
      countLocationCode: item?.countLocationCode || null,
      countLocationName: item?.countLocationName || null,
      locationStatus,
      systemQty: sysQty,
      firstCountQty,
      recountQty,
      recountSystemQty,
      difference,
      needsAdjustment,
      firstCountedBy: item?.firstCountedBy ?? null,
      recountedBy: item?.recountedBy ?? null,
      checkStatus: item ? Number(item.checkStatus || 0) : CHECK_STATUS.UNCOUNTED,
      reviewStatus: item ? Number(item.reviewStatus || 0) : 0,
      needsRecount: Boolean(item && isRecountReady(item)),
      canEditInitial: Boolean(item && canEditInitialRecord(item, actor)),
      canEditRecount: Boolean(item && canEditRecountRecord(item, actor)),
    };
  };

  const result = inventories.flatMap((row) => {
    const key = itemKey(row.productId, row.batchNo, row.locationName);
    const item = itemsByKey.get(key);
    if (item) matchedKeys.add(key);
    if ((myCounted || countedOnly) && !item) return [];
    return buildCandidate(row, item);
  });

  for (const [key, item] of itemsByKey.entries()) {
    if (matchedKeys.has(key)) continue;
    result.push(buildCandidate(null, item));
  }

  return result.map((item) => redactInventoryForStoreStaff(item, actor));
}

export async function finishGoodsCheck(prisma, actor, checkId) {
  assertManager(actor);
  const check = await getCheck(prisma, actor, checkId);
  if (Number(check.status) === 2) throw new AppError("盘点单已完成", 400);
  const finishedAt = new Date();
  const updated = await prisma.ydGoodsCheck.updateMany({
    where: { id: check.id, status: { not: 2 } },
    data: { status: 2, finishedAt },
  });
  if (!updated.count) throw new AppError("盘点单已完成", 400);
  return { ...check, status: 2, finishedAt };
}

export async function exportGoodsCheck(prisma, actor, checkId, type = "all") {
  assertManager(actor);
  const check = await getCheck(prisma, actor, checkId);
  const rows = await prisma.ydGoodsCheckItem.findMany({ where: { checkId: check.id }, include: { product: productInclude }, orderBy: [{ productId: "asc" }, { batchNo: "asc" }] });
  const pricedRows = addInventoryPrices(rows);
  let list = pricedRows.map((item) => normalizeItem(item, true, actor));
  if (type === "recount") list = list.filter((row) => row.checkStatus === CHECK_STATUS.PENDING_RECOUNT && row.reviewStatus === 1);
  if (type === "adjustment") list = list.filter((row) => row.needsAdjustment);
  const userIds = [...new Set(list.flatMap((row) => [row.firstCountedBy, row.recountedBy, row.reviewedBy]).filter(Boolean))];
  const users = userIds.length
    ? await prisma.admin.findMany({ where: { id: { in: userIds } }, select: { id: true, name: true, nickname: true, phone: true } })
    : [];
  const userNames = new Map(users.map((user) => [user.id, user.name || user.nickname || user.phone || "-"]));
  const checkStatusText = (row) => row.needsAdjustment ? "需调整库存" : ({
    [CHECK_STATUS.UNCOUNTED]: "未盘",
    [CHECK_STATUS.MATCH_PENDING_REVIEW]: "待复核",
    [CHECK_STATUS.PENDING_RECOUNT]: row.reviewStatus === 1 ? "待复盘" : "待复核",
    [CHECK_STATUS.RECOUNT_MATCH_PENDING_REVIEW]: "复盘待复核",
    [CHECK_STATUS.PENDING_ADJUSTMENT]: "需调整库存",
    [CHECK_STATUS.NEW_BATCH]: "新增批号",
    [CHECK_STATUS.CONFIRMED]: "已确认",
  }[row.checkStatus] || "-");
  const reviewStatusText = (value) => ({ 0: "未复核", 1: "已确认", 2: "未通过" }[Number(value)] || "-");
  const workbook = new ExcelJS.Workbook();
  const sheet = workbook.addWorksheet("盘点记录");
  sheet.columns = ["商品编号", "商品名称", "条形码", "规格", "单位", "价格", "批号", "系统货位", "盘点货位", "初盘系统数量", "初盘数量", "初盘人", "复盘系统数量", "复盘数量", "复盘人", "差异", "状态", "复核状态", "复核人"].map((header) => ({ header, width: 16 }));
  list.forEach((row) => sheet.addRow([row.product?.productCode || "", row.product?.name || "", row.product?.barcode || "", row.product?.specification || "", row.product?.unit || "", row.price, row.batchNo, `${row.systemLocationCode ? row.systemLocationCode + '-' : ''}${row.systemLocationName}`, row.countLocationName ? `${row.countLocationCode ? row.countLocationCode + '-' : ''}${row.countLocationName}` : "", row.systemQty, row.firstCountQty, userNames.get(row.firstCountedBy) || "", row.recountSystemQty, row.recountQty, userNames.get(row.recountedBy) || "", row.difference, checkStatusText(row), reviewStatusText(row.reviewStatus), userNames.get(row.reviewedBy) || ""]));
  const priceColumn = sheet.getColumn(6);
  priceColumn.numFmt = '0.00';
  return { buffer: await workbook.xlsx.writeBuffer(), filename: `${check.checkName}-盘点${type === "adjustment" ? "需调整库存" : type === "recount" ? "待复盘" : "全部"}.xlsx` };
}
