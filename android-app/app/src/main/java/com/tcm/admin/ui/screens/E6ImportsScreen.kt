package com.tcm.admin

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Sync
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset

private data class E6Status(val value: Int?, val label: String)

internal class E6ImportsListState internal constructor(
    val scrollState: ScrollState,
    val lazyListState: LazyListState = LazyListState(),
) {
    val keyword = mutableStateOf("")
    val orderDate = mutableStateOf(serverToday().toString())
    val page = mutableStateOf(1)
    var pages by mutableStateOf(1)
    var total by mutableStateOf(0)
    var items by mutableStateOf<List<JSONObject>?>(null)
    var loaded by mutableStateOf(false)
    var loadedStoreId by mutableStateOf<Int?>(null)
}

@Composable
internal fun rememberE6ImportsListState(): E6ImportsListState {
    val scrollState = rememberScrollState()
    val lazyListState = rememberLazyListState()
    return remember(scrollState, lazyListState) { E6ImportsListState(scrollState, lazyListState) }
}

private val e6Statuses = listOf(
    E6Status(null, "全部"), E6Status(0, "待确认"), E6Status(1, "待映射"),
    E6Status(2, "导入异常"), E6Status(3, "已生成处方"), E6Status(4, "已驳回"),
    E6Status(5, "已取消"), E6Status(6, "数据冲突"), E6Status(7, "处理中"),
)

private fun e6StatusLabel(value: Int): String = e6Statuses.firstOrNull { it.value == value }?.label ?: "未知状态"
private fun e6PrescriptionStatusLabel(value: Int): String = when (value) {
    0 -> "进行中"
    1 -> "已完成"
    2 -> "已取消"
    else -> "-"
}
private fun e6CanConfirm(item: JSONObject): Boolean {
    val status = item.optInt("status", -1)
    val noPrescription = item.isNull("prescriptionId")
    val noActivePlan = item.isNull("processingPlanId") || item.optJSONObject("processingPlan")?.isNull("deletedAt") == false
    return (status in setOf(0, 1, 2) && noPrescription) || (status in setOf(3, 6) && noActivePlan)
}
private fun e6CanReview(item: JSONObject): Boolean = item.optInt("status", -1) in setOf(0, 1, 2) && item.isNull("prescriptionId")
private fun e6Money(value: Any?): String {
    if (value == null || value == JSONObject.NULL || value.toString().equals("null", ignoreCase = true)) return "-"
    return runCatching { "%.2f".format(java.util.Locale.US, value.toString().toDouble()) }.getOrDefault("-")
}
private fun e6Date(value: String): String = serverDateTime(value)
private fun e6DateMillis(value: String): Long? = runCatching {
    LocalDate.parse(value.take(10)).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli()
}.getOrNull()
private fun e6DateFromMillis(value: Long?): String? = value?.let {
    Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate().toString()
}
private fun e6SalespersonName(item: JSONObject): String? {
    val mapping = item.optJSONObject("salespersonUserMapping")
    return mapping?.optString("userName", "")?.takeIf { it.isNotBlank() } ?: item.optString("salespersonCode", "").takeIf { it.isNotBlank() }
}

private fun e6OperatorName(item: JSONObject): String {
    val mapped = item.optJSONObject("operatorUserMapping")?.displayField("userName", "")?.trim().orEmpty()
    return mapped.ifBlank { item.displayField("cashierName", "-") }
}

private fun e6OperatorMapped(item: JSONObject): Boolean =
    item.optJSONObject("operatorUserMapping")?.displayField("userName", "")?.trim().orEmpty().isNotBlank()
