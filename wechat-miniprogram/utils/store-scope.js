const KEY_SELECTED_STORE_ID = 'globalSelectedStoreId';

export function getGlobalStoreId() {
  try {
    const val = wx.getStorageSync(KEY_SELECTED_STORE_ID);
    return val === undefined || val === null ? '' : String(val);
  } catch (e) {
    return '';
  }
}

export function setGlobalStoreId(storeId) {
  try {
    const val = storeId === undefined || storeId === null ? '' : String(storeId);
    if (val) {
      wx.setStorageSync(KEY_SELECTED_STORE_ID, val);
    } else {
      wx.removeStorageSync(KEY_SELECTED_STORE_ID);
    }
  } catch (e) {
    // ignore storage errors
  }
}

export function clearGlobalStoreId() {
  try {
    wx.removeStorageSync(KEY_SELECTED_STORE_ID);
  } catch (e) {
    // ignore storage errors
  }
}

export function resolveStoreSelection(rawStores = [], { includeAll = true, explicitStoreId = '' } = {}) {
  const list = Array.isArray(rawStores) ? rawStores : [];
  if (explicitStoreId) {
    return String(explicitStoreId);
  }
  const saved = getGlobalStoreId();
  if (saved && list.some((s) => String(s.id) === saved)) {
    return saved;
  }
  if (list.length === 1 && list[0]?.id !== undefined) {
    const onlyId = String(list[0].id);
    setGlobalStoreId(onlyId);
    return onlyId;
  }
  if (!includeAll && list.length > 0 && list[0]?.id !== undefined) {
    return String(list[0].id);
  }
  return '';
}
