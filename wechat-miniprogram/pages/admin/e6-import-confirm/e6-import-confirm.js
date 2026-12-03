import { confirmE6Import, getE6ImportDetail, mergeE6Imports } from '../../../api/admin';
import { getUser } from '../../../utils/auth';
import { PICKUP_METHOD_OPTIONS } from '../../../utils/format';
import { loadRefData, setRefDataUserRole } from '../../../utils/reference';
import { clearResponseCache } from '../../../utils/request';

function addDays(dateStr, offset) {
  const base = dateStr ? new Date(`${dateStr}T00:00:00`) : new Date();
  base.setDate(base.getDate() + offset);
  const pad = (v) => String(v).padStart(2, '0');
  return `${base.getFullYear()}-${pad(base.getMonth() + 1)}-${pad(base.getDate())}`;
}

function todayStr() {
  return addDays('', 0);
}

function allocateBatches(totalDose, count) {
  const safeTotal = Math.max(1, Number(totalDose) || 1);
  const safeCount = Math.max(1, Math.min(safeTotal, Number(count) || 1));
  const base = Math.floor(safeTotal / safeCount);
  const remainder = safeTotal % safeCount;
  let processDate = todayStr();
  const list = [];
  for (let i = 0; i < safeCount; i += 1) {
    const dose = base + (i < remainder ? 1 : 0);
    list.push({
      totalDose: dose,
      scheduleType: 1,
      processDate,
      processTypeId: 0
    });
    processDate = addDays(processDate, dose);
  }
  return list;
}

