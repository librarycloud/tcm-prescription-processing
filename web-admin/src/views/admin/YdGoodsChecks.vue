<template>
  <div class="page yd-check-page">
    <div class="page-header">
      <div><h1 class="page-title">药店商品盘点</h1><p class="page-subtitle">按门店记录初盘、复盘和库存调整依据</p></div>
      <div class="header-actions"><el-button v-if="canManageChecks" type="primary" :icon="Plus" @click="openCreate">新建盘点</el-button></div>
    </div>

    <el-card shadow="never">
      <el-form class="filters check-filters" inline @submit.prevent="searchChecks">
        <el-select v-if="userStore.isSuperAdmin" v-model="checkQuery.storeId" clearable placeholder="全部门店" @change="searchChecks">
          <el-option v-for="store in stores" :key="store.id" :label="store.name" :value="store.id" />
        </el-select>
        <el-select v-model="checkQuery.status" clearable placeholder="全部状态" @change="searchChecks">
          <el-option label="待盘点" :value="0" /><el-option label="进行中" :value="1" /><el-option label="已完成" :value="2" />
        </el-select>
        <el-button :icon="Refresh" @click="resetChecks">重置</el-button>
      </el-form>
      <el-table v-loading="checksLoading" :data="checks" row-key="id" border table-layout="auto" highlight-current-row @row-click="selectCheck">
        <template #empty><EmptyView description="暂无盘点单" /></template>
        <el-table-column v-if="userStore.isSuperAdmin" label="门店"><template #default="{ row }">{{ row.store?.name || '-' }}</template></el-table-column>
        <el-table-column prop="checkName" label="盘点名称" min-width="180" />
        <el-table-column label="类型"><template #default="{ row }">{{ typeText(row.checkType) }}</template></el-table-column>
        <el-table-column label="盘点范围" min-width="150"><template #default="{ row }">{{ checkScopeText(row) }}</template></el-table-column>
        <el-table-column label="状态"><template #default="{ row }"><el-tag :type="row.status === 2 ? 'success' : row.status === 1 ? 'warning' : 'info'">{{ row.status === 2 ? '已完成' : row.status === 1 ? '进行中' : '待盘点' }}</el-tag></template></el-table-column>
        <el-table-column label="记录数"><template #default="{ row }">{{ row.summary?.counted || 0 }} / {{ row.summary?.total || 0 }}</template></el-table-column>
        <el-table-column label="需调整"><template #default="{ row }">{{ row.summary?.adjustment || 0 }}</template></el-table-column>
        <el-table-column label="创建时间" min-width="160"><template #default="{ row }">{{ dateTime(row.createdAt) }}</template></el-table-column>
        <el-table-column v-if="canManageChecks" label="操作" width="150" fixed="right"><template #default="{ row }"><el-button link type="primary" :icon="Edit" @click.stop="openEdit(row)">编辑</el-button><el-button link type="danger" @click.stop="removeCheck(row)">删除</el-button></template></el-table-column>
      </el-table>
      <Pagination v-model:page="checkPagination.page" v-model:page-size="checkPagination.pageSize" :total="checkPagination.total" />
    </el-card>

    <el-card v-if="selectedCheck" class="detail-card" shadow="never">
      <div class="detail-header">
        <div><strong>{{ selectedCheck.checkName }}</strong><span class="muted">{{ selectedCheck.store?.name || '' }}</span></div>
        <div class="header-actions">
          <el-button v-if="selectedCheck.status !== 2" size="small" type="primary" :icon="Plus" @click="openCandidateDialog">新增盘点记录</el-button>
          <template v-if="canManageChecks">
            <el-button size="small" :icon="Download" @click="download('all')">导出全部</el-button>
            <el-button size="small" @click="download('recount')">导出待复盘</el-button>
            <el-button size="small" type="warning" @click="download('adjustment')">导出需调整库存</el-button>
            <el-button v-if="selectedCheck.status !== 2" size="small" type="success" @click="finish">结束盘点</el-button>
          </template>
        </div>
      </div>
      <el-form class="filters detail-filters" inline @submit.prevent="searchItems">
        <div v-if="canManageChecks && selectedCheck.status !== 2" class="batch-review-actions"><span>已选 {{ selectedReviewRows.length }} 条</span><el-button type="success" :disabled="!selectedReviewRows.length" @click="batchReview">批量复核确认</el-button></div>
        <el-input v-model.trim="itemQuery.keyword" clearable placeholder="商品编号、名称、条码" @keyup.enter="searchItems" />
        <el-input v-model.trim="itemQuery.locationName" clearable placeholder="系统货位或盘点货位" @keyup.enter="searchItems" />
        <el-select v-model="itemQuery.checkStatus" clearable placeholder="全部盘点状态" @change="searchItems">
          <el-option label="漏盘" value="missing" /><el-option label="全部待复核" value="unreviewed" /><el-option label="初盘一致待复核" :value="1" /><el-option label="待复盘" value="recount" /><el-option label="复盘待复核" :value="3" /><el-option label="需调整库存" value="adjustment" /><el-option label="新增批号" :value="5" /><el-option label="已确认" :value="6" />
        </el-select>
        <el-select v-model="itemQuery.locationStatus" clearable placeholder="全部货位状态" @change="searchItems">
          <el-option label="货位未变化" :value="0" /><el-option label="货位有变化" :value="1" />
        </el-select>
        <el-button type="primary" :icon="Search" @click="searchItems">查询</el-button>
      </el-form>
      <el-table v-loading="itemsLoading" :data="items" border table-layout="auto" @selection-change="handleReviewSelectionChange">
        <template #empty><EmptyView description="暂无盘点明细" /></template>
        <el-table-column v-if="canManageChecks && selectedCheck.status !== 2" type="selection" width="48" align="center" :selectable="canSelectReview" />
        <el-table-column v-if="userStore.isSuperAdmin" label="门店"><template #default="{ row }">{{ row.store?.name || selectedCheck.store?.name || '-' }}</template></el-table-column>
        <el-table-column label="商品编号"><template #default="{ row }">{{ row.product?.productCode || '-' }}</template></el-table-column>
        <el-table-column label="商品名称" min-width="140"><template #default="{ row }"><el-tooltip v-if="isLongText(row.product?.name)" :content="row.product.name" placement="top"><span class="ellipsis-text">{{ shortText(row.product.name) }}</span></el-tooltip><span v-else>{{ row.product?.name || '-' }}</span></template></el-table-column>
        <el-table-column label="规格"><template #default="{ row }"><el-tooltip v-if="isLongText(row.product?.specification)" :content="row.product.specification" placement="top"><span class="ellipsis-text">{{ shortText(row.product.specification) }}</span></el-tooltip><span v-else>{{ row.product?.specification || '-' }}</span></template></el-table-column>
        <el-table-column label="单位" width="65"><template #default="{ row }">{{ row.product?.unit || '-' }}</template></el-table-column>
        <el-table-column label="价格" align="right"><template #default="{ row }">{{ price(row.price) }}</template></el-table-column>
        <el-table-column prop="batchNo" label="批号" min-width="110" />
        <el-table-column label="系统货位"><template #default="{ row }">{{ formatLocationText(row.systemLocationCode, row.systemLocationName) }}</template></el-table-column>
        <el-table-column label="盘点货位"><template #default="{ row }">{{ formatLocationText(row.countLocationCode, row.countLocationName) }}</template></el-table-column>
        <el-table-column v-if="canManageChecks" label="系统数量" align="right"><template #default="{ row }">{{ row.systemQty === null || row.systemQty === undefined ? '-' : qty(row.systemQty) }}</template></el-table-column>
        <el-table-column label="初盘" align="right"><template #default="{ row }">{{ row.firstCountQty === null || row.firstCountQty === undefined ? '-' : qty(row.firstCountQty) }}</template></el-table-column>
        <el-table-column label="复盘" align="right"><template #default="{ row }">{{ row.recountQty === null || row.recountQty === undefined ? '-' : qty(row.recountQty) }}</template></el-table-column>
        <el-table-column v-if="canManageChecks" label="差异" align="right"><template #default="{ row }"><strong :class="{ danger: row.difference }">{{ row.difference === null || row.difference === undefined ? '-' : qty(row.difference) }}</strong></template></el-table-column>
        <el-table-column label="状态"><template #default="{ row }">{{ statusText(row.checkStatus, row.needsAdjustment, row.reviewStatus) }}</template></el-table-column>
        <el-table-column label="操作" min-width="270" fixed="right"><template #default="{ row }"><el-button v-if="selectedCheck.status !== 2 && countActionText(row)" link type="primary" :icon="Edit" @click="openCount(row)">{{ countActionText(row) }}</el-button><span v-else class="muted-action">{{ selectedCheck.status === 2 ? '盘点已结束' : row.reviewStatus === 1 && row.checkStatus === 2 ? '初盘已复核' : row.reviewStatus === 1 ? '已复核' : row.reviewStatus === 2 ? '已拒绝' : '待复核' }}</span><el-button v-if="canManageChecks && selectedCheck.status !== 2 && row.id" link type="primary" :disabled="row.reviewStatus === 1 || row.firstCountQty === null" @click="openLocation(row)">货位</el-button><el-button v-if="canManageChecks && selectedCheck.status !== 2 && row.id" link type="success" :disabled="!canReviewRow(row)" @click="review(row)">{{ row.recountQty === null && row.checkStatus === 2 ? '初盘复核' : '最终复核' }}</el-button></template></el-table-column>
      </el-table>
      <Pagination v-model:page="itemPagination.page" v-model:page-size="itemPagination.pageSize" :total="itemPagination.total" />
    </el-card>

    <el-dialog v-model="planDialog" :title="editingCheck ? '编辑药店盘点' : '新建药店盘点'" width="460px">
      <el-form label-width="90px"><el-form-item label="门店" required><el-select v-model="createForm.storeId" :disabled="!userStore.isSuperAdmin" placeholder="选择门店"><el-option v-for="store in stores" :key="store.id" :label="store.name" :value="store.id" /></el-select></el-form-item><el-form-item label="盘点名称" required><el-input v-model="createForm.checkName" placeholder="如：2026年7月临时盘点" /></el-form-item><el-form-item label="盘点类型"><el-select v-model="createForm.checkType"><el-option label="临时盘点" :value="1" /><el-option label="季度盘点" :value="2" /><el-option label="年度盘点" :value="3" /></el-select></el-form-item><el-form-item label="商品分类"><el-select v-model="createForm.categoryCodes" multiple filterable collapse-tags collapse-tags-tooltip clearable placeholder="不选择表示全部分类"><el-option v-for="item in categoryMappings" :key="item.categoryCode" :label="`${item.categoryCode} / ${item.categoryName}`" :value="item.categoryCode" /></el-select></el-form-item></el-form>
      <template #footer><el-button @click="planDialog = false">取消</el-button><el-button type="primary" @click="savePlan">{{ editingCheck ? '保存' : '创建' }}</el-button></template>
    </el-dialog>
    <el-dialog v-model="countDialog" :title="countDialogTitle" width="420px"><el-form label-width="90px"><el-form-item label="商品">{{ countForm.product?.productCode }} {{ countForm.product?.name }}</el-form-item><el-form-item label="批号"><el-input v-if="countForm.manualBatch" v-model="countForm.batchNo" placeholder="输入新增批号" /><span v-else>{{ countForm.batchNo || '-' }}</span></el-form-item><el-form-item v-if="canManageChecks" label="系统数量">{{ qty(countForm.systemQty) }}</el-form-item><el-form-item v-if="countForm.mode === 'initial'" label="盘点货位"><el-select v-model="countForm.locationCode" filterable clearable placeholder="没有变化可留空" style="width: 100%"><el-option v-for="loc in locations" :key="loc.code" :label="`${loc.code}-${loc.name}`" :value="loc.code" /></el-select></el-form-item><el-form-item :label="countForm.mode === 'recount' ? '复盘数量' : '初盘数量'"><el-input-number v-model="countForm.qty" :min="0" :precision="3" controls-position="right" /></el-form-item></el-form><template #footer><el-button @click="countDialog = false">取消</el-button><el-button type="primary" @click="saveCount">保存</el-button></template></el-dialog>
    <el-drawer v-model="candidateDialog" class="candidate-drawer" title="新增盘点记录" direction="rtl" size="min(1240px, 92vw)">
      <el-form class="filters candidate-filters" inline @submit.prevent="loadCandidates(false)">
        <el-input v-model.trim="candidateKeyword" clearable placeholder="商品编号、名称、条码" @keyup.enter="loadCandidates(false)" />
        <el-button type="primary" :icon="Search" @click="loadCandidates(false)">查询商品</el-button>
      </el-form>
      <div class="drawer-section-title">商品</div>
      <el-table ref="candidateProductTableRef" v-loading="candidateLoading" class="candidate-table" :data="candidateProducts" border max-height="230" scrollbar-always-on table-layout="fixed" style="width: 100%" highlight-current-row @row-click="selectCandidateProduct">
        <template #empty>{{ candidateSearched ? '暂无匹配商品' : '请输入搜索内容后查询' }}</template>
        <el-table-column label="商品编号" width="120"><template #default="{ row }">{{ row.productCode || '-' }}</template></el-table-column>
        <el-table-column label="商品名称" width="180"><template #default="{ row }"><el-tooltip v-if="isLongText(row.name)" :content="row.name" placement="top"><span class="ellipsis-text">{{ shortText(row.name) }}</span></el-tooltip><span v-else>{{ row.name || '-' }}</span></template></el-table-column>
        <el-table-column label="规格" width="150"><template #default="{ row }">{{ row.specification || '-' }}</template></el-table-column>
        <el-table-column label="条形码" width="140"><template #default="{ row }">{{ row.barcode || '-' }}</template></el-table-column>
        <el-table-column label="生产厂商" width="180"><template #default="{ row }"><el-tooltip v-if="isLongText(row.manufacturer)" :content="row.manufacturer" placement="top"><span class="ellipsis-text">{{ shortText(row.manufacturer) }}</span></el-tooltip><span v-else>{{ row.manufacturer || '-' }}</span></template></el-table-column>
        <el-table-column label="单位" width="70"><template #default="{ row }">{{ row.unit || '-' }}</template></el-table-column>
        <el-table-column v-if="canManageChecks" label="总库存" width="100" align="right"><template #default="{ row }">{{ qty(row.totalQuantity) }} {{ row.unit || '' }}</template></el-table-column>
        <el-table-column label="库存批次" width="90" align="right"><template #default="{ row }">{{ row.inventoryCount }}</template></el-table-column>
      </el-table>
      <template v-if="selectedCandidateProduct">
        <div class="drawer-section-heading">
          <div><strong>{{ selectedCandidateProduct.name }}</strong><span class="muted">{{ selectedCandidateProduct.productCode }}</span></div>
          <el-button v-if="selectedCheck?.status !== 2" link type="primary" @click="openManualBatch">新增批号</el-button>
        </div>
        <el-table ref="candidateInventoryTableRef" class="candidate-table" :data="selectedCandidateInventories" border max-height="360" scrollbar-always-on table-layout="auto" style="width: 100%">
          <template #empty>该商品暂无库存批次，可新增批号后盘点</template>
          <el-table-column label="批号" min-width="120"><template #default="{ row }">{{ row.batchNo || '-' }}</template></el-table-column>
          <el-table-column label="系统货位" min-width="120"><template #default="{ row }">{{ formatLocationText(row.systemLocationCode, row.systemLocationName) }}</template></el-table-column>
          <el-table-column label="盘点货位" min-width="120"><template #default="{ row }">{{ formatLocationText(row.countLocationCode, row.countLocationName) }}</template></el-table-column>
          <el-table-column v-if="canManageChecks" label="系统数量" min-width="90" align="right"><template #default="{ row }">{{ row.systemQty === null || row.systemQty === undefined ? '-' : qty(row.systemQty) }}</template></el-table-column>
          <el-table-column label="初盘" min-width="80" align="right"><template #default="{ row }">{{ row.firstCountQty === null ? '-' : qty(row.firstCountQty) }}</template></el-table-column>
          <el-table-column label="复盘" min-width="80" align="right"><template #default="{ row }">{{ row.recountQty === null ? '-' : qty(row.recountQty) }}</template></el-table-column>
          <el-table-column v-if="canManageChecks" label="差异" min-width="80" align="right"><template #default="{ row }"><strong :class="{ danger: row.difference }">{{ row.difference === null || row.difference === undefined ? '-' : qty(row.difference) }}</strong></template></el-table-column>
          <el-table-column label="生产日期" min-width="105"><template #default="{ row }">{{ dateOnly(row.productionDate) }}</template></el-table-column>
          <el-table-column label="有效期" min-width="105"><template #default="{ row }">{{ dateOnly(row.expiryDate) }}</template></el-table-column>
          <el-table-column label="零售价" min-width="90" align="right"><template #default="{ row }">{{ price(row.price) }}</template></el-table-column>
          <el-table-column label="状态" min-width="90"><template #default="{ row }">{{ statusText(row.checkStatus, row.needsAdjustment, row.reviewStatus) }}</template></el-table-column>
          <el-table-column label="操作" min-width="250" fixed="right"><template #default="{ row }"><el-button v-if="selectedCheck?.status !== 2 && countActionText(row)" link type="primary" :icon="Edit" @click="openCount(row)">{{ countActionText(row) }}</el-button><span v-else class="muted-action">{{ selectedCheck?.status === 2 ? '盘点已结束' : row.reviewStatus === 1 && row.checkStatus === 2 ? '初盘已复核' : row.reviewStatus === 1 ? '已复核' : row.reviewStatus === 2 ? '已拒绝' : '待复核' }}</span><el-button v-if="canManageChecks && selectedCheck?.status !== 2 && row.id" link type="primary" :disabled="row.reviewStatus === 1 || row.firstCountQty === null" @click="openLocation(row)">货位</el-button><el-button v-if="canManageChecks && selectedCheck?.status !== 2 && row.id" link type="success" :disabled="!canReviewRow(row)" @click="review(row)">{{ row.recountQty === null && row.checkStatus === 2 ? '初盘复核' : '最终复核' }}</el-button></template></el-table-column>
        </el-table>
      </template>
    </el-drawer>
    <el-dialog v-model="locationDialog" title="修改盘点货位" width="400px"><el-form label-width="90px"><el-form-item label="原货位">{{ locationForm.systemLocationName || '-' }}</el-form-item><el-form-item label="盘点货位"><el-select v-model="locationForm.locationCode" filterable clearable placeholder="留空表示未变化" style="width: 100%"><el-option v-for="loc in locations" :key="loc.code" :label="`${loc.code}-${loc.name}`" :value="loc.code" /></el-select></el-form-item></el-form><template #footer><el-button @click="locationDialog = false">取消</el-button><el-button type="primary" @click="saveLocation">保存</el-button></template></el-dialog>
  </div>
