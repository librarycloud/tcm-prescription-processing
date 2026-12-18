import assert from "node:assert/strict";
import test from "node:test";
import {
  CHECK_STATUS,
  addInitialCount,
  listGoodsCheckCandidates,
  listGoodsCheckItems,
  recountGoodsCheckItem,
  reviewGoodsCheckItem,
  reviewGoodsCheckItems,
  updateGoodsCheckLocation,
} from "../src/services/ydGoodsCheckService.js";

function createMockPrisma(initial = {}) {
  const state = {
    check: {
      id: 1,
      storeId: 5,
      checkName: "测试盘点单",
      checkType: 1,
      categoryCodes: null,
      status: 1,
      startedAt: new Date("2026-12-01T00:00:00.000Z"),
      ...(initial.check || {}),
    },
    products: initial.products || [
      { id: 101, productCode: "P001", name: "川贝母", barcode: "69001", specification: "50g", unit: "袋", categoryCode: "ZCY", retailPrice: 28 },
    ],
    batches: initial.batches || [
      { storeId: 5, productId: 101, batchNo: "B001", locationCode: "A01", locationName: "一号架", quantity: 10 },
    ],
    locations: initial.locations || [
      { storeId: 5, code: "A01", name: "一号架" },
      { storeId: 5, code: "B02", name: "二号架" },
    ],
    items: initial.items ? initial.items.map((item) => ({ ...item })) : [],
    nextItemId: 500,
  };

  const matchText = (value, clause) => {
    if (clause === undefined) return true;
    if (typeof clause === "object" && clause !== null && "contains" in clause) {
      return String(value || "").includes(String(clause.contains));
    }
    return String(value ?? "") === String(clause ?? "");
  };

  const matchWhere = (item, where = {}) => {
    for (const [key, val] of Object.entries(where)) {
      if (key === "OR") {
        if (!val.some((sub) => matchWhere(item, sub))) return false;
      } else if (key === "id" && typeof val === "object" && val?.in) {
        if (!val.in.includes(item.id)) return false;
      } else if (key === "reviewStatus" && typeof val === "object") {
        if ("not" in val && Number(item.reviewStatus) === Number(val.not)) return false;
        if ("in" in val && !val.in.includes(Number(item.reviewStatus))) return false;
      } else if (key === "product") {
        const p = state.products.find((prod) => prod.id === item.productId);
        if (!p || !matchWhere(p, val)) return false;
      } else if (!matchText(item[key], val)) {
        return false;
      }
    }
    return true;
  };

  const attachProduct = (row) => {
    if (!row) return null;
    return {
      ...row,
      product: state.products.find((p) => p.id === row.productId) || null,
    };
  };

  const prisma = {
    $transaction: async (cb) => cb(prisma),
    ydGoodsCheck: {
      findFirst: async ({ where }) => (Number(where.id) === state.check.id ? { ...state.check, store: { id: 5, name: "测试店", code: "S5" } } : null),
      findUnique: async ({ where }) => (Number(where.id) === state.check.id ? { ...state.check } : null),
      updateMany: async ({ where, data }) => {
        if (where.status?.not !== undefined && Number(state.check.status) === Number(where.status.not)) {
          return { count: 0 };
        }
        Object.assign(state.check, data);
        return { count: 1 };
      },
    },
    e6PharmacyProduct: {
      findUnique: async ({ where }) => state.products.find((p) => p.id === Number(where.id)) || null,
    },
    e6PharmacyInventoryBatch: {
      findMany: async ({ where = {} }) => state.batches
        .filter((b) => {
          if (where.storeId !== undefined && b.storeId !== where.storeId) return false;
          if (where.productId !== undefined && b.productId !== where.productId) return false;
          if (where.batchNo !== undefined && !matchText(b.batchNo, where.batchNo)) return false;
          if (where.locationCode !== undefined && !matchText(b.locationCode, where.locationCode)) return false;
          if (where.locationName !== undefined && !matchText(b.locationName, where.locationName)) return false;
          if (where.quantity?.gt !== undefined && !(Number(b.quantity) > where.quantity.gt)) return false;
          if (where.product) {
            const p = state.products.find((prod) => prod.id === b.productId);
            if (!p) return false;
            if (where.product.categoryCode?.in && !where.product.categoryCode.in.includes(p.categoryCode)) return false;
            if (where.product.OR && !where.product.OR.some((sub) => matchWhere(p, sub))) return false;
          }
          return true;
        })
        .map((b) => ({ ...b, product: state.products.find((p) => p.id === b.productId) || null })),
    },
    e6PharmacyLocation: {
      findFirst: async ({ where = {} }) => state.locations.find((loc) => {
        if (where.storeId !== undefined && loc.storeId !== where.storeId) return false;
        if (where.code !== undefined && loc.code !== where.code) return false;
        if (where.name !== undefined && loc.name !== where.name) return false;
        if (where.OR && !where.OR.some((sub) => matchWhere(loc, sub))) return false;
        return true;
      }) || null,
    },
    ydGoodsCheckItem: {
      findUnique: async ({ where, include }) => {
        const found = state.items.find((it) => it.id === Number(where.id));
        if (!found) return null;
        return {
          ...attachProduct(found),
          ...(include?.check ? { check: { ...state.check } } : {}),
        };
      },
      findFirst: async ({ where = {} }) => {
        const found = state.items.find((it) => matchWhere(it, where));
        return attachProduct(found);
      },
      findMany: async ({ where = {} }) => state.items.filter((it) => matchWhere(it, where)).map(attachProduct),
      create: async ({ data }) => {
        const created = { id: ++state.nextItemId, remark: "", ...data };
        state.items.push(created);
        return attachProduct(created);
      },
      update: async ({ where, data }) => {
        const target = state.items.find((it) => it.id === Number(where.id));
        Object.assign(target, data);
        return attachProduct(target);
      },
      updateMany: async ({ where, data }) => {
        const matched = state.items.filter((it) => matchWhere(it, where));
        matched.forEach((it) => Object.assign(it, data));
        return { count: matched.length };
      },
    },
  };

  return { prisma, state };
}

