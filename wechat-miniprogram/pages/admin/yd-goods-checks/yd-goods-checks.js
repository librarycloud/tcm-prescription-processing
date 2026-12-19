import { safeScanCode } from '../utils/scanner';
import {
  addInitialGoodsCheckCount,
  createGoodsCheck,
  getGoodsCheckCandidates,
  getGoodsCheckDetail,
  getGoodsChecks,
  getStores,
  getE6PharmacyLocations,
  recountGoodsCheckItem,
  updateGoodsCheckLocation
} from '../../../api/admin';
import { getUser } from '../../../utils/auth';
import { clearResponseCache } from '../../../utils/request';
import { getGlobalStoreId } from '../../../utils/store-scope';

let candidateSearchTimer;
let candidateRequestId = 0;

function canSearchKeyword(value) {
  const keyword = String(value || '').trim();
  return (keyword.match(/[\u4e00-\u9fff]/g) || []).length >= 2 || /\d{4}/.test(keyword);
}

function decodePageParam(value) {
  let text = String(value || '');
  for (let index = 0; index < 2 && /%[0-9a-f]{2}/i.test(text); index += 1) {
    try {
      const decoded = decodeURIComponent(text);
      if (decoded === text) break;
      text = decoded;
    } catch (error) {
      break;
    }
  }
  return text;
}

function numberText(value) {
  if (value === null || value === undefined || value === '') return '-';
  const number = Number(value || 0);
  return Number.isInteger(number) ? String(number) : number.toFixed(3).replace(/0+$/, '').replace(/\.$/, '');
}

function dateText(value) {
  return value ? String(value).slice(0, 10) : '-';
}

function checkStatusMeta(status) {
  const num = Number(status);
  if (num === 2) return { text: '盘点完成', theme: 'success' };
  if (num === 1) return { text: '盘点中', theme: 'primary' };
  return { text: '待盘点', theme: 'warning' };
}

function decorateCheck(item) {
  const summary = item.summary || {};
  const total = Number(summary.total || 0);
  const counted = Number(summary.counted || 0);
  const adjustment = Number(summary.adjustment || 0);
  const progressPercent = total > 0 ? Math.min(100, Math.round((counted / total) * 100)) : 0;
  const meta = checkStatusMeta(item.status);
  return {
    ...item,
    statusText: meta.text,
    statusTheme: meta.theme,
    totalCount: total,
    countedCount: counted,
    diffCount: adjustment,
    progressPercent
  };
}

function detailItemStatus(row) {
  const reviewStatus = Number(row.reviewStatus || 0);
  const status = Number(row.checkStatus || 0);
  if (reviewStatus === 2) return { text: '复核未通过', theme: 'danger' };
  if (reviewStatus === 0 && (status === 3 || status === 4)) return { text: '复盘待复核', theme: 'warning' };
  if (reviewStatus === 0 && status !== 0) return { text: '待复核', theme: 'warning' };
  if (row.needsAdjustment && status === 4) return { text: '需调整库存', theme: 'danger' };
  if (status === 2) return { text: '待复盘', theme: 'warning' };
  if (status === 5) return { text: '新增批号', theme: 'primary' };
  if (status === 6) return { text: '已确认', theme: 'success' };
  if (row.firstCountQty === null || row.firstCountQty === undefined) return { text: '未盘', theme: 'default' };
  return { text: '已盘', theme: 'primary' };
}

