package com.tcm.admin.ui.viewmodels

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.paging.Pager
import androidx.paging.PagingConfig
import androidx.paging.PagingData
import androidx.paging.cachedIn
import com.tcm.admin.ApiClient
import com.tcm.admin.StoreScope
import com.tcm.admin.data.paging.DifferencesPagingSource
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.withContext
import org.json.JSONObject
import javax.inject.Inject

@HiltViewModel
internal class DifferencesViewModel @Inject constructor(
    private val apiClient: ApiClient,
) : ViewModel() {

    val tab = MutableStateFlow("current") // "current" | "logs"
    val registerProducts = MutableStateFlow<List<JSONObject>>(emptyList())
    private var lastLoadedCatalogStoreId: Int? = -2

    @OptIn(ExperimentalCoroutinesApi::class)
    val differencesFlow: Flow<PagingData<JSONObject>> = combine(
        tab, StoreScope.selectedStoreId
    ) { currentTab, storeId ->
        currentTab to storeId
    }.flatMapLatest { (currentTab, storeId) ->
        Pager(
            config = PagingConfig(pageSize = 20, enablePlaceholders = false)
        ) {
            DifferencesPagingSource(apiClient, currentTab, storeId)
        }.flow
    }.cachedIn(viewModelScope)

    suspend fun loadRegisterProducts(storeId: Int? = StoreScope.selectedStoreId.value) {
        if (lastLoadedCatalogStoreId == storeId && registerProducts.value.isNotEmpty()) return
        runCatching {
            withContext(Dispatchers.IO) { apiClient.productCatalog(storeId = storeId) }
        }.onSuccess { values ->
            registerProducts.value = (0 until values.length()).map { values.getJSONObject(it) }
            lastLoadedCatalogStoreId = storeId
        }.onFailure { if (it is kotlinx.coroutines.CancellationException) throw it }
    }
}