test("recount queries inventory by systemLocationName instead of locationCode and preserves flow", async () => {
  const { prisma, state } = createMockPrisma({
    items: [
      {
        id: 11,
        checkId: 1,
        storeId: 5,
        productId: 101,
        batchNo: "B001",
        systemLocationCode: "A01",
        systemLocationName: "一号架",
        countLocationCode: null,
        countLocationName: null,
        systemQty: 10,
        firstCountQty: 8,
        firstCountedBy: 21,
        recountQty: null,
        recountSystemQty: null,
        recountedBy: null,
        locationStatus: 0,
        checkStatus: CHECK_STATUS.PENDING_RECOUNT,
        reviewStatus: 1,
      },
    ],
  });

  const recounted = await recountGoodsCheckItem(prisma, { id: 22, role: 2, storeId: 5 }, 11, { recountQty: 9 });
  assert.equal(recounted.recountQty, 9);
  assert.equal(recounted.recountSystemQty, 10);
  assert.equal(recounted.checkStatus, CHECK_STATUS.PENDING_ADJUSTMENT);
  assert.equal(state.items[0].recountSystemQty, 10);

  // Initial counter must no longer be able to overwrite the completed recount
  await assert.rejects(
    addInitialCount(prisma, { id: 21, role: 3, storeId: 5 }, 1, {
      itemId: 11,
      productId: 101,
      batchNo: "B001",
      firstCountQty: 10,
    }),
    /未进入复盘/,
  );
});

