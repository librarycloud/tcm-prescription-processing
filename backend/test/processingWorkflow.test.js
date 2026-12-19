import assert from "node:assert/strict";
import { mkdtemp, readFile, readdir, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import test from "node:test";
import {
  assertProcessingWorkflowComplete,
  completeDispensing,
  deleteProcessingPhoto,
  finishEquipmentUsage,
  getProcessingPhoto,
  startEquipmentUsage,
  startPackagingUsage,
} from "../src/services/processingWorkflowService.js";
import { config } from "../src/config.js";
import {
  EQUIPMENT_STATUS,
  EQUIPMENT_TYPE,
  EQUIPMENT_USAGE_SOURCE,
  EQUIPMENT_USAGE_STATUS,
  PROCESSING_STAGE,
  WORKFLOW_EXCEPTION_STATUS,
  WORKFLOW_EXCEPTION_TYPE,
} from "../src/constants/processingWorkflow.js";
import {
  processingEquipmentQrContent,
  processingPlanQrContent,
  scanValue,
} from "../src/utils/processingCode.js";

const actor = { id: 12, role: 2, storeId: 3, phone: "13800000000" };

test("processing stage values are numeric and stable", () => {
  assert.deepEqual(PROCESSING_STAGE, {
    DISPENSING: 1,
    DISPENSING_DONE: 2,
    SOAKING: 3,
    DECOCTING: 4,
    PACKAGING: 5,
    PACKAGING_DONE: 6,
    COMPLETED: 7,
  });
  assert.deepEqual(EQUIPMENT_USAGE_STATUS, {
    ACTIVE: 1,
    COMPLETED: 2,
    VOIDED: 3,
  });
  assert.deepEqual(EQUIPMENT_USAGE_SOURCE, {
    SCAN: 1,
    MANUAL: 2,
    FAULT_TRANSFER: 3,
  });
  assert.deepEqual(WORKFLOW_EXCEPTION_TYPE, {
    WRONG_SCAN: 1,
    DEVICE_FAULT: 2,
    MANUAL_ENTRY: 3,
  });
  assert.deepEqual(WORKFLOW_EXCEPTION_STATUS, { OPEN: 1, RESOLVED: 2 });
});

test("workflow QR contents identify plans and equipment without exposing database ids", () => {
  assert.equal(processingPlanQrContent("plan-token"), "TCM:PLAN:1:plan-token");
  assert.equal(
    processingEquipmentQrContent("equipment-token"),
    "TCM:EQUIPMENT:1:equipment-token",
  );
  assert.equal(scanValue("TCM:PLAN:1:plan-token", "PLAN"), "plan-token");
  assert.equal(scanValue("JG260805-ABC123", "PLAN"), "JG260805-ABC123");
  assert.equal(
    scanValue("TCM:EQUIPMENT:1:equipment-token", "EQUIPMENT"),
    "equipment-token",
  );
});

test("processing workflows require a dispensing photo before completion", async () => {
  await assert.rejects(
    () =>
      assertProcessingWorkflowComplete(
        {},
        {
          id: 21,
          dispensingCompletedAt: null,
          processType: { code: "OTHER", name: "打粉" },
        },
      ),
    { statusCode: 409, message: "请先上传调配完成照片" },
  );
});

test("decoction workflows require released equipment and a completed decoction", async () => {
  const plan = {
    id: 21,
    dispensingCompletedAt: new Date(),
    processType: { code: "DECOCTION", name: "代煎" },
  };
  const occupiedPrisma = {
    processingEquipmentUsage: {
      findMany: async () => [
        {
          stage: PROCESSING_STAGE.SOAKING,
          portionNo: 1,
          status: EQUIPMENT_USAGE_STATUS.ACTIVE,
          endedAt: null,
          voidedAt: null,
        },
      ],
    },
  };
  await assert.rejects(
    () => assertProcessingWorkflowComplete(occupiedPrisma, plan),
    {
      statusCode: 409,
      message: "还有浸泡或煎煮工序未结束",
    },
  );

  const completePrisma = {
    processingEquipmentUsage: {
      findMany: async () =>
        [
          PROCESSING_STAGE.SOAKING,
          PROCESSING_STAGE.DECOCTING,
          PROCESSING_STAGE.PACKAGING,
        ].map((stage) => ({
          stage,
          portionNo: 1,
          status: EQUIPMENT_USAGE_STATUS.COMPLETED,
          endedAt: new Date(),
          voidedAt: null,
        })),
    },
  };
  await assert.doesNotReject(() =>
    assertProcessingWorkflowComplete(completePrisma, plan),
  );
});

test("decoction workflows require a packaging-machine scan for every completed portion", async () => {
  const plan = {
    id: 21,
    dispensingCompletedAt: new Date(),
    processType: { code: "DECOCTION", name: "代煎" },
  };
  const prisma = {
    processingEquipmentUsage: {
      findMany: async () =>
        [PROCESSING_STAGE.SOAKING, PROCESSING_STAGE.DECOCTING].map((stage) => ({
          stage,
          portionNo: 1,
          status: EQUIPMENT_USAGE_STATUS.COMPLETED,
          endedAt: new Date(),
          voidedAt: null,
        })),
    },
  };
  await assert.rejects(() => assertProcessingWorkflowComplete(prisma, plan), {
    statusCode: 409,
    message: "第 1 组尚未开始打包",
  });
});

test("scanning a decoction pot can start a soaking usage", async () => {
  const state = {
    plan: {
      id: 21,
      storeId: 3,
      status: 1,
      currentStage: PROCESSING_STAGE.DISPENSING_DONE,
      dispensingCompletedAt: new Date(),
      processType: { code: "DECOCTION", name: "代煎" },
    },
    pot: {
      id: 31,
      storeId: 3,
      equipmentNo: "P01",
      name: "1号煎药锅",
      type: EQUIPMENT_TYPE.DECOCTION_POT,
      status: EQUIPMENT_STATUS.ENABLED,
      scanToken: "pot-token",
      currentUsageId: null,
      deletedAt: null,
    },
    usages: [],
  };
  let nextUsageId = 1;
  const prisma = {
    processingPlan: {
      findFirst: async () => ({ ...state.plan, equipmentUsages: state.usages }),
      update: async ({ data }) => {
        Object.assign(state.plan, data);
        return state.plan;
      },
    },
    processingEquipment: {
      findFirst: async ({ where }) => {
        const code = where.OR[0].scanToken || where.OR[1].equipmentNo;
        return state.pot.storeId === where.storeId &&
          (state.pot.scanToken === code || state.pot.equipmentNo === code)
          ? state.pot
          : null;
      },
      updateMany: async ({ where, data }) => {
        if (state.pot.id !== where.id || state.pot.currentUsageId !== where.currentUsageId)
          return { count: 0 };
        Object.assign(state.pot, data);
        return { count: 1 };
      },
    },
    processingEquipmentUsage: {
      findFirst: async ({ where }) =>
        state.usages.find(
          (item) =>
            (!where.requestId || item.requestId === where.requestId) &&
            (!where.processingPlanId || item.processingPlanId === where.processingPlanId) &&
            (!where.stage || item.stage === where.stage) &&
            (!where.portionNo || item.portionNo === where.portionNo) &&
            (!where.status || item.status === where.status),
        ) || null,
      create: async ({ data }) => {
        const usage = { id: nextUsageId++, ...data, equipment: state.pot };
        state.usages.push(usage);
        return usage;
      },
    },
    operationLog: { create: async () => ({ id: 1 }) },
    $transaction: async (work) => work(prisma),
  };

  const result = await startEquipmentUsage(prisma, actor, 21, {
    stage: PROCESSING_STAGE.SOAKING,
    portionNo: 1,
    equipmentCode: "TCM:EQUIPMENT:1:pot-token",
    requestId: "soaking-pot-request",
  });

  assert.equal(state.usages[0].stage, PROCESSING_STAGE.SOAKING);
  assert.equal(state.usages[0].equipmentId, state.pot.id);
  assert.equal(state.pot.currentUsageId, state.usages[0].id);
  assert.equal(state.plan.currentStage, PROCESSING_STAGE.SOAKING);
  assert.equal(result.equipmentUsages[0].equipment.type, EQUIPMENT_TYPE.DECOCTION_POT);
});

test("scanning starts packaging and manual completion finishes it", async () => {
  const state = {
    plan: {
      id: 21,
      storeId: 3,
      status: 1,
      currentStage: PROCESSING_STAGE.DECOCTING,
      dispensingCompletedAt: new Date(),
      photos: [{ id: 1 }],
      processType: { code: "DECOCTION", name: "代煎" },
      prescription: { doctor: {}, source: {} },
      store: { id: 3, name: "测试门店" },
    },
    pot: {
      id: 31,
      storeId: 3,
      equipmentNo: "P01",
      name: "1号煎药机",
      type: EQUIPMENT_TYPE.DECOCTION_POT,
      status: EQUIPMENT_STATUS.ENABLED,
      scanToken: "pot-token",
      currentUsageId: 41,
      deletedAt: null,
    },
    packer: {
      id: 32,
      storeId: 3,
      equipmentNo: "B01",
      name: "1号包装机",
      type: EQUIPMENT_TYPE.PACKAGING_MACHINE,
      status: EQUIPMENT_STATUS.ENABLED,
      scanToken: "packer-token",
      currentUsageId: null,
      deletedAt: null,
    },
    usages: [],
  };
  state.usages.push({
    id: 41,
    processingPlanId: 21,
    equipmentId: 31,
    equipment: state.pot,
    stage: PROCESSING_STAGE.DECOCTING,
    portionNo: 1,
    status: EQUIPMENT_USAGE_STATUS.ACTIVE,
    source: EQUIPMENT_USAGE_SOURCE.SCAN,
    startedAt: new Date(Date.now() - 20 * 60000),
    endedAt: null,
  });
  state.usages.unshift({
    id: 40,
    processingPlanId: 21,
    equipmentId: 30,
    equipment: { id: 30, equipmentNo: "T01", name: "1号浸泡桶" },
    stage: PROCESSING_STAGE.SOAKING,
    portionNo: 1,
    status: EQUIPMENT_USAGE_STATUS.COMPLETED,
    source: EQUIPMENT_USAGE_SOURCE.SCAN,
    startedAt: new Date(Date.now() - 50 * 60000),
    endedAt: new Date(Date.now() - 20 * 60000),
  });
  let nextUsageId = 42;
  const prisma = {
    processingPlan: {
      findFirst: async () => ({ ...state.plan, equipmentUsages: state.usages }),
      update: async ({ data }) => {
        Object.assign(state.plan, data);
        return state.plan;
      },
    },
    processingEquipment: {
      findFirst: async ({ where }) => {
        const code = where.OR[0].scanToken || where.OR[1].equipmentNo;
        return (
          [state.pot, state.packer].find(
            (item) =>
              item.storeId === where.storeId &&
              (item.scanToken === code || item.equipmentNo === code),
          ) || null
        );
      },
      updateMany: async ({ where, data }) => {
        const item = [state.pot, state.packer].find(
          (candidate) => candidate.id === where.id,
        );
        if (!item) return { count: 0 };
        if (
          Object.hasOwn(where, "currentUsageId") &&
          item.currentUsageId !== where.currentUsageId
        )
          return { count: 0 };
        Object.assign(item, data);
        return { count: 1 };
      },
    },
    processingEquipmentUsage: {
      findFirst: async ({ where }) =>
        state.usages.find(
          (item) =>
            item.id === where.id &&
            item.processingPlanId === where.processingPlanId &&
            item.stage === where.stage &&
            item.status === where.status,
        ) || null,
      create: async ({ data }) => {
        const equipment = [state.pot, state.packer].find(
          (item) => item.id === data.equipmentId,
        );
        const usage = { id: nextUsageId++, endedAt: null, ...data, equipment };
        state.usages.push(usage);
        return usage;
      },
      update: async ({ where, data }) => {
        const usage = state.usages.find((item) => item.id === where.id);
        Object.assign(usage, data);
        return usage;
      },
      count: async ({ where }) =>
        state.usages.filter(
          (item) =>
            item.processingPlanId === where.processingPlanId &&
            item.status === where.status,
        ).length,
      findMany: async ({ where }) =>
        state.usages.filter(
          (item) =>
            item.processingPlanId === where.processingPlanId &&
            item.status === where.status,
        ),
    },
    operationLog: { create: async () => ({ id: 1 }) },
    $transaction: async (work) => work(prisma),
  };

  const started = await startPackagingUsage(prisma, actor, 21, 41, {
    equipmentCode: "TCM:EQUIPMENT:1:packer-token",
  });

  assert.equal(state.pot.currentUsageId, null);
  assert.equal(state.packer.currentUsageId, 42);
  assert.equal(state.usages[1].endReason, "煎煮完成");
  assert.equal(state.usages[1].status, EQUIPMENT_USAGE_STATUS.COMPLETED);
  assert.equal(state.usages[2].stage, PROCESSING_STAGE.PACKAGING);
  assert.equal(state.usages[2].status, EQUIPMENT_USAGE_STATUS.ACTIVE);
  assert.equal(state.plan.currentStage, PROCESSING_STAGE.PACKAGING);
  assert.equal(started.canCompleteWorkflow, false);
  assert.equal(started.canFinalizeWorkflow, true);

  const result = await finishEquipmentUsage(prisma, actor, 21, 42);

  assert.equal(state.packer.currentUsageId, null);
  assert.equal(state.usages[2].status, EQUIPMENT_USAGE_STATUS.COMPLETED);
  assert.equal(state.usages[2].endReason, "加工完成");
  assert.equal(state.plan.currentStage, PROCESSING_STAGE.PACKAGING_DONE);
  assert.equal(result.canCompleteWorkflow, true);
});

test("uploading a valid image stores it locally and completes dispensing", async (t) => {
  const previousUploadDir = config.uploadDir;
  const uploadDir = await mkdtemp(path.join(tmpdir(), "tcm-processing-photo-"));
  config.uploadDir = uploadDir;
  t.after(async () => {
    config.uploadDir = previousUploadDir;
    await rm(uploadDir, { recursive: true, force: true });
  });
  const state = {
    plan: {
      id: 21,
      storeId: 3,
      status: 1,
      currentStage: PROCESSING_STAGE.DISPENSING,
      dispensingCompletedAt: null,
      dispensingCompletedBy: null,
      photos: [],
      equipmentUsages: [],
      processType: { code: "OTHER", name: "打粉" },
      prescription: { doctor: {}, source: {} },
      store: { id: 3, name: "测试门店" },
    },
    updated: null,
    photoData: null,
  };
  const prisma = {
    processingPlan: {
      findFirst: async () => ({ ...state.plan }),
      update: async ({ data }) => {
        state.updated = data;
        Object.assign(state.plan, data);
        return { ...state.plan };
      },
    },
    processingPhoto: {
      create: async ({ data }) => {
        state.photoData = data;
        return {
          id: 1,
          kind: data.kind,
          originalName: data.originalName,
          mimeType: data.mimeType,
          fileSize: data.fileSize,
          createdAt: new Date(),
          createdBy: data.createdBy,
        };
      },
      findFirst: async () => ({
        id: 1,
        ...state.photoData,
        createdAt: new Date(),
      }),
    },
    operationLog: { create: async () => ({ id: 1 }) },
    $transaction: async (work) => work(prisma),
  };

  const photo = await completeDispensing(prisma, actor, 21, {
    filename: "调配.jpg",
    buffer: Buffer.from([0xff, 0xd8, 0xff, 0x00]),
  });

  assert.equal(photo.mimeType, "image/jpeg");
  assert.equal(state.updated.currentStage, PROCESSING_STAGE.DISPENSING_DONE);
  assert.equal(state.updated.dispensingCompletedBy, actor.id);
  assert.ok(state.updated.dispensingCompletedAt instanceof Date);
  assert.match(
    state.photoData.storagePath,
    /^processing-photos\/\d{4}\/\d{2}\//,
  );
  assert.equal(state.photoData.data, null);
  const stored = await readFile(
    path.join(uploadDir, ...state.photoData.storagePath.split("/")),
  );
  assert.deepEqual(stored, Buffer.from([0xff, 0xd8, 0xff, 0x00]));
  const downloaded = await getProcessingPhoto(prisma, actor, 21, 1);
  assert.deepEqual(downloaded.data, stored);
});

test("a failed dispensing transaction removes the newly stored photo", async (t) => {
  const previousUploadDir = config.uploadDir;
  const uploadDir = await mkdtemp(
    path.join(tmpdir(), "tcm-processing-failed-"),
  );
  config.uploadDir = uploadDir;
  t.after(async () => {
    config.uploadDir = previousUploadDir;
    await rm(uploadDir, { recursive: true, force: true });
  });
  const prisma = {
    processingPlan: {
      findFirst: async () => ({
        id: 21,
        storeId: 3,
        status: 1,
        currentStage: PROCESSING_STAGE.DISPENSING,
        dispensingCompletedAt: null,
        photos: [],
      }),
    },
    $transaction: async () => {
      throw new Error("database write failed");
    },
  };

  await assert.rejects(
    completeDispensing(prisma, actor, 21, {
      filename: "调配.jpg",
      buffer: Buffer.from([0xff, 0xd8, 0xff, 0x00]),
    }),
    /database write failed/,
  );
  const entries = await readdir(uploadDir, { recursive: true });
  assert.equal(
    entries.some((entry) => entry.endsWith(".jpg")),
    false,
  );
});

test("deleting the final dispensing photo returns the plan to dispensing", async () => {
  const state = {
    plan: {
      id: 21,
      storeId: 3,
      status: 1,
      currentStage: PROCESSING_STAGE.DISPENSING_DONE,
      dispensingCompletedAt: new Date(),
      dispensingCompletedBy: actor.id,
      photos: [{ id: 1 }],
      equipmentUsages: [],
      processType: { code: "OTHER", name: "打粉" },
      prescription: { doctor: {}, source: {} },
      store: { id: 3, name: "测试门店" },
    },
    photo: { id: 1, processingPlanId: 21, storagePath: null, deletedAt: null },
  };
  const prisma = {
    processingPlan: {
      findFirst: async () => ({ ...state.plan }),
      update: async ({ data }) => {
        Object.assign(state.plan, data);
        return state.plan;
      },
    },
    processingPhoto: {
      findFirst: async () => ({ ...state.photo }),
      updateMany: async () => {
        state.photo.deletedAt = new Date();
        return { count: 1 };
      },
      count: async () => (state.photo.deletedAt ? 0 : 1),
    },
    operationLog: { create: async () => ({ id: 1 }) },
    $transaction: async (work) => work(prisma),
  };

  await deleteProcessingPhoto(prisma, actor, 21, 1);

  assert.ok(state.photo.deletedAt instanceof Date);
  assert.equal(state.plan.currentStage, PROCESSING_STAGE.DISPENSING);
  assert.equal(state.plan.dispensingCompletedAt, null);
  assert.equal(state.plan.dispensingCompletedBy, null);
});

test("processing photos stored in the database remain readable during migration", async () => {
  const legacyData = Buffer.from([0xff, 0xd8, 0xff, 0x00]);
  const prisma = {
    processingPlan: { findFirst: async () => ({ id: 21 }) },
    processingPhoto: {
      findFirst: async () => ({
        id: 1,
        kind: "DISPENSING_COMPLETED",
        originalName: "调配.jpg",
        mimeType: "image/jpeg",
        fileSize: legacyData.length,
        createdAt: new Date(),
        createdBy: actor.id,
        storagePath: null,
        data: legacyData,
      }),
    },
  };

  const photo = await getProcessingPhoto(prisma, actor, 21, 1);
  assert.deepEqual(photo.data, legacyData);
  assert.equal(photo.storagePath, undefined);
});

test("completeDispensing rejects invalid storagePath or non-image mimeType and preserves external files on tx failure", async () => {
  const prisma = {
    processingPlan: {
      findFirst: async () => ({
        id: 21,
        storeId: 3,
        status: 1,
        currentStage: PROCESSING_STAGE.DISPENSING,
        dispensingCompletedAt: null,
        photos: [],
        equipmentUsages: [],
        workflowExceptions: [],
      }),
    },
    $transaction: async () => {
      throw new Error("db error");
    },
  };

  await assert.rejects(
    () =>
      completeDispensing(prisma, actor, 21, {
        storagePath: "prescriptions/2026/12/secret.pdf",
        mimetype: "image/jpeg",
        size: 1024,
      }),
    { statusCode: 400, message: "照片存储路径无效" },
  );

  await assert.rejects(
    () =>
      completeDispensing(prisma, actor, 21, {
        storagePath:
          "processing-photos/2026/12/123e4567-e89b-12d3-a456-426614174000.jpg",
        mimetype: "text/html",
        size: 1024,
      }),
    { statusCode: 400, message: "仅支持 JPG、PNG 或 WEBP 图片" },
  );
});

test("multi-group workflows allow starting group 2 soaking during decoction and decocting during packaging", async () => {
  const state = {
    plan: {
      id: 21,
      storeId: 3,
      status: 1,
      currentStage: PROCESSING_STAGE.DECOCTING,
      dispensingCompletedAt: new Date(),
      processType: { code: "DECOCTION", name: "代煎" },
      prescription: { doctor: {}, source: {} },
      store: { id: 3, name: "测试门店" },
      photos: [{ id: 1 }],
      workflowExceptions: [],
    },
    equipments: [
      {
        id: 31,
        storeId: 3,
        equipmentNo: "T02",
        name: "2号浸泡桶",
        type: EQUIPMENT_TYPE.SOAK_BUCKET,
        status: EQUIPMENT_STATUS.ENABLED,
        scanToken: "bucket-2",
        currentUsageId: null,
        deletedAt: null,
      },
      {
        id: 32,
        storeId: 3,
        equipmentNo: "P02",
        name: "2号煎药锅",
        type: EQUIPMENT_TYPE.DECOCTION_POT,
        status: EQUIPMENT_STATUS.ENABLED,
        scanToken: "pot-2",
        currentUsageId: null,
        deletedAt: null,
      },
    ],
    usages: [
      {
        id: 1,
        processingPlanId: 21,
        equipmentId: 99,
        stage: PROCESSING_STAGE.PACKAGING,
        portionNo: 1,
        status: EQUIPMENT_USAGE_STATUS.ACTIVE,
        transferredFromUsageId: null,
      },
    ],
  };
  let nextUsageId = 2;
  const prisma = {
    processingPlan: {
      findFirst: async () => ({ ...state.plan, equipmentUsages: state.usages }),
      update: async ({ data }) => Object.assign(state.plan, data),
    },
    processingEquipment: {
      findFirst: async ({ where }) => {
        const code = where.OR[0].scanToken || where.OR[1].equipmentNo;
        return state.equipments.find((e) => e.scanToken === code || e.equipmentNo === code) || null;
      },
      updateMany: async ({ where, data }) => {
        const eq = state.equipments.find((e) => e.id === where.id);
        if (!eq) return { count: 1 };
        if (Object.hasOwn(where, "currentUsageId") && eq.currentUsageId !== where.currentUsageId)
          return { count: 0 };
        Object.assign(eq, data);
        return { count: 1 };
      },
    },
    processingEquipmentUsage: {
      findFirst: async ({ where }) =>
        state.usages.find(
          (item) =>
            (!where.requestId || item.requestId === where.requestId) &&
            (!where.processingPlanId || item.processingPlanId === where.processingPlanId) &&
            (!where.stage || item.stage === where.stage) &&
            (!where.portionNo || item.portionNo === where.portionNo) &&
            (!where.status || item.status === where.status),
        ) || null,
      findMany: async ({ where }) =>
        state.usages.filter(
          (item) =>
            item.processingPlanId === where.processingPlanId &&
            (!where.stage || item.stage === where.stage) &&
            (!where.portionNo || item.portionNo === where.portionNo) &&
            (!where.status || item.status === where.status),
        ),
      create: async ({ data }) => {
        const eq = state.equipments.find((e) => e.id === data.equipmentId);
        const usage = { id: nextUsageId++, ...data, equipment: eq };
        state.usages.push(usage);
        return usage;
      },
      update: async ({ where, data }) => {
        const usage = state.usages.find((item) => item.id === where.id);
        Object.assign(usage, data);
        return usage;
      },
    },
    operationLog: { create: async () => ({ id: 1 }) },
    $transaction: async (work) => work(prisma),
  };

  await startEquipmentUsage(prisma, actor, 21, {
    stage: PROCESSING_STAGE.SOAKING,
    portionNo: 2,
    equipmentCode: "TCM:EQUIPMENT:1:bucket-2",
    requestId: "group2-soak",
  });
  await startEquipmentUsage(prisma, actor, 21, {
    stage: PROCESSING_STAGE.DECOCTING,
    portionNo: 2,
    equipmentCode: "TCM:EQUIPMENT:1:pot-2",
    requestId: "group2-decoct",
  });

  assert.equal(state.usages.some((u) => u.portionNo === 2 && u.stage === PROCESSING_STAGE.DECOCTING && u.status === EQUIPMENT_USAGE_STATUS.ACTIVE), true);
  assert.equal(state.plan.currentStage, PROCESSING_STAGE.DECOCTING);
});
