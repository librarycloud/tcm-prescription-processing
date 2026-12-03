import { getE6Imports, rejectE6Import, revalidateE6Import } from '../../../api/admin';
import { getUser } from '../../../utils/auth';
import { formatDate, maskPhone } from '../../../utils/format';
import { clearResponseCache } from '../../../utils/request';
import { getGlobalStoreId } from '../../../utils/store-scope';

const STATUS_OPTIONS = [
  { value: '', label: '全部状态' },
  { value: 0, label: '待确认' },
  { value: 1, label: '待映射' },
  { value: 2, label: '导入异常' },
  { value: 3, label: '已生成处方' },
  { value: 4, label: '已驳回' },
  { value: 5, label: '已取消' },
  { value: 6, label: '数据冲突' },
  { value: 7, label: '处理中' }
];

const STATUS_THEME = {
  0: 'warning',
  1: 'warning',
  2: 'danger',
  3: 'success',
  4: 'default',
  5: 'default',
  6: 'danger',
  7: 'primary'
};

function today() {
  const date = new Date();
  const pad = (value) => String(value).padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
}

function statusLabel(value) {
  return STATUS_OPTIONS.find((item) => item.value === Number(value))?.label || '未知状态';
}

function decorateImport(item, selectedIds, isStoreStaff) {
  const status = Number(item.status);
  const hasPrescription = item.prescriptionId !== null && item.prescriptionId !== undefined;
  const noActivePlan = !item.processingPlanId || Boolean(item.processingPlan?.deletedAt);
  const canConfirm = !isStoreStaff && (([0, 1, 2].includes(status) && !hasPrescription) || ([3, 6].includes(status) && noActivePlan));
  const canReview = !isStoreStaff && [0, 1, 2].includes(status) && !hasPrescription;
  const isPaid = Number(item.isPaid) === 1;
  const operatorMapped = Boolean(item.operatorUserMapping?.userName?.trim());
  const operatorName = item.operatorUserMapping?.userName?.trim() || item.cashierName || '-';
  const salespersonName = item.salespersonUserMapping?.userName?.trim() || item.salespersonCode || '-';

  return {
    ...item,
    phoneMasked: maskPhone(item.phone),
    sourceCreatedAtText: formatDate(item.sourceCreatedAt) || '-',
    totalPriceText: item.totalPrice == null || item.totalPrice === '' ? '-' : Number(item.totalPrice).toFixed(2),
    paidText: isPaid ? '已付款' : '未付款',
    paidTheme: isPaid ? 'success' : 'warning',
    statusText: statusLabel(status),
    statusTheme: STATUS_THEME[status] || 'default',
    operatorName,
    operatorMapped,
    showUnmappedHint: Boolean(item.cashierName) && !operatorMapped,
    salespersonName,
    canConfirm,
    canReview,
    selected: selectedIds.includes(Number(item.id))
  };
}