</template>

<script setup>
import { computed, nextTick, onMounted, reactive, ref, watch } from 'vue';
import { Download, Edit, Plus, Refresh, Search } from '@element-plus/icons-vue';
import { useUserStore } from '@/stores/user';
import { getProductStores } from '@/api/productDifference';
import { getE6PharmacyCategoryMappings, getE6PharmacyLocations } from '@/api/e6Pharmacy';
import { addInitialCount, createGoodsCheck, deleteGoodsCheck, exportGoodsCheck, finishGoodsCheck, getGoodsCheckCandidates, getGoodsCheckItems, getGoodsChecks, recountGoodsCheckItem, reviewGoodsCheckItem, reviewGoodsCheckItems, updateGoodsCheck, updateGoodsCheckLocation } from '@/api/ydGoodsCheck';
import EmptyView from '@/components/EmptyView.vue';
import Pagination from '@/components/Pagination.vue';
import { formatDateSeconds } from '@/utils/date';
import { useTable } from '@/utils/useTable';

const userStore = useUserStore(); const canManageChecks = computed(() => userStore.isSuperAdmin || userStore.isStoreAdmin); const stores = ref([]); const categoryMappings = ref([]); const items = ref([]); const selectedCheck = ref(null); const selectedReviewRows = ref([]); const itemsLoading = ref(false);
const itemQuery = reactive({ keyword: '', locationName: '', checkStatus: undefined, locationStatus: undefined }); const itemPagination = reactive({ page: 1, pageSize: 50, total: 0 });
let skipNextItemWatch = false;