test("addInitialCount resolves countLocationName fallback, supports NEW_BATCH, and ignores client systemQty", async () => {
  const { prisma } = createMockPrisma();

  // Client passes spoofed systemQty: 5 when live snapshot is 10, plus system locationCode + countLocationName only (Android payload shape)
  const saved = await addInitialCount(prisma, { id: 21, role: 3, storeId: 5 }, 1, {
    productId: 101,
    batchNo: "B001",
    locationCode: "A01",
    locationName: "一号架",
    countLocationName: "二号架",
    firstCountQty: 5,
    systemQty: 5,
  });
  assert.equal(saved.checkStatus, CHECK_STATUS.PENDING_RECOUNT);
  assert.equal(saved.countLocationCode, "B02");
  assert.equal(saved.countLocationName, "二号架");
  assert.equal(saved.locationStatus, 1);

  // New batch (0 system qty, >0 counted qty) succeeds with CHECK_STATUS.NEW_BATCH
  const newBatch = await addInitialCount(prisma, { id: 21, role: 3, storeId: 5 }, 1, {
    productId: 101,
    batchNo: "NEW999",
    locationName: "",
    firstCountQty: 3,
  });
  assert.equal(newBatch.checkStatus, CHECK_STATUS.NEW_BATCH);
  assert.equal(newBatch.firstCountQty, 3);
});

test("review rejection (reviewStatus=2) allows counter to revise count; staff cannot review-batch", async () => {
  const { prisma } = createMockPrisma();

  const initial = await addInitialCount(prisma, { id: 21, role: 3, storeId: 5 }, 1, {
    productId: 101,
    batchNo: "B001",
    locationName: "一号架",
    firstCountQty: 8,
  });

  // Store staff cannot batch-review
  await assert.rejects(
    reviewGoodsCheckItems(prisma, { id: 29, role: 3, storeId: 5 }, [initial.id], { approved: true }),
    /无管理员权限/,
  );

  // Manager rejects initial count
  const rejected = await reviewGoodsCheckItem(prisma, { id: 30, role: 2, storeId: 5 }, initial.id, { approved: false });
  assert.equal(rejected.reviewStatus, 2);

  // Original counter can now revise the rejected initial count
  const revised = await addInitialCount(prisma, { id: 21, role: 3, storeId: 5 }, 1, {
    itemId: initial.id,
    productId: 101,
    batchNo: "B001",
    firstCountQty: 10,
  });
  assert.equal(revised.reviewStatus, 0);
  assert.equal(revised.checkStatus, CHECK_STATUS.MATCH_PENDING_REVIEW);
  assert.equal(revised.canEditInitial, true);
});

test("updateGoodsCheckLocation resets locationStatus to 0 when cleared and missingCandidates uses locationName", async () => {
  const { prisma } = createMockPrisma({
    batches: [
      { storeId: 5, productId: 101, batchNo: "B001", locationCode: "", locationName: "一号架", quantity: 10 },
      { storeId: 5, productId: 101, batchNo: "B001", locationCode: "", locationName: "二号架", quantity: 5 },
    ],
  });

  const first = await addInitialCount(prisma, { id: 21, role: 2, storeId: 5 }, 1, {
    productId: 101,
    batchNo: "B001",
    locationName: "一号架",
    countLocationCode: "B02",
    firstCountQty: 10,
  });
  assert.equal(first.locationStatus, 1);

  // Clearing count location resets to unchanged (locationStatus = 0)
  const cleared = await updateGoodsCheckLocation(prisma, { id: 21, role: 2, storeId: 5 }, first.id, { countLocationCode: "" });
  assert.equal(cleared.countLocationCode, null);
  assert.equal(cleared.countLocationName, null);
  assert.equal(cleared.locationStatus, 0);

  // Second location sharing locationCode "" must still appear as missing and in candidates
  const missing = await listGoodsCheckItems(prisma, { id: 21, role: 2, storeId: 5 }, 1, { status: "missing" });
  assert.equal(missing.list.length, 1);
  assert.equal(missing.list[0].systemLocationName, "二号架");

  const candidates = await listGoodsCheckCandidates(prisma, { id: 21, role: 2, storeId: 5 }, 1, { keyword: "川贝母" });
  assert.equal(candidates.length, 2);
  assert.equal(candidates[0].counted, true);
  assert.equal(candidates[1].counted, false);
});