Page({
  data: {
    isSuperAdmin: false,
    isStoreStaff: false,
    storeId: '',
    keyword: '',
    todayDate: today(),
    orderDate: today(),
    statusOptions: STATUS_OPTIONS,
    statusIndex: 0,
    status: '',
    page: 1,
    pageSize: 15,
    pages: 1,
    total: 0,
    list: [],
    selectedIds: [],
    loading: false,
    loadingMore: false,
    actionLoading: false
  },

  onShow() {
    const user = getUser() || {};
    const isSuperAdmin = Number(user.role) === 0;
    const isStoreStaff = Number(user.role) === 3;
    const storeId = isSuperAdmin ? getGlobalStoreId() : '';
    this.setData({ isSuperAdmin, isStoreStaff, storeId, page: 1 });
    this.load(1);
  },

  async onPullDownRefresh() {
    clearResponseCache();
    this.setData({ page: 1, selectedIds: [] });
    try {
      await this.load(1);
    } finally {
      wx.stopPullDownRefresh();
    }
  },

  onStoreChange(e) {
    this.setData({ storeId: e.detail.storeId || '', page: 1, selectedIds: [] });
    this.load(1);
  },

  onStoreSync(e) {
    const storeId = e.detail.storeId || '';
    if (storeId !== this.data.storeId) {
      this.setData({ storeId, page: 1, selectedIds: [] });
      this.load(1);
    }
  },

  onKeywordChange(e) {
    this.setData({ keyword: e.detail.value || '' });
  },

  search() {
    this.setData({ page: 1, selectedIds: [] });
    this.load(1);
  },

  selectToday() {
    this.setData({ orderDate: this.data.todayDate, page: 1, selectedIds: [] });
    this.load(1);
  },

  selectAllDates() {
    this.setData({ orderDate: '', page: 1, selectedIds: [] });
    this.load(1);
  },

  onDateChange(e) {
    this.setData({ orderDate: e.detail.value || '', page: 1, selectedIds: [] });
    this.load(1);
  },

  onStatusChange(e) {
    const statusIndex = Number(e.detail.value || 0);
    const status = STATUS_OPTIONS[statusIndex]?.value;
    this.setData({ statusIndex, status: status === undefined ? '' : status, page: 1, selectedIds: [] });
    this.load(1);
  },

  async load(page = 1, append = false) {
    if (append) {
      this.setData({ loadingMore: true });
    } else {
      this.setData({ loading: true });
    }
    try {
      const data = await getE6Imports({
        keyword: this.data.keyword.trim(),
        orderDate: this.data.orderDate,
        status: this.data.status,
        ...(this.data.isSuperAdmin && this.data.storeId ? { storeId: this.data.storeId } : {}),
        page,
        pageSize: this.data.pageSize
      });
      const selectedIds = append ? this.data.selectedIds : [];
      const newItems = (data?.list || []).map((item) => decorateImport(item, selectedIds, this.data.isStoreStaff));
      const pagination = data?.pagination || {};
      if (append) {
        const start = this.data.list.length;
        const patch = {
          page,
          pages: Math.max(1, pagination.pages || 1),
          total: pagination.total || this.data.list.length + newItems.length
        };
        newItems.forEach((item, idx) => {
          patch[`list[${start + idx}]`] = item;
        });
        this.setData(patch);
      } else {
        this.setData({
          list: newItems,
          selectedIds: [],
          page,
          pages: Math.max(1, pagination.pages || 1),
          total: pagination.total || newItems.length
        });
      }
    } finally {
      this.setData({ loading: false, loadingMore: false });
    }
  },

  onReachBottom() {
    if (this.data.loading || this.data.loadingMore || this.data.page >= this.data.pages) return;
    this.load(this.data.page + 1, true);
  },

  toggleSelect(e) {
    const id = Number(e.currentTarget.dataset.id);
    if (!id || this.data.isStoreStaff) return;
    const item = this.data.list.find((row) => Number(row.id) === id);
    if (!item || !item.canReview) return;
    const exists = this.data.selectedIds.includes(id);
    const selectedIds = exists
      ? this.data.selectedIds.filter((val) => val !== id)
      : [...this.data.selectedIds, id];
    const idx = this.data.list.findIndex((row) => Number(row.id) === id);
    this.setData({
      selectedIds,
      [`list[${idx}].selected`]: !exists
    });
  },

  goDetail(e) {
    const id = e.currentTarget.dataset.id;
    if (!id) return;
    wx.navigateTo({ url: `/pages/admin/e6-import-detail/e6-import-detail?id=${id}` });
  },

  goConfirm(e) {
    const id = Number(e.currentTarget.dataset.id);
    const item = this.data.list.find((row) => Number(row.id) === id);
    if (!item) return;
    wx.setStorageSync('e6ConfirmTarget', { item, mergeIds: [] });
    wx.navigateTo({ url: `/pages/admin/e6-import-confirm/e6-import-confirm?id=${id}` });
  },

  goMergeConfirm() {
    const mergeItems = this.data.list.filter((row) => this.data.selectedIds.includes(Number(row.id)) && row.canReview);
    if (mergeItems.length < 2) return;
    wx.setStorageSync('e6ConfirmTarget', {
      item: mergeItems[0],
      mergeIds: mergeItems.map((row) => Number(row.id))
    });
    wx.navigateTo({ url: `/pages/admin/e6-import-confirm/e6-import-confirm?id=${mergeItems[0].id}&merge=1` });
  },

  async revalidate(e) {
    const id = Number(e.currentTarget.dataset.id);
    if (!id || this.data.actionLoading) return;
    this.setData({ actionLoading: true });
    try {
      await revalidateE6Import(id);
      wx.showToast({ title: '已完成重新校验', icon: 'success' });
      clearResponseCache();
      await this.load(1);
    } finally {
      this.setData({ actionLoading: false });
    }
  },

  reject(e) {
    const id = Number(e.currentTarget.dataset.id);
    const item = this.data.list.find((row) => Number(row.id) === id);
    if (!item || this.data.actionLoading) return;
    wx.showModal({
      title: '驳回E6订单',
      editable: true,
      placeholderText: '请输入驳回原因（必填）',
      confirmColor: '#d54941',
      success: async (res) => {
        if (!res.confirm) return;
        const reason = String(res.content || '').trim();
        if (!reason) {
          wx.showToast({ title: '请填写驳回原因', icon: 'none' });
          return;
        }
        this.setData({ actionLoading: true });
        try {
          await rejectE6Import(id, { reason });
          wx.showToast({ title: '已驳回订单', icon: 'success' });
          clearResponseCache();
          await this.load(1);
        } finally {
          this.setData({ actionLoading: false });
        }
      }
    });
  },

  noop() {}
});
