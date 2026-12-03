package com.tcm.admin.data.paging

import androidx.paging.PagingSource
import androidx.paging.PagingState
import com.tcm.admin.ApiClient
import org.json.JSONObject

internal class DifferencesPagingSource(
    private val apiClient: ApiClient,
    private val tab: String,
    private val storeId: Int?,
) : PagingSource<Int, JSONObject>() {

    override suspend fun load(params: LoadParams<Int>): LoadResult<Int, JSONObject> {
        val page = params.key ?: 1
        return try {
            val response = if (tab == "current") {
                apiClient.differenceProductsPaged(storeId = storeId, page = page, pageSize = 20)
            } else {
                apiClient.differenceLogsPaged(storeId = storeId, page = page, pageSize = 20)
            }
            val list = response.optJSONArray("list")
            val items = buildList {
                for (i in 0 until (list?.length() ?: 0)) {
                    list?.optJSONObject(i)?.let { add(it) }
                }
            }

            LoadResult.Page(
                data = items,
                prevKey = if (page == 1) null else page - 1,
                nextKey = if (items.isEmpty() || items.size < 20) null else page + 1,
            )
        } catch (e: Exception) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            LoadResult.Error(e)
        }
    }

    override fun getRefreshKey(state: PagingState<Int, JSONObject>): Int? {
        return state.anchorPosition?.let { anchorPosition ->
            state.closestPageToPosition(anchorPosition)?.prevKey?.plus(1)
                ?: state.closestPageToPosition(anchorPosition)?.nextKey?.minus(1)
        }
    }
}