const {
  list: checks,
  loading: checksLoading,
  query: checkQuery,
  pagination: checkPagination,
  getList: loadChecks,
  search: searchChecks,
  reset: resetChecks
} = useTable(
  async (params) => {
    const data = await getGoodsChecks(params);
    if (selectedCheck.value) {
      const fresh = (data.list || []).find((x) => x.id === selectedCheck.value.id);
      if (fresh) selectedCheck.value = fresh;
    }
    return data;
  },
  { storeId: undefined, status: undefined },
  { pageSize: 20 }
);

const planDialog = ref(false); const editingCheck = ref(null); const createForm = reactive({ storeId: undefined, checkName: '', checkType: 1, categoryCodes: [] }); const countDialog = ref(false); const countForm = reactive({ mode: 'initial', id: null, product: null, batchNo: '', origSystemLocationCode: '', origSystemLocationName: '', locationCode: '', manualBatch: false, editing: false, systemQty: 0, qty: 0 }); const locationDialog = ref(false); const locationForm = reactive({ id: null, systemLocationName: '', locationCode: '' }); const candidateDialog = ref(false); const candidateProductTableRef = ref(); const candidateInventoryTableRef = ref(); const candidates = ref([]); const selectedCandidateProduct = ref(null); const candidateKeyword = ref(''); const candidateSearched = ref(false); const candidateLoading = ref(false);
const candidateProducts = computed(() => {
  const products = new Map();
  candidates.value.forEach((row) => {
    const product = row.product;
    if (!product || products.has(product.id)) return;
    const inventories = candidates.value.filter((item) => item.productId === product.id && !item.manualBatch);
    products.set(product.id, { ...product, inventoryCount: inventories.length, totalQuantity: inventories.reduce((sum, item) => sum + Number(item.quantity || 0), 0) });
  });
  return [...products.values()];
});
const selectedCandidateInventories = computed(() => candidates.value
  .filter((row) => row.productId === selectedCandidateProduct.value?.id && !row.manualBatch)
  .map((row) => {
    const firstCountQty = row.firstCountQty === null || row.firstCountQty === undefined ? null : Number(row.firstCountQty);
    const recountQty = row.recountQty === null || row.recountQty === undefined ? null : Number(row.recountQty);
    const systemQty = !canManageChecks.value ? null : Number(row.systemQty ?? row.quantity ?? 0);
    const currentSystemQty = !canManageChecks.value
      ? null
      : (recountQty === null ? Number(row.systemQty ?? row.quantity ?? 0) : Number(row.recountSystemQty ?? row.quantity ?? 0));
    const effectiveCount = recountQty === null ? firstCountQty : recountQty;
    const difference = !canManageChecks.value || effectiveCount === null
      ? null
      : row.difference !== undefined && row.difference !== null
        ? Number(row.difference)
        : Math.round((effectiveCount - currentSystemQty) * 1000) / 1000;
    const countLocationName = row.countLocationName || null;
    const countLocationCode = row.countLocationCode || null;
    const systemLocationName = row.systemLocationName || row.locationName || '';
    const systemLocationCode = row.systemLocationCode || row.locationCode || '';
    const locationChanged = Number(row.locationStatus || 0) === 1 || Boolean(countLocationName && countLocationName !== systemLocationName);
    const needsAdjustment = !canManageChecks.value
      ? false
      : row.needsAdjustment !== undefined
        ? Boolean(row.needsAdjustment)
        : (difference !== null && (difference !== 0 || locationChanged || (Number(systemQty || 0) === 0 && effectiveCount > 0)));
    return {
      ...row,
      id: row.checkItemId || null,
      systemLocationCode,
      systemLocationName,
      countLocationCode,
      countLocationName,
      systemQty,
      firstCountQty,
      recountQty,
      recountSystemQty: !canManageChecks.value || row.recountSystemQty === null || row.recountSystemQty === undefined ? null : Number(row.recountSystemQty),
      difference,
      needsAdjustment,
      checkStatus: Number(row.checkStatus || 0),
      reviewStatus: Number(row.reviewStatus || 0),
    };
  }));
