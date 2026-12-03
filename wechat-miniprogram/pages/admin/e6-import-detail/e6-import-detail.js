import { getE6ImportDetail } from '../../../api/admin';
import { getUser } from '../../../utils/auth';
import { formatDate, maskPhone } from '../../../utils/format';

const PRESCRIPTION_STATUS = {
  0: '进行中',
  1: '已完成',
  2: '已取消'
};

const PLAN_STATUS = {
  0: '待加工',
  1: '加工中',
  2: '加工完成',
  3: '待领取',
  4: '已领取',
  5: '已取消'
};

function parsePayloadItems(raw) {
  let payload = raw;
  if (typeof payload === 'string') {
    try {
      payload = JSON.parse(payload);
    } catch {
      payload = null;
    }
  }
  const items = payload?.items;
  return Array.isArray(items)
    ? [...items].sort((a, b) => Number(a.sequence || 0) - Number(b.sequence || 0))
    : [];
}

Page({
  data: {
    id: null,
    loading: false,
    isStoreStaff: false,
    detail: null,
    items: []
  },

  onLoad(options = {}) {
    this.setData({
      id: Number(options.id) || null,
      isStoreStaff: Number(getUser()?.role) === 3
    });
  },

  onShow() {
    if (this.data.id) this.load();
  },

  async load() {
    this.setData({ loading: true });
    try {
      const data = await getE6ImportDetail(this.data.id);
      if (!data) {
        this.setData({ detail: null, items: [] });
        return;
      }
      const status = Number(data.status);
      const hasPrescription = data.prescriptionId !== null && data.prescriptionId !== undefined;
      const noActivePlan = !data.processingPlanId || Boolean(data.processingPlan?.deletedAt);
      const canConfirm = !this.data.isStoreStaff && (([0, 1, 2].includes(status) && !hasPrescription) || ([3, 6].includes(status) && noActivePlan));
      const operatorMapped = Boolean(data.operatorUserMapping?.userName?.trim());
      const isPaid = Number(data.isPaid) === 1;

      const items = parsePayloadItems(data.rawPayload).map((item, idx) => {
        const unit = item.unit || '';
        return {
          ...item,
          indexNo: idx + 1,
          singleQtyText: `${item.quantity ?? '-'}${unit}`,
          totalQtyText: `${item.totalQuantity ?? '-'}${unit}`
        };
      });

      this.setData({
        detail: {
          ...data,
          sourceCreatedAtText: formatDate(data.sourceCreatedAt) || '-',
          phoneMasked: maskPhone(data.phone) || '-',
          operatorName: data.operatorUserMapping?.userName?.trim() || data.cashierName || '-',
          salespersonName: data.salespersonUserMapping?.userName?.trim() || data.salespersonCode || '-',
          showUnmappedHint: Boolean(data.cashierName) && !operatorMapped,
          isPaid,
          paidText: isPaid ? '已付款' : '未付款',
          totalPriceText: data.totalPrice == null || data.totalPrice === '' ? '-' : Number(data.totalPrice).toFixed(2),
          hasPrescription,
          prescriptionStatusText: data.prescription ? (PRESCRIPTION_STATUS[Number(data.prescription.status)] || '-') : '-',
          planStatusText: data.processingPlan ? (PLAN_STATUS[Number(data.processingPlan.status)] || '-') : '-',
          canConfirm
        },
        items
      });
    } finally {
      this.setData({ loading: false });
    }
  },

  goPrescription() {
    const pid = this.data.detail?.prescription?.id || this.data.detail?.prescriptionId;
    if (!pid) return;
    wx.navigateTo({ url: `/pages/admin/prescription-detail/prescription-detail?id=${pid}` });
  },

  goConfirm() {
    if (!this.data.detail) return;
    wx.setStorageSync('e6ConfirmTarget', { item: this.data.detail, mergeIds: [] });
    wx.navigateTo({ url: `/pages/admin/e6-import-confirm/e6-import-confirm?id=${this.data.detail.id}` });
  }
});