function decorateDetailItem(row, rowIndex = 0, isStoreStaff = false) {
  const product = row.product || {};
  const firstQty = row.firstCountQty === null || row.firstCountQty === undefined ? null : Number(row.firstCountQty);
  const recountQty = row.recountQty === null || row.recountQty === undefined ? null : Number(row.recountQty);
  const systemQty = recountQty === null
    ? Number(row.systemQty ?? 0)
    : Number(row.recountSystemQty ?? row.systemQty ?? 0);
  const effectiveQty = recountQty === null ? firstQty : recountQty;
  const diff = effectiveQty === null ? null : (row.difference !== undefined ? Number(row.difference) : effectiveQty - systemQty);

  const canEditInitial = Boolean(row.canEditInitial);
  const canEditRecount = Boolean(row.canEditRecount);
  const itemId = Number(row.id || row.checkItemId || 0);
  const canStartRecount = Boolean(row.needsRecount) && recountQty === null && itemId > 0;
  const canEditLocation = itemId > 0 && firstQty !== null && Number(row.reviewStatus || 0) !== 1 && (!isStoreStaff || canEditInitial || canEditRecount);

  let actionLabel = '';
  let actionMode = '';
  if (canEditRecount) {
    actionLabel = '修改复盘';
    actionMode = 'recount';
  } else if (firstQty === null) {
    actionLabel = '录入初盘';
    actionMode = 'initial';
  } else if (canStartRecount) {
    actionLabel = '录入复盘';
    actionMode = 'recount';
  } else if (canEditInitial) {
    actionLabel = '修改初盘';
    actionMode = 'initial';
  } else if (canEditLocation) {
    actionLabel = '修改货位';
    actionMode = 'location';
  }

  const badge = detailItemStatus(row);
  const systemLoc = [row.systemLocationCode, row.systemLocationName].filter(Boolean).join('-') || '未设置';
  const countLoc = [row.countLocationCode, row.countLocationName].filter(Boolean).join('-');
  const retailPrice = product.retailPrice ?? row.retailPrice;

  return {
    ...row,
    _rowKey: itemId > 0 ? `item_${itemId}` : `miss_${row.productId}_${row.batchNo || ''}_${row.systemLocationName || rowIndex}`,
    checkItemId: itemId,
    product,
    retailPriceText: retailPrice === null || retailPrice === undefined || retailPrice === '' ? '' : Number(retailPrice).toFixed(2),
    systemLoc,
    countLoc,
    systemQtyText: numberText(systemQty),
    firstCountText: firstQty === null ? '-' : numberText(firstQty),
    recountText: recountQty === null ? '-' : numberText(recountQty),
    differenceText: diff === null ? '-' : numberText(diff),
    statusText: badge.text,
    statusTheme: badge.theme,
    actionLabel,
    actionMode,
    canEditInitial,
    canEditRecount,
    canStartRecount,
    canEditLocation,
    productionDateText: dateText(row.productionDate),
    expiryDateText: dateText(row.expiryDate)
  };
}

function decorateInventory(row, isStoreStaff = false) {
  const firstCountQty = row.firstCountQty === null || row.firstCountQty === undefined ? null : Number(row.firstCountQty);
  const recountQty = row.recountQty === null || row.recountQty === undefined ? null : Number(row.recountQty);
  const systemQty = recountQty === null
    ? Number(row.systemQty ?? row.quantity ?? 0)
    : Number(row.recountSystemQty ?? row.quantity ?? 0);
  const effectiveCountQty = recountQty === null ? firstCountQty : recountQty;
  const difference = isStoreStaff || effectiveCountQty === null
    ? null
    : (row.difference !== undefined && row.difference !== null ? Number(row.difference) : Math.round((effectiveCountQty - systemQty) * 1000) / 1000);
  const canEditLocation = Boolean(row.checkItemId) && firstCountQty !== null && Number(row.reviewStatus || 0) !== 1 && (!isStoreStaff || Boolean(row.canEditInitial) || Boolean(row.canEditRecount));
  return {
    ...row,
    canEditLocation,
    productionDateText: dateText(row.productionDate),
    expiryDateText: dateText(row.expiryDate),
    priceText: row.price === null || row.price === undefined ? '-' : Number(row.price).toFixed(2),
    firstCountText: firstCountQty === null ? '-' : numberText(firstCountQty),
    recountText: recountQty === null ? '-' : numberText(recountQty),
    differenceText: difference === null ? '-' : numberText(difference)
  };
}