const typeText = (value) => ({ 1: '临时', 2: '季度', 3: '年度' }[Number(value)] || '-'); const dateTime = (value) => formatDateSeconds(value); const qty = (value) => { const n = Number(value || 0); return Number.isInteger(n) ? String(n) : n.toFixed(3).replace(/0+$/, '').replace(/\.$/, ''); };
const formatLocationText = (code, name) => {
  const c = String(code || '').trim();
  const n = String(name || '').trim();
  if (c && n) return `${c}-${n}`;
  return c || n || '-';
};
const categoryName = (code) => categoryMappings.value.find((item) => item.categoryCode === code)?.categoryName || code;
const checkScopeText = (row) => { const codes = Array.isArray(row.categoryCodes) ? row.categoryCodes : []; return codes.length ? codes.map(categoryName).join('、') : '全部分类'; };
const dateOnly = (value) => value ? String(value).slice(0, 10) : '-';
const statusText = (value, adjustment, reviewStatus) => {
  if (Number(reviewStatus) === 2) return '已拒绝待重盘';
  if (adjustment) return '需调整库存';
  return ({ 0: '未盘', 1: '待复核', 2: Number(reviewStatus) === 1 ? '待复盘' : '待复核', 3: '复盘待复核', 4: '需调整库存', 5: '新增批号', 6: '已确认' }[Number(value)] || '-');
};
const price = (value) => value === null || value === undefined ? '-' : `¥ ${Number(value).toFixed(2)}`;
const countActionText = (row) => {
  if (row.canEditRecount) return '修改复盘';
  if (row.firstCountQty === null) return '盘点';
  if (row.needsRecount) return '复盘';
  if (row.canEditInitial) return '修改初盘';
  return '';
};
const countDialogTitle = computed(() => `${countForm.editing ? '修改' : ''}${countForm.mode === 'recount' ? '复盘' : '初盘'}`);
const isLongText = (value) => Array.from(String(value || '')).length > 12;
const shortText = (value) => `${Array.from(String(value || '')).slice(0, 12).join('')}…`;
async function loadStores() { if (userStore.isSuperAdmin) stores.value = await getProductStores(); else createForm.storeId = userStore.user?.storeId; }
async function loadCategoryMappings() { categoryMappings.value = await getE6PharmacyCategoryMappings(); }
const locations = ref([]);
async function loadLocations(storeId) { locations.value = await getE6PharmacyLocations({ storeId }); }