private fun e6Batches(totalDose: Int, count: Int): JSONArray {
    val result = JSONArray()
    val safeCount = count.coerceIn(1, totalDose)
    val base = totalDose / safeCount
    val remainder = totalDose % safeCount
    var processDate = serverToday()
    repeat(safeCount) { index ->
        val batchDose = base + if (index < remainder) 1 else 0
        result.put(JSONObject().put("totalDose", batchDose).put("scheduleType", 1).put("processDate", processDate.toString()))
        processDate = processDate.plusDays(batchDose.toLong())
    }
    return result
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun E6ImportsScreen(
    user: JSONObject?,
    onNavigate: (Route) -> Unit,
    listState: E6ImportsListState,
) {
    val context = LocalContext.current.applicationContext
    val selectedStoreId by StoreScope.selectedStoreId.collectAsStateWithLifecycle()
    var keyword by listState.keyword
    var orderDate by listState.orderDate
    var datePickerOpen by remember { mutableStateOf(false) }
    var page by listState.page
    var items by listState::items
    var selectedIds by remember { mutableStateOf<Set<Int>>(emptySet()) }
    var rejectTarget by remember { mutableStateOf<JSONObject?>(null) }
    var loading by remember { mutableStateOf(false) }
    var actionLoading by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var notice by remember { mutableStateOf<String?>(null) }
    var refreshing by remember { mutableStateOf(false) }
    var lastAutoKeyword by remember { mutableStateOf("") }
    var lastLoadedOrderDate by remember { mutableStateOf(orderDate) }
    var lastLoadedPage by remember { mutableStateOf(page) }
    val scope = rememberCoroutineScope()

    suspend fun refreshFromServer(isLoadMore: Boolean = false) {
        if (refreshing || (isLoadMore && loading)) return
        if (isLoadMore) {
            loading = true
        } else {
            refreshing = true
        }
        error = null
        val targetStoreId = selectedStoreId
        try {
            val data = withContext(Dispatchers.IO) {
                ApiClient.e6Imports(
                    keyword = keyword.trim(),
                    orderDate = orderDate,
                    storeId = targetStoreId,
                    page = page,
                    pageSize = 20,
                )
            }
            val list = data.optJSONArray("list") ?: JSONArray()
            val newItems = (0 until list.length()).map { list.getJSONObject(it) }
            
            if (isLoadMore) {
                items = (items ?: emptyList()) + newItems
            } else {
                items = newItems
            }
            
            data.optJSONObject("pagination")?.let { pagination ->
                listState.pages = pagination.optInt("pages", 1).coerceAtLeast(1)
                listState.total = pagination.optInt("total", pagination.optInt("total", (items ?: emptyList()).size))
            }
            if (page > listState.pages) {
                page = listState.pages
                lastLoadedPage = listState.pages
            }
            if (targetStoreId == null) {
                ApiClient.saveE6ImportCache(context, data)
            }
            listState.loadedStoreId = targetStoreId
            listState.loaded = true
            if (!isLoadMore) {
                selectedIds = emptySet()
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (failure: Throwable) {
            error = failure.message ?: "加载E6导入记录失败"
        } finally {
            refreshing = false
            loading = false
        }
    }

    fun runAction(action: suspend () -> Unit, success: String) {
        if (actionLoading) return
        actionLoading = true
        error = null
        scope.launch {
            try {
                withContext(Dispatchers.IO) { action() }
                notice = success
                InteractionFeedback.success(context)
                selectedIds = emptySet()
                ApiClient.clearResponseCache(context)
                refreshFromServer()
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (failure: Throwable) {
                error = failure.message ?: "操作失败"
                InteractionFeedback.error(context)
            }
            actionLoading = false
        }
    }

    LaunchedEffect(Unit) {
        if (listState.loaded && listState.loadedStoreId == selectedStoreId) return@LaunchedEffect
        if (!listState.loaded && selectedStoreId == null) {
            val cached = withContext(Dispatchers.IO) { ApiClient.loadE6ImportCache(context) }
            cached?.optJSONArray("list")?.let { list ->
                items = (0 until list.length()).map { list.getJSONObject(it) }
                cached.optJSONObject("pagination")?.let { pagination ->
                    listState.pages = pagination.optInt("pages", 1).coerceAtLeast(1)
                    listState.total = pagination.optInt("total", list.length())
                }
                listState.loadedStoreId = null
                listState.loaded = true
            }
        }
        if (items == null || listState.loadedStoreId != selectedStoreId) {
            loading = true
            ApiClient.clearResponseCache(context)
            refreshFromServer()
            loading = false
        }
    }

    LaunchedEffect(selectedStoreId) {
        if (!listState.loaded) return@LaunchedEffect
        if (selectedStoreId != listState.loadedStoreId) {
            page = 1
            lastLoadedPage = 1
            refreshFromServer()
        }
    }

    LaunchedEffect(keyword) {
        val term = keyword.trim()
        if (term.isBlank()) {
            lastAutoKeyword = ""
            return@LaunchedEffect
        }
        if (!shouldAutoSearchQuery(term)) {
            lastAutoKeyword = ""
            return@LaunchedEffect
        }
        kotlinx.coroutines.delay(300)
        if (keyword.trim() != term || lastAutoKeyword == term) return@LaunchedEffect
        lastAutoKeyword = term
        page = 1
        lastLoadedPage = 1
        refreshFromServer()
    }

    LaunchedEffect(orderDate) {
        if (!listState.loaded) return@LaunchedEffect
        if (orderDate != lastLoadedOrderDate) {
            lastLoadedOrderDate = orderDate
            page = 1
            lastLoadedPage = 1
            refreshFromServer()
        }
    }

    LaunchedEffect(page) {
        if (!listState.loaded) return@LaunchedEffect
        if (page != lastLoadedPage) {
            lastLoadedPage = page
            refreshFromServer()
        }
    }

    val currentPage = page.coerceIn(1, listState.pages)
    val currentItems = items.orEmpty()

    PullToRefreshBox(
        isRefreshing = refreshing,
        onRefresh = {
            page = 1
            lastLoadedPage = 1
            scope.launch {
                ApiClient.clearResponseCache(context)
                refreshFromServer()
            }
        },
        modifier = Modifier.fillMaxSize(),
    ) {
        LazyColumn(
            state = listState.lazyListState,
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(16.dp),
        ) {
            item(key = "header") {
                SectionHeader("E6诊所处方导入", "核对E6订单，确认后生成处方与加工计划")
                Spacer(Modifier.height(12.dp))
                SearchBarField(
                    value = keyword,
                    onValueChange = {
                        keyword = it
                        if (it.isBlank()) {
                            page = 1
                            lastLoadedPage = 1
                            scope.launch { refreshFromServer() }
                        }
                    },
                    placeholder = "搜索订单号、顾客、电话或销售员号",
                    onSearch = {
                        page = 1
                        lastLoadedPage = 1
                        lastAutoKeyword = keyword.trim()
                        scope.launch { refreshFromServer() }
                    },
                )
                Spacer(Modifier.height(8.dp))
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    SegmentedButton(
                        label = "今日订单",
                        selected = orderDate == serverToday().toString(),
                        onClick = { page = 1; orderDate = serverToday().toString() },
                        modifier = Modifier.weight(1f),
                        centerLabel = true,
                    )
                    SegmentedButton(
                        label = "全部日期",
                        selected = orderDate.isBlank(),
                        onClick = { page = 1; orderDate = "" },
                        modifier = Modifier.weight(1f),
                        centerLabel = true,
                    )
                }

                Spacer(Modifier.height(8.dp))
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Surface(
                        onClick = { datePickerOpen = true },
                        modifier = Modifier
                            .weight(1f)
                            .heightIn(min = 48.dp),
                        shape = FieldShape,
                        color = MaterialTheme.colorScheme.surface,
                        border = BorderStroke(0.5.dp, CardBorderColor),
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Icon(
                                Icons.Default.CalendarMonth,
                                contentDescription = "选择订单日期",
                                tint = Primary,
                                modifier = Modifier.size(18.dp),
                            )
                            Spacer(Modifier.width(8.dp))
                            Text(
                                text = orderDate.takeIf { it.isNotBlank() }?.let { "订单日期：$it" } ?: "选择订单日期",
                                modifier = Modifier.weight(1f),
                                color = if (orderDate.isBlank()) Muted else Ink,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Medium,
                                maxLines = 1,
                                softWrap = false,
                            )
                        }
                    }
                    OutlinedButton(
                        onClick = {
                            page = 1
                            lastLoadedPage = 1
                            scope.launch {
                                ApiClient.clearResponseCache(context)
                                refreshFromServer()
                            }
                        },
                        enabled = !refreshing,
                        modifier = Modifier.height(SearchControlHeight),
                        shape = FieldShape,
                    ) {
                        Icon(Icons.Default.Refresh, null, Modifier.size(16.dp))
                        Spacer(Modifier.width(4.dp))
                        Text("刷新", fontSize = 12.sp)
                    }
                }
            }

            if (notice != null) {
                item(key = "notice") {
                    Text(notice!!, color = Success, fontSize = 13.sp, modifier = Modifier.padding(top = 9.dp))
                }
            }

            if (error != null) {
                item(key = "error") {
                    ErrorStateView(message = error!!, onRetry = { scope.launch { refreshFromServer() } })
                }
            }

            if (loading && items == null) {
                item(key = "loading") {
                    Spacer(Modifier.height(12.dp))
                    LoadingState("正在加载E6导入记录")
                }
            } else if (currentItems.isEmpty()) {
                item(key = "empty") {
                    Spacer(Modifier.height(12.dp))
                    EmptyState("暂无符合条件的E6处方导入记录")
                }
            } else {
                item(key = "count_header") {
                    Spacer(Modifier.height(12.dp))
                    Text("共 ${listState.total} 条记录", color = Muted, fontSize = 12.sp)
                    Spacer(Modifier.height(7.dp))
                }
                val isStoreStaff = user?.optInt("role", -1) == 3
                items(currentItems, key = { it.optInt("id") }) { item ->
                    E6ImportCard(
                        item = item,
                        selected = selectedIds.contains(item.optInt("id")),
                        selectable = !isStoreStaff && e6CanReview(item),
                        canManage = !isStoreStaff,
                        onSelect = { checked -> selectedIds = if (checked) selectedIds + item.optInt("id") else selectedIds - item.optInt("id") },
                        onDetail = { onNavigate(Route.E6ImportDetail(item.optInt("id"))) },
                        onConfirm = { onNavigate(Route.E6ImportConfirm(RouteParams.put(item))) },
                        onRevalidate = { runAction({ ApiClient.revalidateE6Import(item.optInt("id")) }, "已完成重新校验") },
                        onReject = { rejectTarget = item },
                    )
                    Spacer(Modifier.height(9.dp))
                }
                if (!isStoreStaff && selectedIds.size >= 2) {
                    val mergeItems = currentItems.filter { selectedIds.contains(it.optInt("id")) && e6CanReview(it) }
                    item(key = "merge_button") {
                        Button(
                            enabled = mergeItems.size >= 2 && !actionLoading,
                            onClick = { onNavigate(Route.E6ImportConfirm(RouteParams.put(mergeItems.first()), mergeItems.map { it.optInt("id") })) },
                            modifier = Modifier.fillMaxWidth().heightIn(min = 44.dp),
                            shape = FieldShape,
                            colors = ButtonDefaults.buttonColors(containerColor = Primary),
                        ) { Text("合并选中订单并生成处方 (${mergeItems.size})", fontWeight = FontWeight.SemiBold) }
                        Spacer(Modifier.height(8.dp))
                    }
                }
                if (page < listState.pages) {
                    item(key = "loadMore") {
                        Box(
                            modifier = Modifier.fillMaxWidth().padding(16.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            CircularProgressIndicator(modifier = Modifier.size(24.dp), strokeWidth = 2.dp, color = Primary)
                        }
                        LaunchedEffect(Unit) {
                            page++
                            lastLoadedPage = page
                            refreshFromServer(isLoadMore = true)
                        }
                    }
                }
            }
        }
    }

    if (datePickerOpen) {
        val pickerState = androidx.compose.material3.rememberDatePickerState(
            initialSelectedDateMillis = e6DateMillis(orderDate),
        )
        DatePickerDialog(
            onDismissRequest = { datePickerOpen = false },
            confirmButton = {
                TextButton(
                    enabled = pickerState.selectedDateMillis != null,
                    onClick = {
                        e6DateFromMillis(pickerState.selectedDateMillis)?.let {
                            page = 1
                            orderDate = it
                        }
                        datePickerOpen = false
                    },
                ) { Text("确定") }
            },
            dismissButton = { TextButton(onClick = { datePickerOpen = false }) { Text("取消") } },
        ) {
            DatePicker(
                state = pickerState,
                title = null,
                showModeToggle = false,
            )
        }
    }

    rejectTarget?.let { value ->
        RejectE6Dialog(loading = actionLoading, onDismiss = { rejectTarget = null }) { reason ->
            rejectTarget = null
            runAction({ ApiClient.rejectE6Import(value.optInt("id"), reason) }, "已驳回E6订单")
        }
    }
}

@Composable
private fun E6ImportCard(
    item: JSONObject,
    selected: Boolean,
    selectable: Boolean,
    canManage: Boolean = true,
    onSelect: (Boolean) -> Unit,
    onDetail: () -> Unit,
    onConfirm: () -> Unit,
    onRevalidate: () -> Unit,
    onReject: () -> Unit,
) {
    val isPaid = item.optInt("isPaid", 0) == 1
    val paidText = if (isPaid) "已付款" else "未付款"
    val orderNo = item.displayField("externalOrderNo", "-")
    val phone = maskPhone(item.optString("phone"))

    AppCard(onClick = onDetail) {
        Column(Modifier.fillMaxWidth()) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    if (canManage) {
                        androidx.compose.material3.Checkbox(
                            checked = selected,
                            enabled = selectable,
                            onCheckedChange = onSelect,
                            modifier = Modifier.size(24.dp).padding(end = 8.dp)
                        )
                        Spacer(Modifier.width(8.dp))
                    }
                    Text(
                        text = item.displayField("customerName", "未填写顾客"),
                        color = Ink,
                        fontWeight = FontWeight.Bold,
                        fontSize = 16.sp,
                    )
                }
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                    StatusPill(paidText)
                    StatusPill(e6StatusLabel(item.optInt("status", -1)))
                }
            }
            Spacer(Modifier.height(6.dp))
            Text(
                text = "$phone  ·  单号：$orderNo",
                color = RegularText,
                fontSize = 12.5.sp,
            )
            Spacer(Modifier.height(2.dp))
            Text(
                text = "${e6Date(item.optString("sourceCreatedAt"))}  ·  ${item.optInt("doseCount", 0)}剂  ·  ¥${e6Money(item.opt("totalPrice"))}",
                color = Muted,
                fontSize = 12.sp,
            )
            Text(
                "操作员：${e6OperatorName(item)}　·　销售员：${e6SalespersonName(item) ?: "-"}",
                color = Muted,
                fontSize = 12.sp,
                maxLines = 1,
            )
            if (item.displayField("cashierName", "").isNotBlank() && !e6OperatorMapped(item)) {
                Text("未配置用户映射，请在门店 E6 配置中维护", color = Danger, fontSize = 12.sp)
            }
            val errorMessage = item.displayField("errorMessage", "")
            if (errorMessage.isNotBlank()) {
                Spacer(Modifier.height(2.dp))
                Text(errorMessage, color = Danger, fontSize = 12.sp, maxLines = 2)
            }
        }
        if (canManage) {
            Spacer(Modifier.height(5.dp))
            @OptIn(ExperimentalLayoutApi::class)
            FlowRow(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.End),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                if (e6CanReview(item)) {
                    TextButton(onClick = onRevalidate, contentPadding = PaddingValues(horizontal = 8.dp, vertical = 2.dp)) { Icon(Icons.Default.Sync, null, Modifier.width(16.dp)); Spacer(Modifier.width(4.dp)); Text("重校验") }
                    TextButton(onClick = onReject, contentPadding = PaddingValues(horizontal = 8.dp, vertical = 2.dp)) { Icon(Icons.Default.Close, null, Modifier.width(16.dp)); Spacer(Modifier.width(4.dp)); Text("驳回", color = Danger) }
                }
                if (e6CanConfirm(item)) {
                    Button(onClick = onConfirm, shape = FieldShape, contentPadding = PaddingValues(horizontal = 12.dp, vertical = 2.dp)) { Icon(Icons.Default.CheckCircle, null, Modifier.width(16.dp)); Spacer(Modifier.width(4.dp)); Text("确认导入") }
                }
            }
        }
    }
}

