package com.tcm.admin.ui.viewmodels

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.paging.Pager
import androidx.paging.PagingConfig
import androidx.paging.PagingData
import androidx.paging.cachedIn
import com.tcm.admin.ApiClient
import com.tcm.admin.StoreScope
import com.tcm.admin.data.paging.StocktakingPagingSource
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flatMapLatest
import org.json.JSONObject
import javax.inject.Inject

@HiltViewModel
internal class StocktakingViewModel @Inject constructor(
    private val apiClient: ApiClient,
) : ViewModel() {

    @OptIn(ExperimentalCoroutinesApi::class)
    val checksFlow: Flow<PagingData<JSONObject>> = StoreScope.selectedStoreId
        .flatMapLatest { storeId ->
            Pager(
                config = PagingConfig(pageSize = 20, enablePlaceholders = false)
            ) {
                StocktakingPagingSource(apiClient, storeId)
            }.flow
        }.cachedIn(viewModelScope)
}