function candidateProducts(rows) {
  const products = new Map();
  rows.forEach((row) => {
    if (!row.product || products.has(row.product.id)) return;
    const inventories = rows.filter((item) => Number(item.productId) === Number(row.product.id) && !item.manualBatch);
    const totalQuantity = inventories.reduce((sum, item) => sum + Number(item.quantity || 0), 0);
    products.set(row.product.id, {
      ...row.product,
      retailPriceText: Number(row.product.retailPrice || 0).toFixed(2),
      inventoryCount: inventories.length,
      batchCount: inventories.length,
      totalQuantity,
      totalQuantityText: numberText(totalQuantity)
    });
  });
  return [...products.values()];
}

function filterCandidateRows(rows, filter, isStoreStaff = false, actorId = null) {
  if (filter === 'missing') return rows.filter((row) => !row.manualBatch && !row.counted);
  if (filter === 'counted') return rows.filter((row) => !row.manualBatch && row.counted);
  if (filter === 'recount') return rows.filter((row) => !row.manualBatch && row.needsRecount && row.checkItemId);
  if (filter === 'adjustment') {
    return rows.filter((row) => !row.manualBatch && (isStoreStaff
      ? (Number(row.locationStatus || 0) === 1 || Number(row.checkStatus) === 4 || Number(row.checkStatus) === 5)
      : Boolean(row.needsAdjustment)));
  }
  if (filter === 'mine') {
    if (!isStoreStaff && actorId) {
      return rows.filter((row) => !row.manualBatch && (Number(row.firstCountedBy) === Number(actorId) || Number(row.recountedBy) === Number(actorId)));
    }
    return rows.filter((row) => !row.manualBatch && row.counted);
  }
  return rows;
}