private data class E6BatchDraft(
    val key: Int,
    val dose: String,
    val date: String,
    val scheduleType: Int = 1,
    val processTypeId: Int = 0,
)

private fun e6DraftBatches(totalDose: Int, count: Int): List<E6BatchDraft> {
    val source = e6Batches(totalDose.coerceAtLeast(1), count.coerceIn(1, totalDose.coerceAtLeast(1)))
    return (0 until source.length()).map { index ->
        val batch = source.getJSONObject(index)
        E6BatchDraft(
            key = index,
            dose = batch.optInt("totalDose").toString(),
            date = batch.displayField("processDate", serverToday().toString()),
            scheduleType = batch.optInt("scheduleType", 1),
        )
    }
}

@Composable
internal fun E6ImportDetailScreen(
    id: Int,
    user: JSONObject? = null,
    onConfirm: (JSONObject) -> Unit,
    onPrescription: (Int) -> Unit,
) {
    var detail by remember { mutableStateOf<JSONObject?>(null) }
    var loading by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(id) {
        loading = true
        runCatching { withContext(Dispatchers.IO) { ApiClient.e6ImportDetail(id) } }
            .onSuccess { detail = it }
            .onFailure { rethrowCancellation(it); error = it.message ?: "加载E6订单详情失败" }
        loading = false
    }

    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp)) {
        SectionHeader("订单详情", "核对原始订单、处方和加工计划")
        Spacer(Modifier.height(12.dp))
        error?.let { Text(it, color = Danger, fontSize = 13.sp) }
        when {
            loading -> LoadingState("正在加载订单详情")
            detail == null -> EmptyState("暂无订单详情")
            else -> {
                val value = detail!!
                AppCard {
                    DetailLine("E6订单号", value.displayField("externalOrderNo"))
                    DetailLine("订单时间", e6Date(value.optString("sourceCreatedAt")))
                    DetailLine("顾客", value.displayField("customerName"))
                    DetailLine("手机号", maskPhone(value.optString("phone")))
                    DetailLine("操作员", e6OperatorName(value))
                    DetailLine("销售员", e6SalespersonName(value) ?: "-")
                    if (value.displayField("cashierName", "").isNotBlank() && !e6OperatorMapped(value)) {
                        DetailLine("用户映射", "未配置，请在门店 E6 配置中维护", Danger)
                    }
                    DetailLine("剂数", "${value.optInt("doseCount", 0)}剂")
                    DetailLine(
                        "付款",
                        if (value.optInt("isPaid") == 1) "已付款" else "未付款",
                        if (value.optInt("isPaid") == 1) Success else Brown,
                    )
                    DetailLine("总价", "¥${e6Money(value.opt("totalPrice"))}")
                    DetailLine("备注", value.displayField("remark"))
                    value.displayField("errorMessage", "").takeIf { it.isNotBlank() }?.let { DetailLine("错误信息", it, Danger) }
                }
                Spacer(Modifier.height(10.dp))
                value.optJSONObject("prescription")?.let { prescription ->
                    AppCard {
                        Text("对应处方", color = Ink, fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
                        Spacer(Modifier.height(5.dp))
                        DetailLine("处方号", prescription.displayField("prescriptionNo"))
                        DetailLine("状态", e6PrescriptionStatusLabel(prescription.optInt("status", 0)))
                        if (prescription.optInt("id") > 0) Button(onClick = { onPrescription(prescription.optInt("id")) }, shape = FieldShape, colors = ButtonDefaults.buttonColors(containerColor = Primary)) { Text("查看对应处方") }
                    }
                    Spacer(Modifier.height(10.dp))
                }
                value.optJSONObject("processingPlan")?.let { plan ->
                    AppCard {
                        Text("加工计划", color = Ink, fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
                        Spacer(Modifier.height(5.dp))
                        DetailLine("计划状态", planStatus(plan.optInt("status", 0)))
                        DetailLine("加工剂数", "${plan.optInt("totalDose", 0)}剂")
                        DetailLine("加工备注", plan.displayField("processRemark"))
                    }
                    Spacer(Modifier.height(10.dp))
                }
                value.optJSONObject("rawPayload")?.optJSONArray("items")?.let { items ->
                    AppCard {
                        Text("E6处方明细（${items.length()}项）", color = Ink, fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
                        Spacer(Modifier.height(5.dp))
                        E6PrescriptionItemRow(
                            name = "药材名称",
                            doseCount = "剂数",
                            singleQuantity = "单剂量",
                            totalQuantity = "总量",
                            header = true,
                        )
                        (0 until items.length()).take(50).forEach { index ->
                            val item = items.optJSONObject(index) ?: return@forEach
                            val unit = item.displayField("unit", "")
                            E6PrescriptionItemRow(
                                name = "${index + 1}. ${item.displayField("name", "药材")}",
                                doseCount = quantityText(item.opt("doseCount")),
                                singleQuantity = "${quantityText(item.opt("quantity"))}$unit",
                                totalQuantity = "${quantityText(item.opt("totalQuantity"))}$unit",
                            )
                        }
                    }
                }
                val isStoreStaff = user?.optInt("role", -1) == 3
                if (!isStoreStaff && e6CanConfirm(value)) {
                    Spacer(Modifier.height(12.dp))
                    Button(onClick = { onConfirm(value) }, modifier = Modifier.fillMaxWidth().heightIn(min = 46.dp), shape = FieldShape, colors = ButtonDefaults.buttonColors(containerColor = Primary)) {
                        Text(if (value.isNull("prescriptionId")) "确认导入并生成加工计划" else "重新生成加工计划", fontWeight = FontWeight.SemiBold)
                    }
                }
            }
        }
    }
}

@Composable
private fun E6PrescriptionItemRow(
    name: String,
    doseCount: String,
    singleQuantity: String,
    totalQuantity: String,
    header: Boolean = false,
) {
    Row(
        Modifier
            .fillMaxWidth()
            .padding(vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            name,
            color = if (header) Muted else RegularText,
            fontSize = if (header) 11.sp else 12.sp,
            fontWeight = if (header) FontWeight.Medium else FontWeight.Normal,
            modifier = Modifier.weight(1.5f),
        )
        Text(
            doseCount,
            color = if (header) Muted else RegularText,
            fontSize = if (header) 11.sp else 12.sp,
            textAlign = androidx.compose.ui.text.style.TextAlign.End,
            modifier = Modifier.weight(0.55f),
        )
        Text(
            singleQuantity,
            color = if (header) Muted else RegularText,
            fontSize = if (header) 11.sp else 12.sp,
            textAlign = androidx.compose.ui.text.style.TextAlign.End,
            modifier = Modifier.weight(0.9f),
        )
        Text(
            totalQuantity,
            color = if (header) Muted else Ink,
            fontSize = if (header) 11.sp else 12.sp,
            fontWeight = if (header) FontWeight.Medium else FontWeight.SemiBold,
            textAlign = androidx.compose.ui.text.style.TextAlign.End,
            modifier = Modifier.weight(0.9f),
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun E6ImportConfirmScreen(
    initial: JSONObject,
    mergeIds: List<Int>,
    onDone: () -> Unit,
) {
    val context = LocalContext.current.applicationContext
    val scope = rememberCoroutineScope()
    val hasPrescription = !initial.isNull("prescriptionId")
    var customer by remember(initial) { mutableStateOf(initial.displayField("customerName", "")) }
    var phone by remember(initial) { mutableStateOf(initial.displayField("phone", "")) }
    var dose by remember(initial) { mutableStateOf(initial.optInt("doseCount", 1).toString()) }
    var batchCount by remember(initial) { mutableStateOf("1") }
    var autoAllocationEnabled by remember(initial) { mutableStateOf(true) }
    var bagsPerDose by remember(initial) { mutableStateOf("2") }
    var volumeMl by remember(initial) { mutableStateOf("200") }
    var doctorId by remember(initial) { mutableStateOf(initial.optJSONObject("doctorMapping")?.optJSONObject("doctor")?.optInt("id") ?: initial.optJSONObject("prescription")?.optJSONObject("doctor")?.optInt("id") ?: 0) }
    var processTypeId by remember { mutableStateOf(0) }
    var pickupMethod by remember { mutableStateOf(0) }
    var doctors by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var processTypes by remember { mutableStateOf<List<JSONObject>>(emptyList()) }
    var batches by remember(initial) { mutableStateOf(e6DraftBatches(initial.optInt("doseCount", 1), 1)) }
    var editingDateBatchIndex by remember { mutableStateOf<Int?>(null) }
    var loading by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(Unit) {
        runCatching { withContext(Dispatchers.IO) { Pair(ApiClient.doctors(), ApiClient.processTypes()) } }
            .onSuccess { (doctorData, typeData) ->
                doctors = (0 until doctorData.length()).map { doctorData.getJSONObject(it) }
                processTypes = (0 until typeData.length()).map { typeData.getJSONObject(it) }
                if (processTypeId == 0) processTypeId = processTypes.firstOrNull()?.optInt("id") ?: 0
            }
            .onFailure { rethrowCancellation(it); error = it.message ?: "加载基础数据失败" }
    }
    LaunchedEffect(dose, batchCount, autoAllocationEnabled) {
        val total = dose.toIntOrNull()
        val count = batchCount.toIntOrNull()
        if (autoAllocationEnabled && total != null && total > 0 && count != null && count in 1..total) {
            batches = e6DraftBatches(total, count)
            autoAllocationEnabled = false
        }
    }

    val selectedType = processTypes.firstOrNull { it.optInt("id") == processTypeId }
    val isDecoction = selectedType?.optString("code") == "DECOCTION" || selectedType?.optString("name") == "代煎"
    val totalDose = dose.toIntOrNull() ?: 0
    val allocatedDose = batches.sumOf { it.dose.toIntOrNull() ?: 0 }
    val validBatches = totalDose > 0 && allocatedDose == totalDose && batches.isNotEmpty() && batches.all {
        it.dose.toIntOrNull()?.let { value -> value > 0 } == true &&
            (it.scheduleType == 2 || it.date.isNotBlank())
    }
    val canSubmit = !loading && (hasPrescription || doctorId > 0) && processTypeId > 0 && validBatches && (!isDecoction || (bagsPerDose.toIntOrNull()?.let { it > 0 } == true && volumeMl.toIntOrNull()?.let { it > 0 } == true))

    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp)) {
        SectionHeader(if (mergeIds.size > 1) "合并订单并生成处方" else "确认导入并生成加工计划", if (mergeIds.size > 1) "已选择 ${mergeIds.size} 个E6订单" else "核对信息后提交，生成处方和加工计划")
        Spacer(Modifier.height(12.dp))
        error?.let { Text(it, color = Danger, fontSize = 13.sp) }
        AppCard {
            OutlinedTextField(customer, { customer = it }, Modifier.fillMaxWidth(), label = { Text("顾客姓名") }, singleLine = true, shape = FieldShape)
            Spacer(Modifier.height(10.dp)); OutlinedTextField(phone, { phone = it }, Modifier.fillMaxWidth(), label = { Text("手机号") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone), shape = FieldShape)
            Spacer(Modifier.height(10.dp)); Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(dose, { dose = it.filter(Char::isDigit); autoAllocationEnabled = true }, Modifier.weight(1f), label = { Text("总剂数 *") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), shape = FieldShape)
                OutlinedTextField(batchCount, { batchCount = it.filter(Char::isDigit); autoAllocationEnabled = true }, Modifier.weight(1f), label = { Text("批次数") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), shape = FieldShape)
            }
            Spacer(Modifier.height(14.dp)); Text("系统医生${if (hasPrescription) "" else " *"}", color = Ink, fontWeight = FontWeight.Medium, fontSize = 13.sp)
            Spacer(Modifier.height(6.dp)); Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(7.dp)) { doctors.forEach { doctor -> SegmentedButton(doctor.displayField("name", "医生"), doctorId == doctor.optInt("id"), { doctorId = doctor.optInt("id") }) } }
            Spacer(Modifier.height(14.dp)); Text("加工方式 *", color = Ink, fontWeight = FontWeight.Medium, fontSize = 13.sp)
            Spacer(Modifier.height(6.dp)); Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(7.dp)) { processTypes.forEach { type -> SegmentedButton(type.displayField("name", "加工"), processTypeId == type.optInt("id"), { processTypeId = type.optInt("id"); batches = batches.map { it.copy(processTypeId = 0) } }) } }
        }
        Spacer(Modifier.height(12.dp))
        AppCard {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) { Text("加工批次", color = Ink, fontWeight = FontWeight.SemiBold, fontSize = 15.sp); Text("系统已自动分配，可逐批设置剂数、日期或等待通知", color = Muted, fontSize = 12.sp) }
                TextButton(onClick = { if (totalDose > 0) { batchCount = batches.size.toString(); autoAllocationEnabled = true } }) { Text("重新自动分配") }
            }
            Spacer(Modifier.height(8.dp))
            batches.forEachIndexed { index, batch ->
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(7.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("第${index + 1}批", color = Ink, fontSize = 12.sp, modifier = Modifier.defaultMinSize(minWidth = 42.dp))
                    OutlinedTextField(
                        batch.dose,
                        { value -> batches = batches.toMutableList().also { it[index] = batch.copy(dose = value.filter(Char::isDigit)) } },
                        Modifier.weight(1f),
                        label = { Text("剂数") },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                        shape = FieldShape,
                    )
                    if (batches.size > 1) TextButton(onClick = { batches = batches.toMutableList().also { it.removeAt(index) }; batchCount = batches.size.toString() }) { Text("删", color = Danger) }
                }
                Spacer(Modifier.height(6.dp))
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    SegmentedButton(
                        label = "指定日期",
                        selected = batch.scheduleType == 1,
                        onClick = {
                            batches = batches.toMutableList().also { it[index] = batch.copy(scheduleType = 1, date = batch.date.ifBlank { serverToday().toString() }) }
                        },
                        modifier = Modifier.weight(1f),
                        centerLabel = true,
                    )
                    SegmentedButton(
                        label = "等待通知",
                        selected = batch.scheduleType == 2,
                        onClick = {
                            batches = batches.toMutableList().also { it[index] = batch.copy(scheduleType = 2, date = "") }
                        },
                        modifier = Modifier.weight(1f),
                        centerLabel = true,
                    )
                }
                Spacer(Modifier.height(6.dp))
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("加工", color = Muted, fontSize = 12.sp)
                    processTypes.forEach { type ->
                        val typeId = type.optInt("id")
                        val isSelected = batch.processTypeId == typeId || (batch.processTypeId == 0 && processTypeId == typeId)
                        SegmentedButton(type.displayField("name", "加工"), isSelected, { batches = batches.toMutableList().also { it[index] = batch.copy(processTypeId = typeId) } })
                    }
                }
                if (batch.scheduleType == 1) {
                    Spacer(Modifier.height(6.dp))
                    OutlinedTextField(
                        batch.date,
                        { value -> batches = batches.toMutableList().also { it[index] = batch.copy(date = value) } },
                        Modifier.fillMaxWidth(),
                        label = { Text("加工日期") },
                        singleLine = true,
                        shape = FieldShape,
                        trailingIcon = {
                            IconButton(onClick = { editingDateBatchIndex = index }) {
                                Icon(Icons.Default.CalendarMonth, contentDescription = "Select Date", tint = Primary)
                            }
                        }
                    )
                }
                if (index < batches.lastIndex) Spacer(Modifier.height(7.dp))
            }
            Spacer(Modifier.height(8.dp)); Text("已分配 $allocatedDose / $totalDose 剂", color = if (allocatedDose == totalDose) Success else Danger, fontSize = 12.sp)
            if (totalDose > 0 && batches.size < totalDose) TextButton(onClick = { batches = batches + E6BatchDraft(batches.size, "1", serverToday().toString()); batchCount = batches.size.toString() }) { Text("新增批次") }
        }
        if (isDecoction) {
            Spacer(Modifier.height(12.dp)); AppCard {
                Text("代煎参数", color = Ink, fontWeight = FontWeight.SemiBold, fontSize = 15.sp); Spacer(Modifier.height(8.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(bagsPerDose, { bagsPerDose = it.filter(Char::isDigit) }, Modifier.weight(1f), label = { Text("每剂袋数 *") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), shape = FieldShape)
                    OutlinedTextField(volumeMl, { volumeMl = it.filter(Char::isDigit) }, Modifier.weight(1f), label = { Text("每袋毫升 *") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), shape = FieldShape)
                }
            }
        }
        Spacer(Modifier.height(12.dp)); AppCard {
            Text("取货方式 *", color = Ink, fontWeight = FontWeight.SemiBold, fontSize = 15.sp); Spacer(Modifier.height(7.dp)); Row(horizontalArrangement = Arrangement.spacedBy(7.dp)) { listOf("自提", "跑腿", "快递").forEachIndexed { index, label -> SegmentedButton(label, pickupMethod == index, { pickupMethod = index }) } }
        }
        Spacer(Modifier.height(16.dp))
        LoadingButton(
            enabled = canSubmit,
            loading = loading,
            text = if (mergeIds.size > 1) "确认合并并生成" else "确认导入并生成加工计划",
            loadingText = "正在生成...",
            onClick = {
                loading = true
                error = null
                val batchPayloads = JSONArray()
                batches.forEach { batch ->
                    val batchDose = batch.dose.toIntOrNull() ?: 0
                    val batchPayload = JSONObject()
                        .put("totalDose", batchDose)
                        .put("scheduleType", batch.scheduleType)
                        .put("processDate", if (batch.scheduleType == 1) batch.date.trim() else JSONObject.NULL)
                    if (batch.processTypeId > 0) batchPayload.put("processTypeId", batch.processTypeId)
                    if (isDecoction) {
                        batchPayload
                            .put("bagCount", batchDose * (bagsPerDose.toIntOrNull() ?: 2))
                            .put("volumeMl", volumeMl.toIntOrNull() ?: 200)
                    }
                    batchPayloads.put(batchPayload)
                }
                val payload = JSONObject()
                    .put("customerName", customer.trim())
                    .put("phone", phone.trim())
                    .put("doseCount", totalDose)
                    .put("processTypeId", processTypeId)
                    .put("pickupMethod", pickupMethod)
                    .put("batches", batchPayloads)
                    .put("scheduleType", batches.firstOrNull()?.scheduleType ?: 1)
                    .put("processDate", batches.firstOrNull()?.takeIf { it.scheduleType == 1 }?.date?.trim() ?: JSONObject.NULL)
                if (isDecoction) {
                    payload
                        .put("bagsPerDose", bagsPerDose.toIntOrNull() ?: 0)
                        .put("volumeMl", volumeMl.toIntOrNull() ?: 0)
                }
                if (doctorId > 0) payload.put("doctorId", doctorId)
                scope.launch {
                    runCatching {
                        withContext(Dispatchers.IO) {
                            if (mergeIds.size > 1) {
                                ApiClient.mergeE6Imports(payload.put("ids", JSONArray().also { ids -> mergeIds.forEach { ids.put(it) } }))
                            } else {
                                ApiClient.confirmE6Import(initial.optInt("id"), payload)
                            }
                        }
                    }.onSuccess {
                        InteractionFeedback.success(context)
                        ApiClient.clearE6ImportCache(context)
                        ApiClient.clearResponseCache(context)
                        onDone()
                    }
                    .onFailure {
                        rethrowCancellation(it)
                        InteractionFeedback.error(context)
                        error = it.message ?: "生成处方和加工计划失败"
                    }
                    loading = false
                }
            },
            modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)
        )
        Spacer(Modifier.height(20.dp))
    }

    if (editingDateBatchIndex != null) {
        val index = editingDateBatchIndex!!
        val batch = batches.getOrNull(index)
        if (batch != null) {
            val pickerState = androidx.compose.material3.rememberDatePickerState(
                initialSelectedDateMillis = e6DateMillis(batch.date),
            )
            DatePickerDialog(
                onDismissRequest = { editingDateBatchIndex = null },
                confirmButton = {
                    TextButton(
                        enabled = pickerState.selectedDateMillis != null,
                        onClick = {
                            e6DateFromMillis(pickerState.selectedDateMillis)?.let { selectedDate ->
                                batches = batches.toMutableList().also { it[index] = batch.copy(date = selectedDate) }
                            }
                            editingDateBatchIndex = null
                        }
                    ) { Text("确定") }
                },
                dismissButton = { TextButton(onClick = { editingDateBatchIndex = null }) { Text("取消") } }
            ) {
                DatePicker(state = pickerState)
            }
        } else {
            editingDateBatchIndex = null
        }
    }
}