Page({
  data: {
    id: null,
    mergeIds: [],
    hasPrescription: false,
    loading: false,
    saving: false,
    customerName: '',
    phone: '',
    doseCount: '1',
    batchCount: '1',
    doctors: [],
    doctorIndex: 0,
    doctorId: 0,
    doctorName: '请选择医生',
    processTypes: [],
    processTypeIndex: 0,
    processTypeId: 0,
    processTypeName: '请选择加工方式',
    isDecoction: false,
    bagsPerDose: '2',
    volumeMl: '200',
    pickupMethods: PICKUP_METHOD_OPTIONS,
    pickupMethod: 0,
    batches: [],
    allocatedDose: 0
  },

  async onLoad(options = {}) {
    const user = getUser() || {};
    setRefDataUserRole(Number(user.role) === 0);

    const id = Number(options.id) || null;
    const cached = wx.getStorageSync('e6ConfirmTarget') || {};
    wx.removeStorageSync('e6ConfirmTarget');
    let item = cached.item || null;
    const mergeIds = Array.isArray(cached.mergeIds) ? cached.mergeIds : [];

    this.setData({ id, mergeIds });
    wx.setNavigationBarTitle({
      title: mergeIds.length > 1 ? '合并订单并生成处方' : '确认导入并生成计划'
    });

    this.setData({ loading: true });
    try {
      const refPromise = loadRefData(['doctors', 'processTypes']);
      if (!item && id) {
        item = await getE6ImportDetail(id);
      }
      const ref = await refPromise;
      const doctors = ref.doctors || [];
      const processTypes = ref.processTypes || [];

      const initialDose = Math.max(1, Number(item?.doseCount) || 1);
      const hasPrescription = Boolean(item?.prescriptionId);
      const initialDoctorId = Number(
        item?.doctorMapping?.doctor?.id || item?.prescription?.doctor?.id || 0
      );
      const doctorIdx = initialDoctorId
        ? Math.max(0, doctors.findIndex((d) => Number(d.id) === initialDoctorId))
        : 0;
      const resolvedDoctorId = initialDoctorId || Number(doctors[0]?.id || 0);
      const resolvedDoctorName = doctors.find((d) => Number(d.id) === resolvedDoctorId)?.name || '请选择医生';

      const defaultType = processTypes[0] || {};
      const defaultTypeId = Number(defaultType.id || 0);
      const isDecoction = defaultType.code === 'DECOCTION' || defaultType.name === '代煎';

      const batches = allocateBatches(initialDose, 1);
      this.setData({
        hasPrescription,
        customerName: item?.customerName || '',
        phone: item?.phone || '',
        doseCount: String(initialDose),
        batchCount: '1',
        doctors,
        doctorIndex: doctorIdx,
        doctorId: resolvedDoctorId,
        doctorName: resolvedDoctorName,
        processTypes,
        processTypeIndex: 0,
        processTypeId: defaultTypeId,
        processTypeName: defaultType.name || '请选择加工方式',
        isDecoction,
        batches,
        allocatedDose: initialDose
      });
    } finally {
      this.setData({ loading: false });
    }
  },

  recomputeAllocated(batches) {
    return (batches || []).reduce((sum, b) => sum + (Number(b.totalDose) || 0), 0);
  },

  onFieldChange(e) {
    const field = e.currentTarget.dataset.field;
    const val = e.detail.value ?? '';
    this.setData({ [field]: val });
    if (field === 'doseCount' || field === 'batchCount') {
      const total = Number(field === 'doseCount' ? val : this.data.doseCount);
      const count = Number(field === 'batchCount' ? val : this.data.batchCount);
      if (total > 0 && count > 0 && count <= total) {
        const batches = allocateBatches(total, count);
        this.setData({ batches, allocatedDose: this.recomputeAllocated(batches) });
      }
    }
  },

  reallocate() {
    const total = Number(this.data.doseCount);
    const count = Math.max(1, this.data.batches.length);
    if (!total || total <= 0) return;
    const batches = allocateBatches(total, count);
    this.setData({ batchCount: String(batches.length), batches, allocatedDose: this.recomputeAllocated(batches) });
  },

  onDoctorChange(e) {
    const idx = Number(e.detail.value || 0);
    const doc = this.data.doctors[idx];
    if (!doc) return;
    this.setData({
      doctorIndex: idx,
      doctorId: Number(doc.id),
      doctorName: doc.name
    });
  },

  onProcessTypeChange(e) {
    const idx = Number(e.detail.value || 0);
    const type = this.data.processTypes[idx];
    if (!type) return;
    const isDecoction = type.code === 'DECOCTION' || type.name === '代煎';
    const batches = this.data.batches.map((b) => ({ ...b, processTypeId: 0 }));
    this.setData({
      processTypeIndex: idx,
      processTypeId: Number(type.id),
      processTypeName: type.name,
      isDecoction,
      batches
    });
  },

  onBatchDoseChange(e) {
    const index = Number(e.currentTarget.dataset.index);
    const dose = Math.max(0, parseInt(String(e.detail.value || '0').replace(/\D/g, ''), 10) || 0);
    const batches = this.data.batches.map((b, i) => (i === index ? { ...b, totalDose: dose } : b));
    this.setData({
      [`batches[${index}].totalDose`]: dose,
      allocatedDose: this.recomputeAllocated(batches)
    });
  },

  onBatchScheduleChange(e) {
    const index = Number(e.currentTarget.dataset.index);
    const scheduleType = Number(e.currentTarget.dataset.schedule);
    const cur = this.data.batches[index];
    this.setData({
      [`batches[${index}].scheduleType`]: scheduleType,
      [`batches[${index}].processDate`]: scheduleType === 1 ? (cur.processDate || todayStr()) : ''
    });
  },

  onBatchDateChange(e) {
    const index = Number(e.currentTarget.dataset.index);
    this.setData({ [`batches[${index}].processDate`]: e.detail.value || '' });
  },

  onBatchTypeChange(e) {
    const index = Number(e.currentTarget.dataset.index);
    const typeId = Number(e.currentTarget.dataset.typeid);
    this.setData({ [`batches[${index}].processTypeId`]: typeId });
  },

  addBatch() {
    const total = Number(this.data.doseCount) || 0;
    if (total <= 0 || this.data.batches.length >= total) return;
    const batches = [
      ...this.data.batches,
      { totalDose: 1, scheduleType: 1, processDate: todayStr(), processTypeId: 0 }
    ];
    this.setData({
      batches,
      batchCount: String(batches.length),
      allocatedDose: this.recomputeAllocated(batches)
    });
  },

  removeBatch(e) {
    if (this.data.batches.length <= 1) return;
    const index = Number(e.currentTarget.dataset.index);
    const batches = this.data.batches.filter((_, i) => i !== index);
    this.setData({
      batches,
      batchCount: String(batches.length),
      allocatedDose: this.recomputeAllocated(batches)
    });
  },

  onPickupMethodTap(e) {
    this.setData({ pickupMethod: Number(e.currentTarget.dataset.value) });
  },

  async submit() {
    const totalDose = Number(this.data.doseCount) || 0;
    if (!totalDose || totalDose <= 0) {
      return wx.showToast({ title: '请输入有效的总剂数', icon: 'none' });
    }
    if (!this.data.hasPrescription && !this.data.doctorId) {
      return wx.showToast({ title: '请选择系统医生', icon: 'none' });
    }
    if (!this.data.processTypeId) {
      return wx.showToast({ title: '请选择加工方式', icon: 'none' });
    }
    if (this.data.allocatedDose !== totalDose) {
      return wx.showToast({ title: `各批剂数之和需等于 ${totalDose} 剂`, icon: 'none' });
    }
    if (this.data.batches.some((b) => !b.totalDose || Number(b.totalDose) <= 0 || (b.scheduleType === 1 && !b.processDate))) {
      return wx.showToast({ title: '请完整填写每批剂数与日期', icon: 'none' });
    }
    if (this.data.isDecoction && (!Number(this.data.bagsPerDose) || !Number(this.data.volumeMl))) {
      return wx.showToast({ title: '请填写代煎袋数和毫升数', icon: 'none' });
    }

    const bagsPerDose = Number(this.data.bagsPerDose) || 2;
    const volumeMl = Number(this.data.volumeMl) || 200;

    const batchPayloads = this.data.batches.map((b) => {
      const item = {
        totalDose: Number(b.totalDose),
        scheduleType: b.scheduleType,
        processDate: b.scheduleType === 1 ? b.processDate : null
      };
      if (b.processTypeId > 0) item.processTypeId = b.processTypeId;
      if (this.data.isDecoction) {
        item.bagCount = Number(b.totalDose) * bagsPerDose;
        item.volumeMl = volumeMl;
      }
      return item;
    });

    const first = this.data.batches[0];
    const payload = {
      customerName: this.data.customerName.trim(),
      phone: this.data.phone.trim(),
      doseCount: totalDose,
      processTypeId: this.data.processTypeId,
      pickupMethod: this.data.pickupMethod,
      batches: batchPayloads,
      scheduleType: first ? first.scheduleType : 1,
      processDate: first && first.scheduleType === 1 ? first.processDate : null
    };
    if (this.data.isDecoction) {
      payload.bagsPerDose = bagsPerDose;
      payload.volumeMl = volumeMl;
    }
    if (this.data.doctorId > 0) payload.doctorId = this.data.doctorId;

    this.setData({ saving: true });
    try {
      if (this.data.mergeIds.length > 1) {
        await mergeE6Imports({ ...payload, ids: this.data.mergeIds });
        wx.showToast({ title: '已合并生成处方', icon: 'success' });
      } else {
        await confirmE6Import(this.data.id, payload);
        wx.showToast({ title: '已导入并生成计划', icon: 'success' });
      }
      clearResponseCache();
      setTimeout(() => wx.navigateBack(), 500);
    } finally {
      this.setData({ saving: false });
    }
  }
});