Page({
  data: {
    initialCheckId: null,
    initialProductId: null,
    initialKeyword: '',
    initialCandidateFilter: '',
    checksLoading: false,
    checks: [],
    selectedCheck: null,
    isSuperAdmin: false,
    isStoreStaff: false,
    storeId: '',
    stores: [],
    locations: [],
    locationOptions: [{ code: '', name: '', displayLabel: '默认使用系统货位' }],
    locationPickerIndex: 0,
    createStoreIndex: 0,
    createStoreId: null,
    createStoreName: '请选择门店',
    createVisible: false,
    checkName: '',
    creating: false,
    keyword: '',
    detailStatusFilter: '',
    detailPage: 1,
    detailPages: 1,
    detailTotal: 0,
    detailLoading: false,
    detailItems: [],
    candidateFilterOptions: [
      { value: '', label: '全部条目' },
      { value: 'counted', label: '已盘' },
      { value: 'mine', label: '我的记录' },
      { value: 'missing', label: '漏盘' },
      { value: 'recount', label: '待复盘' },
      { value: 'adjustment', label: '有差异' }
    ],
    candidateFilterIndex: 0,
    candidateFilter: '',
    candidateSearched: false,
    candidateLoading: false,
    candidates: [],
    candidateProducts: [],
    selectedProduct: null,
    selectedInventories: [],
    countVisible: false,
    countForm: {
      mode: 'initial',
      itemId: null,
      product: null,
      batchNo: '',
      locationCode: '',
      locationName: '',
      origLocationCode: '',
      origSystemLocationCode: '',
      origSystemLocationName: '',
      systemQty: '0',
      countQty: '',
      editing: false,
      manualBatch: false
    },
    saving: false
  },

  onHide() {
    clearTimeout(candidateSearchTimer);
  },

  onUnload() {
    clearTimeout(candidateSearchTimer);
    candidateRequestId += 1;
  },

  async onPullDownRefresh() {
    clearResponseCache();
    try {
      await this.loadChecks();
      if (this.data.selectedCheck) {
        const refreshedCheck = this.data.checks.find(
          (item) => Number(item.id) === Number(this.data.selectedCheck.id)
        );
        if (refreshedCheck) this.setData({ selectedCheck: refreshedCheck });
        if (this.data.keyword.trim() || this.data.selectedProduct) {
          await this.searchCandidates(true, true);
        } else {
          await this.loadDetailItems(this.data.detailPage);
        }
      }
    } finally {
      wx.stopPullDownRefresh();
    }
  },

  onLoad(options = {}) {
    const checkId = Number(options.checkId);
    const productId = Number(options.productId);
    const initialKeyword = decodePageParam(options.keyword);
    const initialCandidateFilter = decodePageParam(options.candidateFilter);
    this.setData({
      ...(checkId ? { initialCheckId: checkId } : {}),
      ...(productId ? { initialProductId: productId } : {}),
      initialKeyword,
      initialCandidateFilter
    });
  },

  async onShow() {
    const user = getUser() || {};
    const isSuperAdmin = Number(user.role) === 0;
    const isStoreStaff = Number(user.role) === 3;
    const savedStoreId = isSuperAdmin ? getGlobalStoreId() : '';
    this.setData({
      userId: user.id || null,
      isSuperAdmin,
      isStoreStaff,
      ...(isSuperAdmin ? { storeId: savedStoreId } : {})
    });
    if (isSuperAdmin && !this.data.stores.length) {
      const data = await getStores({ page: 1, pageSize: 100, status: 1 });
      this.setData({ stores: data?.list || [] });
    }
    if (!this.data.selectedCheck) {
      await this.loadChecks();
    }
    if (this.data.initialCheckId && !this.data.selectedCheck) {
      await this.openCheckById(this.data.initialCheckId);
    }
    if (this.data.initialProductId && this.data.selectedCheck && !this.data.selectedProduct) {
      const filterIndex = this.data.candidateFilterOptions.findIndex(
        (item) => item.value === this.data.initialCandidateFilter
      );
      this.setData({
        keyword: this.data.initialKeyword,
        candidateFilterIndex: Math.max(0, filterIndex),
        candidateFilter: filterIndex >= 0 ? this.data.initialCandidateFilter : ''
      });
      await this.searchCandidates(true, true);
    } else if (this.data.selectedCheck && !this.data.selectedProduct) {
      if (this.data.keyword.trim()) {
        await this.searchCandidates(false, true);
      } else {
        await this.loadDetailItems(this.data.detailPage);
      }
    }
  },

  onStoreChange(e) {
    this.setData({ storeId: e.detail.storeId || '' });
    this.loadChecks();
  },

  onStoreSync(e) {
    const storeId = e.detail.storeId || '';
    if (storeId !== String(this.data.storeId || '')) {
      this.setData({ storeId });
      if (!this.data.selectedCheck) this.loadChecks();
    }
  },

  async loadChecks() {
    this.setData({ checksLoading: true });
    try {
      const base = { page: 1, pageSize: 100 };
      if (this.data.isSuperAdmin && this.data.storeId) base.storeId = this.data.storeId;
      const [pendingRes, ongoingRes] = await Promise.all([
        getGoodsChecks({ ...base, status: 0 }),
        getGoodsChecks({ ...base, status: 1 })
      ]);
      const merged = [...(ongoingRes?.list || []), ...(pendingRes?.list || [])]
        .sort((a, b) => String(b.createdAt || '').localeCompare(String(a.createdAt || '')))
        .map(decorateCheck);
      this.setData({ checks: merged });
    } finally {
      this.setData({ checksLoading: false });
    }
  },

  selectCheck(e) {
    const selectedCheck = this.data.checks[Number(e.currentTarget.dataset.index)];
    if (!selectedCheck) return;
    wx.navigateTo({
      url: `/pages/admin/yd-goods-checks/yd-goods-checks?checkId=${selectedCheck.id}`
    });
  },

  async openCheckById(checkId) {
    let selectedCheck = this.data.checks.find((item) => Number(item.id) === Number(checkId));
    if (!selectedCheck) {
      try {
        const fetched = await getGoodsCheckDetail(checkId, { items: 0 });
        if (fetched?.id) selectedCheck = decorateCheck(fetched);
      } catch {
        return;
      }
    }
    if (!selectedCheck) return;
    this.loadLocations(selectedCheck.storeId);
    return new Promise((resolve) => this.setData({
      selectedCheck,
      keyword: '',
      detailStatusFilter: '',
      candidateFilterIndex: 0,
      candidateFilter: '',
      detailPage: 1,
      detailItems: [],
      candidateSearched: false,
      candidates: [],
      candidateProducts: [],
      selectedProduct: null,
      selectedInventories: []
    }, async () => {
      if (!this.data.initialProductId) {
        await this.loadDetailItems(1);
      }
      resolve();
    }));
  },

  async loadDetailItems(page = 1) {
    if (!this.data.selectedCheck) return;
    this.setData({ detailLoading: true });
    try {
      const data = await getGoodsCheckDetail(this.data.selectedCheck.id, {
        page,
        pageSize: 10,
        status: this.data.detailStatusFilter || ''
      });
      const pagination = data?.pagination || {};
      const detailPages = Math.max(1, pagination.pages || 1);
      if (page > detailPages) {
        return await this.loadDetailItems(detailPages);
      }
      this.setData({
        detailPage: page,
        detailPages,
        detailTotal: pagination.total || 0,
        detailItems: (data?.items || []).map((row, idx) => decorateDetailItem(row, idx, this.data.isStoreStaff))
      });
    } finally {
      this.setData({ detailLoading: false });
    }
  },

  prevDetailPage() {
    if (this.data.detailPage <= 1) return;
    this.loadDetailItems(this.data.detailPage - 1);
  },

  nextDetailPage() {
    if (this.data.detailPage >= this.data.detailPages) return;
    this.loadDetailItems(this.data.detailPage + 1);
  },

  async loadLocations(storeId) {
    try {
      const data = await getE6PharmacyLocations({ storeId });
      const locations = (data || []).map((loc) => ({ ...loc, displayLabel: `${loc.code}-${loc.name}` }));
      this.setData({
        locations,
        locationOptions: [{ code: '', name: '', displayLabel: '默认使用系统货位' }, ...locations],
      });
    } catch (err) {
      console.error('Failed to load locations', err);
    }
  },

  backToChecks() {
    if (this.data.initialCheckId) {
      wx.navigateBack();
      return;
    }
    this.setData({
      selectedCheck: null,
      detailStatusFilter: '',
      candidateFilterIndex: 0,
      candidateFilter: '',
      detailItems: [],
      candidateSearched: false,
      candidates: [],
      candidateProducts: [],
      selectedProduct: null,
      selectedInventories: []
    });
  },

  openCreate() {
    if (this.data.isStoreStaff) return;
    const stores = this.data.stores || [];
    const globalId = this.data.storeId || getGlobalStoreId();
    const matchedIdx = globalId ? stores.findIndex((s) => String(s.id) === String(globalId)) : -1;
    const createStoreIndex = matchedIdx >= 0 ? matchedIdx : 0;
    const selectedStore = stores[createStoreIndex] || null;
    this.setData({
      createVisible: true,
      checkName: '',
      createStoreIndex,
      createStoreId: selectedStore?.id || null,
      createStoreName: selectedStore?.name || '请选择门店'
    });
  },

  closeCreate() {
    this.setData({ createVisible: false });
  },

  onCheckNameChange(e) {
    this.setData({ checkName: e.detail.value || '' });
  },

  onCreateStoreChange(e) {
    const createStoreIndex = Number(e.detail.value);
    const store = this.data.stores[createStoreIndex];
    this.setData({ createStoreIndex, createStoreId: store?.id || null, createStoreName: store?.name || '请选择门店' });
  },

  async createCheck() {
    const checkName = this.data.checkName.trim();
    if (!checkName) return wx.showToast({ title: '请输入盘点名称', icon: 'none' });
    const storeId = this.data.isSuperAdmin ? this.data.createStoreId : undefined;
    if (this.data.isSuperAdmin && !storeId) return wx.showToast({ title: '请选择门店', icon: 'none' });
    this.setData({ creating: true });
    try {
      const selectedCheck = await createGoodsCheck({ checkName, checkType: 1, ...(storeId ? { storeId } : {}) });
      this.closeCreate();
      await this.loadChecks();
      wx.navigateTo({
        url: `/pages/admin/yd-goods-checks/yd-goods-checks?checkId=${selectedCheck.id}`
      });
      wx.showToast({ title: '盘点单已创建', icon: 'success' });
    } finally {
      this.setData({ creating: false });
    }
  },

  onKeywordChange(e) {
    const keyword = e.detail.value || '';
    this.setData({ keyword }, () => {
      clearTimeout(candidateSearchTimer);
      if (!keyword.trim()) {
        candidateRequestId += 1;
        this.setData({ candidateSearched: false, candidates: [], candidateProducts: [], selectedProduct: null, selectedInventories: [] });
        if (this.data.selectedCheck) this.loadDetailItems(1);
        return;
      }
      if (!canSearchKeyword(keyword)) {
        candidateRequestId += 1;
        this.setData({ candidateSearched: false, candidates: [], candidateProducts: [], selectedProduct: null, selectedInventories: [] });
        return;
      }
      candidateSearchTimer = setTimeout(() => this.searchCandidates(), 300);
    });
  },

  onStatusChipTap(e) {
    const value = e.currentTarget.dataset.value || '';
    const idx = Math.max(0, this.data.candidateFilterOptions.findIndex((o) => o.value === value));
    const nextFilter = this.data.detailStatusFilter === value && value !== '' ? '' : value;
    clearTimeout(candidateSearchTimer);
    this.setData({
      detailStatusFilter: nextFilter,
      candidateFilterIndex: nextFilter ? idx : 0,
      candidateFilter: ['counted', 'missing', 'recount', 'mine', 'adjustment'].includes(nextFilter) ? nextFilter : ''
    }, () => {
      if (this.data.keyword.trim()) {
        this.searchCandidates(false, true);
      } else {
        this.loadDetailItems(1);
      }
    });
  },

  async searchCandidates(preserveProduct = false, force = false) {
    const keyword = this.data.keyword.trim();
    const filter = this.data.candidateFilter;
    if (!keyword) {
      candidateRequestId += 1;
      this.setData({ candidateSearched: false, candidates: [], candidateProducts: [], selectedProduct: null, selectedInventories: [] });
      this.loadDetailItems(1);
      return;
    }
    if (!force && !canSearchKeyword(keyword)) {
      wx.showToast({ title: '请输入至少2个中文或4位数字', icon: 'none' });
      return;
    }
    const productId = preserveProduct
      ? (this.data.selectedProduct?.id || this.data.initialProductId)
      : null;
    const requestId = ++candidateRequestId;
    this.setData({ candidateLoading: true, candidateSearched: true, candidates: [], candidateProducts: [], selectedProduct: null, selectedInventories: [] });
    try {
      const mineParams = filter === 'mine' && this.data.isStoreStaff
        ? { myCounted: 1 }
        : {};
      const rawCandidates = await getGoodsCheckCandidates(this.data.selectedCheck.id, { keyword, ...mineParams });
      if (requestId !== candidateRequestId) return;
      const candidates = filterCandidateRows(rawCandidates || [], filter, this.data.isStoreStaff, this.data.userId);
      const products = candidateProducts(candidates || []);
      const exactMatches = products.filter((item) =>
        String(item.productCode || '').trim() === keyword || String(item.barcode || '').trim() === keyword
      );
      const selectedProduct = productId
        ? products.find((item) => Number(item.id) === Number(productId)) || null
        : (exactMatches.length === 1 ? exactMatches[0] : null);
      const shouldShowInventories = Boolean(selectedProduct);
      this.setData({
        candidates: candidates || [],
        candidateProducts: shouldShowInventories ? [] : products,
        candidateSearched: !shouldShowInventories,
        selectedProduct,
        selectedInventories: shouldShowInventories
          ? (candidates || [])
            .filter((item) => Number(item.productId) === Number(selectedProduct.id) && !item.manualBatch)
            .map((row) => decorateInventory(row, this.data.isStoreStaff))
          : []
      });
    } finally {
      if (requestId === candidateRequestId) this.setData({ candidateLoading: false });
    }
  },

  search() {
    this.searchCandidates();
  },

  scan() {
    safeScanCode({
      scanType: ['barCode', 'qrCode'],
      success: (res) => {
        this.setData({ keyword: String(res.result || '').trim() }, () => this.searchCandidates(false, true));
      }
    });
  },

  selectProduct(e) {
    const selectedProduct = this.data.candidateProducts[Number(e.currentTarget.dataset.index)];
    if (!selectedProduct) return;
    clearTimeout(candidateSearchTimer);
    candidateRequestId += 1;
    wx.navigateTo({
      url: `/pages/admin/yd-goods-checks/yd-goods-checks?checkId=${this.data.selectedCheck.id}` +
        `&productId=${selectedProduct.id}` +
        `&keyword=${encodeURIComponent(this.data.keyword || '')}` +
        `&candidateFilter=${encodeURIComponent(this.data.candidateFilter || '')}`
    });
  },

  openDetailCount(e) {
    if (Number(this.data.selectedCheck?.status) === 2) return wx.showToast({ title: '盘点单已完成', icon: 'none' });
    const row = this.data.detailItems[Number(e.currentTarget.dataset.index)];
    if (!row || !row.actionMode) return;
    this.openCountDialog(row, row.actionMode);
  },

  openCount(e) {
    if (Number(this.data.selectedCheck?.status) === 2) return wx.showToast({ title: '盘点单已完成', icon: 'none' });
    if (this.data.isStoreStaff && !this.data.selectedCheck) return;
    const row = this.data.selectedInventories[Number(e.currentTarget.dataset.index)];
    if (!row) return;
    const isEditingRecount = Boolean(row.canEditRecount);
    const isRecount = isEditingRecount || (row.needsRecount && row.checkItemId);
    const isEditingInitial = Boolean(row.canEditInitial) && !isEditingRecount;
    if (row.counted && !isRecount && !isEditingInitial) {
      if (row.checkItemId && Number(row.reviewStatus || 0) !== 1) {
        this.openCountDialog(row, 'location');
      }
      return;
    }
    this.openCountDialog(row, isRecount ? 'recount' : 'initial');
  },

  openCountDialog(row, mode) {
    const isEditingRecount = Boolean(row.canEditRecount);
    const isEditingInitial = Boolean(row.canEditInitial) && !isEditingRecount;
    const systemQty = mode === 'recount' && row.recountSystemQty !== null && row.recountSystemQty !== undefined
      ? row.recountSystemQty
      : (row.systemQty ?? row.quantity ?? 0);
    const defaultQty = this.data.isStoreStaff
      ? ''
      : numberText(mode === 'recount' && row.recountQty !== null && row.recountQty !== undefined ? row.recountQty : (mode === 'recount' ? row.firstCountQty : (row.systemQty ?? row.quantity ?? 0)));
    const countQty = (isEditingInitial || isEditingRecount)
      ? numberText(mode === 'recount' ? row.recountQty : row.firstCountQty)
      : defaultQty;
    const sysLocCode = row.systemLocationCode || row.locationCode || '';
    const sysLocName = row.systemLocationName || row.locationName || '';
    const locCode = row.countLocationCode || '';
    const locName = row.countLocationName || '';
    const matchedIdx = locCode
      ? this.data.locationOptions.findIndex((opt) => String(opt.code) === String(locCode))
      : 0;

    this.setData({
      countVisible: true,
      locationPickerIndex: matchedIdx >= 0 ? matchedIdx : 0,
      countForm: {
        mode,
        itemId: row.checkItemId || row.id || null,
        product: row.product,
        batchNo: row.batchNo || '',
        locationCode: locCode,
        locationName: locName,
        origLocationCode: locCode,
        origSystemLocationCode: sysLocCode,
        origSystemLocationName: sysLocName,
        systemQty: numberText(systemQty),
        countQty: countQty === '-' ? '' : countQty,
        editing: isEditingInitial || isEditingRecount,
        manualBatch: false
      }
    });
  },

  openManualCount() {
    if (Number(this.data.selectedCheck?.status) === 2) return wx.showToast({ title: '盘点单已完成', icon: 'none' });
    const product = this.data.selectedProduct;
    if (!product) return;
    this.setData({
      countVisible: true,
      locationPickerIndex: 0,
      countForm: {
        mode: 'initial',
        itemId: null,
        product,
        batchNo: '',
        locationCode: '',
        locationName: '',
        origLocationCode: '',
        origSystemLocationCode: '',
        origSystemLocationName: '',
        systemQty: '0',
        countQty: '',
        editing: false,
        manualBatch: true
      }
    });
  },

  closeCount() {
    this.setData({ countVisible: false });
  },

  noop() {},

  onLocationChange(e) {
    const idx = Number(e.detail.value);
    const loc = this.data.locationOptions[idx];
    if (loc) {
      this.setData({
        locationPickerIndex: idx,
        'countForm.locationCode': loc.code || '',
        'countForm.locationName': loc.name || ''
      });
    }
  },

  onCountFieldChange(e) {
    this.setData({ [`countForm.${e.currentTarget.dataset.field}`]: e.detail.value || '' });
  },

  async saveCount() {
    const form = this.data.countForm;
    if (form.mode === 'location') {
      if (!form.itemId) return;
      this.setData({ saving: true });
      try {
        await updateGoodsCheckLocation(form.itemId, {
          countLocationCode: form.locationCode || '',
          countLocationName: form.locationName || ''
        });
        this.closeCount();
        await this.refreshAfterCount();
        wx.showToast({ title: '货位已保存', icon: 'success' });
      } finally {
        this.setData({ saving: false });
      }
      return;
    }

    if (form.manualBatch && !form.batchNo.trim()) return wx.showToast({ title: '请输入批号', icon: 'none' });
    if (form.countQty === '' || Number(form.countQty) < 0 || !Number.isFinite(Number(form.countQty))) {
      return wx.showToast({ title: '请输入有效盘点数量', icon: 'none' });
    }
    this.setData({ saving: true });
    try {
      if (form.mode === 'recount') {
        await recountGoodsCheckItem(form.itemId, {
          recountQty: Number(form.countQty),
          countLocationCode: form.locationCode || '',
          countLocationName: form.locationName || ''
        });
      } else {
        await addInitialGoodsCheckCount(this.data.selectedCheck.id, {
          ...(form.editing ? { itemId: form.itemId } : {}),
          productId: form.product.id,
          batchNo: form.batchNo.trim(),
          ...(!form.editing && !form.manualBatch ? {
            locationCode: form.origSystemLocationCode || '',
            locationName: form.origSystemLocationName || ''
          } : {}),
          countLocationCode: form.locationCode || '',
          countLocationName: form.locationName || '',
          firstCountQty: Number(form.countQty)
        });
      }
      this.closeCount();
      await this.refreshAfterCount();
      wx.showToast({
        title: form.editing ? '盘点记录已修改' : (form.mode === 'recount' ? '复盘已保存' : '盘点已保存'),
        icon: 'success'
      });
    } finally {
      this.setData({ saving: false });
    }
  },

  async refreshAfterCount() {
    clearResponseCache();
    await this.loadChecks();
    if (this.data.keyword.trim() || this.data.selectedProduct) {
      await this.searchCandidates(true, true);
    } else {
      await this.loadDetailItems(this.data.detailPage);
    }
  }
});