async function selectCheck(row) {
  selectedCheck.value = row;
  selectedReviewRows.value = [];
  if (itemPagination.page !== 1) {
    skipNextItemWatch = true;
    itemPagination.page = 1;
  }
  await loadLocations(row.storeId);
  await loadItems();
}
async function loadItems() {
  if (!selectedCheck.value) return;
  itemsLoading.value = true;
  selectedReviewRows.value = [];
  try {
    const filterVal = itemQuery.checkStatus;
    const isStatusParam = ['recount', 'adjustment', 'unreviewed'].includes(filterVal);
    const data = await getGoodsCheckItems(selectedCheck.value.id, {
      keyword: itemQuery.keyword,
      locationName: itemQuery.locationName,
      locationStatus: itemQuery.locationStatus,
      ...(isStatusParam ? { status: filterVal } : { checkStatus: filterVal }),
      page: itemPagination.page,
      pageSize: itemPagination.pageSize,
    });
    items.value = data.list || [];
    Object.assign(itemPagination, data.pagination || {});
  } finally {
    itemsLoading.value = false;
  }
}
function searchItems() {
  if (itemPagination.page !== 1) {
    skipNextItemWatch = true;
    itemPagination.page = 1;
  }
  return loadItems();
}
function openCreate() { editingCheck.value = null; Object.assign(createForm, { storeId: userStore.isSuperAdmin ? undefined : userStore.user?.storeId, checkName: '', checkType: 1, categoryCodes: [] }); planDialog.value = true; }
function openEdit(row) { editingCheck.value = row; Object.assign(createForm, { storeId: row.storeId, checkName: row.checkName, checkType: Number(row.checkType || 1), categoryCodes: Array.isArray(row.categoryCodes) ? [...row.categoryCodes] : [] }); planDialog.value = true; }
async function savePlan() {
  if (!createForm.checkName.trim() || !createForm.storeId) return ElMessage.warning('请填写盘点名称并选择门店');
  if (editingCheck.value) {
    const result = await updateGoodsCheck(editingCheck.value.id, createForm);
    planDialog.value = false;
    if (selectedCheck.value?.id === result.id) selectedCheck.value = { ...selectedCheck.value, ...result };
    await loadChecks();
    ElMessage.success('盘点单已更新');
    return;
  }
  const result = await createGoodsCheck(createForm);
  planDialog.value = false;
  await loadChecks();
  await selectCheck(result);
  ElMessage.success('盘点单已创建');
}
async function removeCheck(row) { await ElMessageBox.confirm(`删除盘点计划“${row.checkName}”后，该计划包含的盘点记录也会一并删除，是否继续？`, '删除盘点计划', { type: 'warning', confirmButtonText: '删除', cancelButtonText: '取消' }); await deleteGoodsCheck(row.id); if (selectedCheck.value?.id === row.id) selectedCheck.value = null; await loadChecks(); ElMessage.success('盘点计划及记录已删除'); }
function openCount(row) {
  const mode = row.canEditRecount || row.needsRecount ? 'recount' : 'initial';
  Object.assign(countForm, {
    mode,
    id: row.id || row.checkItemId || null,
    product: row.product,
    batchNo: row.batchNo,
    origSystemLocationCode: row.systemLocationCode || row.locationCode || '',
    origSystemLocationName: row.systemLocationName || row.locationName || '',
    locationCode: row.countLocationCode || row.systemLocationCode || row.locationCode || '',
    manualBatch: false,
    editing: mode === 'recount' ? Boolean(row.canEditRecount) : Boolean(row.canEditInitial),
    systemQty: mode === 'recount' ? (row.recountSystemQty ?? row.systemQty) : row.systemQty,
    qty: mode === 'recount' ? row.recountQty ?? row.firstCountQty ?? 0 : row.firstCountQty ?? 0,
  });
  countDialog.value = true;
}
async function saveCount() {
  if (countForm.qty === null || countForm.qty === undefined || !Number.isFinite(Number(countForm.qty)) || Number(countForm.qty) < 0) {
    return ElMessage.warning('请输入大于等于0的盘点数量');
  }
  if (countForm.mode === 'recount') {
    await recountGoodsCheckItem(countForm.id, { recountQty: Number(countForm.qty) });
  } else {
    if (countForm.manualBatch && !countForm.batchNo.trim()) return ElMessage.warning('请输入新增批号');
    await addInitialCount(selectedCheck.value.id, {
      ...(countForm.editing ? { itemId: countForm.id } : {}),
      productId: countForm.product.id,
      batchNo: countForm.batchNo.trim(),
      ...(!countForm.editing && !countForm.manualBatch ? {
        locationCode: countForm.origSystemLocationCode,
        locationName: countForm.origSystemLocationName,
      } : {}),
      countLocationCode: countForm.locationCode || '',
      firstCountQty: Number(countForm.qty),
    });
  }
  countDialog.value = false;
  await loadItems();
  await loadChecks();
  if (candidateDialog.value) await loadCandidates(true);
  ElMessage.success(countForm.editing ? '盘点记录已修改' : '盘点数量已保存');
}
function openCandidateDialog() { candidateKeyword.value = ''; candidateSearched.value = false; candidates.value = []; selectedCandidateProduct.value = null; candidateDialog.value = true; }
async function loadCandidates(preserveProduct = false) { const keyword = candidateKeyword.value.trim(); if (!selectedCheck.value || !keyword) { candidates.value = []; selectedCandidateProduct.value = null; candidateSearched.value = false; return; } const productId = preserveProduct ? selectedCandidateProduct.value?.id : null; candidateSearched.value = true; candidateLoading.value = true; try { candidates.value = await getGoodsCheckCandidates(selectedCheck.value.id, { keyword }); const products = candidateProducts.value; const exactMatches = products.filter((item) => String(item.productCode || '').trim() === keyword || String(item.barcode || '').trim() === keyword); selectedCandidateProduct.value = productId ? products.find((item) => item.id === productId) || null : exactMatches.length === 1 ? exactMatches[0] : null; await nextTick(); candidateProductTableRef.value?.doLayout(); candidateInventoryTableRef.value?.doLayout(); } finally { candidateLoading.value = false; } }
async function selectCandidateProduct(product) { selectedCandidateProduct.value = product; await nextTick(); candidateInventoryTableRef.value?.doLayout(); }
function openManualBatch() {
  if (!selectedCandidateProduct.value) return;
  Object.assign(countForm, {
    mode: 'initial',
    id: null,
    product: selectedCandidateProduct.value,
    batchNo: '',
    origSystemLocationCode: '',
    origSystemLocationName: '',
    locationCode: '',
    manualBatch: true,
    editing: false,
    systemQty: 0,
    qty: 0,
  });
  countDialog.value = true;
}
function openLocation(row) { Object.assign(locationForm, { id: row.id, systemLocationName: row.systemLocationCode ? `${row.systemLocationCode}-${row.systemLocationName}` : row.systemLocationName, locationCode: row.countLocationCode || row.systemLocationCode || '' }); locationDialog.value = true; }
async function saveLocation() { await updateGoodsCheckLocation(locationForm.id, { countLocationCode: locationForm.locationCode || '' }); locationDialog.value = false; await loadItems(); if (candidateDialog.value) await loadCandidates(true); ElMessage.success('货位已保存'); }
function isSelfCountedRow(row) {
  const actorId = Number(userStore.user?.id);
  if (!actorId) return false;
  return (row.firstCountedBy && Number(row.firstCountedBy) === actorId)
    || (row.recountedBy && Number(row.recountedBy) === actorId);
}
function canReviewRow(row) {
  return Boolean(
    canManageChecks.value
    && selectedCheck.value?.status !== 2
    && row.id
    && row.firstCountQty !== null
    && row.firstCountQty !== undefined
    && Number(row.reviewStatus) !== 1
    && !isSelfCountedRow(row)
  );
}
async function review(row) { await ElMessageBox.confirm('确认由当前账号完成第二人复核？', '二次确认', { type: 'warning' }); await reviewGoodsCheckItem(row.id, { approved: true }); await loadItems(); await loadChecks(); if (candidateDialog.value) await loadCandidates(true); ElMessage.success('已确认'); }
function canSelectReview(row) { return canReviewRow(row); }
function handleReviewSelectionChange(rows) { selectedReviewRows.value = rows; }
async function batchReview() {
  const rows = selectedReviewRows.value.filter(canSelectReview);
  if (!rows.length) return ElMessage.warning('请选择可复核的盘点记录');
  await ElMessageBox.confirm(`确认批量复核 ${rows.length} 条盘点记录？`, '批量复核确认', { type: 'warning' });
  await reviewGoodsCheckItems({ checkId: selectedCheck.value.id, itemIds: rows.map((row) => row.id), approved: true });
  await loadItems();
  await loadChecks();
  if (candidateDialog.value) await loadCandidates(true);
  ElMessage.success(`已确认 ${rows.length} 条盘点记录`);
}
async function finish() { await ElMessageBox.confirm('结束后将不能继续盘点，是否继续？', '结束盘点', { type: 'warning' }); await finishGoodsCheck(selectedCheck.value.id); await loadChecks(); selectedCheck.value = { ...selectedCheck.value, status: 2 }; ElMessage.success('盘点已结束'); }
async function download(type) {
  const blob = await exportGoodsCheck(selectedCheck.value.id, type);
  if (blob instanceof Blob && blob.type && blob.type.includes('application/json')) {
    const errText = await blob.text();
    const errJson = JSON.parse(errText || '{}');
    return ElMessage.error(errJson.message || '导出失败');
  }
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = `${selectedCheck.value.checkName}-${type}.xlsx`;
  link.click();
  URL.revokeObjectURL(url);
}
watch(() => itemPagination.pageSize, () => {
  if (itemPagination.page !== 1) {
    skipNextItemWatch = true;
    itemPagination.page = 1;
  }
  loadItems();
});
watch(() => itemPagination.page, () => {
  if (skipNextItemWatch) {
    skipNextItemWatch = false;
    return;
  }
  loadItems();
});
onMounted(async () => { await Promise.all([loadStores(), loadCategoryMappings()]); await loadChecks(); });
</script>

