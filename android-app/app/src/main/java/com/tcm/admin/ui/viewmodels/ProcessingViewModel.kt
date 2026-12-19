package com.tcm.admin.ui.viewmodels

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.paging.Pager
import androidx.paging.PagingConfig
import androidx.paging.PagingData
import androidx.paging.cachedIn
import com.tcm.admin.ApiClient
import com.tcm.admin.PackageItem
import com.tcm.admin.StoreScope
import com.tcm.admin.data.paging.ProcessingPickupPagingSource
import com.tcm.admin.data.paging.ProcessingPlansPagingSource
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import javax.inject.Inject

@HiltViewModel
internal class ProcessingViewModel @Inject constructor(
    private val apiClient: ApiClient
) : ViewModel() {

    val mode = MutableStateFlow("plans")

    // Plans Filters
    val activeView = MutableStateFlow("today-all")
    val plansKeyword = MutableStateFlow("")

    // Pickup Filters
    val pickupStatus = MutableStateFlow(0)
    val pickupKeyword = MutableStateFlow("")

    val stats = MutableStateFlow<JSONObject?>(null)
    private var statsJob: Job? = null

    @OptIn(ExperimentalCoroutinesApi::class, FlowPreview::class)
    val plansFlow: Flow<PagingData<JSONObject>> = combine(
        activeView,
        plansKeyword.debounce { if (it.isBlank()) 0L else 300L }.distinctUntilChanged(),
        StoreScope.selectedStoreId,
    ) { v, k, s ->
        ProcessingPlanFilterParams(v, k, s)
    }.flatMapLatest { params ->
        Pager(
            config = PagingConfig(pageSize = 20, enablePlaceholders = false)
        ) {
            ProcessingPlansPagingSource(apiClient, params.view, params.keyword, params.storeId)
        }.flow
    }.cachedIn(viewModelScope)

    @OptIn(ExperimentalCoroutinesApi::class, FlowPreview::class)
    val pickupFlow: Flow<PagingData<PackageItem>> = combine(
        pickupStatus,
        pickupKeyword.debounce { if (it.isBlank()) 0L else 300L }.distinctUntilChanged(),
        StoreScope.selectedStoreId,
    ) { s, k, st ->
        ProcessingPickupFilterParams(s, k, st)
    }.flatMapLatest { params ->
        Pager(
            config = PagingConfig(pageSize = 20, enablePlaceholders = false)
        ) {
            ProcessingPickupPagingSource(apiClient, params.status, params.keyword, params.storeId)
        }.flow
    }.cachedIn(viewModelScope)

    fun refreshStats(storeId: Int?) {
        statsJob?.cancel()
        statsJob = viewModelScope.launch {
            runCatching {
                withContext(Dispatchers.IO) { apiClient.processingStats(storeId) }
            }.onSuccess { summary ->
                stats.value = summary
            }.onFailure { if (it is kotlinx.coroutines.CancellationException) throw it }
        }
    }
}

internal data class ProcessingPlanFilterParams(
    val view: String,
    val keyword: String,
    val storeId: Int?
)

internal data class ProcessingPickupFilterParams(
    val status: Int,
    val keyword: String,
    val storeId: Int?
)