@Composable
private fun DetailLine(label: String, value: String, color: Color = RegularText) {
    val display = value.trim().takeUnless { it.isBlank() || it.equals("null", ignoreCase = true) } ?: "-"
    Row(Modifier.fillMaxWidth().padding(vertical = 3.dp)) {
        Text(label, color = Muted, fontSize = 12.sp, modifier = Modifier.defaultMinSize(minWidth = 76.dp))
        Text(display, color = color, fontSize = 13.sp)
    }
}

@Composable
private fun RejectE6Dialog(loading: Boolean, onDismiss: () -> Unit, onSubmit: (String) -> Unit) {
    var reason by remember { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("驳回E6订单") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                OutlinedTextField(reason, { reason = it }, Modifier.fillMaxWidth(), label = { Text("驳回原因 *") }, minLines = 3, shape = FieldShape)
            }
        },
        confirmButton = { Button(enabled = reason.isNotBlank() && !loading, onClick = { onSubmit(reason.trim()) }, colors = ButtonDefaults.buttonColors(containerColor = Danger), shape = FieldShape) { Text("确认驳回") } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("取消") } }
    )
}

@Composable
private fun LoadingState(label: String) { Column(Modifier.fillMaxWidth().padding(vertical = 48.dp), horizontalAlignment = Alignment.CenterHorizontally) { CircularProgressIndicator(color = Primary); Spacer(Modifier.height(10.dp)); Text(label, color = Muted, fontSize = 13.sp) } }

@Composable
private fun EmptyState(label: String) { Column(Modifier.fillMaxWidth().padding(vertical = 48.dp), horizontalAlignment = Alignment.CenterHorizontally) { Text(label, color = Muted, fontSize = 13.sp) } }