<style scoped>
.filters { display: flex; align-items: center; flex-wrap: wrap; gap: 10px; }
.filters :deep(.el-input) { width: 220px; }
.filters :deep(.el-select) { width: 150px; }
.check-filters { flex-wrap: nowrap; margin-bottom: 14px; }
.check-filters :deep(.el-select) { flex: 0 0 150px; }
.check-filters :deep(.el-button) { flex: 0 0 auto; }
.detail-card { margin-top: 16px; }
.detail-header { display: flex; align-items: center; justify-content: space-between; margin-bottom: 16px; }
.detail-header .muted { margin-left: 12px; color: var(--el-text-color-secondary); }
.muted-action { margin: 0 12px; color: var(--el-text-color-secondary); font-size: 13px; }
.detail-filters { flex-wrap: wrap; margin-bottom: 14px; }
.detail-filters :deep(.el-form-item) { flex: 0 0 auto; }
.detail-filters :deep(.el-input) { width: 190px; }
.detail-filters :deep(.el-select) { width: 145px; flex: 0 0 145px; }
.detail-filters :deep(.el-button) { flex: 0 0 auto; }
.batch-review-actions { display: inline-flex; align-items: center; gap: 8px; margin-left: 2px; color: var(--el-text-color-secondary); font-size: 13px; }
.candidate-filters { margin-bottom: 18px; }
.candidate-filters :deep(.el-input) { width: 260px; }
.drawer-section-title { margin-bottom: 8px; color: var(--el-text-color-secondary); font-size: 13px; }
.drawer-section-heading { display: flex; align-items: center; justify-content: space-between; gap: 16px; margin: 20px 0 8px; }
.drawer-section-heading strong { display: inline-block; max-width: 30em; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; vertical-align: bottom; }
.drawer-section-heading .muted { margin-left: 10px; color: var(--el-text-color-secondary); }
.candidate-drawer :deep(.el-drawer__body) { padding-top: 16px; }
.danger { color: var(--el-color-danger); }
.yd-check-page :deep(.el-table .cell) { min-width: 0; white-space: nowrap; }
.yd-check-page :deep(.el-table__cell) { white-space: nowrap; }
.ellipsis-text { display: inline-block; max-width: 12em; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; vertical-align: bottom; }
@media (max-width: 768px) {
  .candidate-drawer { width: 100% !important; }
  .candidate-filters :deep(.el-input) { width: min(260px, calc(100vw - 76px)); }
  .drawer-section-heading strong { max-width: 15em; }
}
</style>
