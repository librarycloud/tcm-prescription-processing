package com.tcm.admin

import android.content.Context
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext
import org.json.JSONObject

internal object StoreScope {
    private const val PREFS_NAME = "store_scope_prefs"
    private const val KEY_SELECTED_STORE_ID = "selected_store_id"

    private val _stores = MutableStateFlow<List<JSONObject>>(emptyList())
    val stores = _stores.asStateFlow()

    private val _selectedStoreId = MutableStateFlow<Int?>(null)
    val selectedStoreId = _selectedStoreId.asStateFlow()

    private val _storesLoaded = MutableStateFlow(false)
    val storesLoaded = _storesLoaded.asStateFlow()

    fun restore(context: Context) {
        val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val saved = prefs.getInt(KEY_SELECTED_STORE_ID, -1)
        _selectedStoreId.value = saved.takeIf { it > 0 }
    }

    suspend fun loadStores(context: Context, isSuperAdmin: Boolean, force: Boolean = false) {
        if (!isSuperAdmin) {
            clear(context)
            return
        }
        if (_storesLoaded.value && !force) return
        if (_selectedStoreId.value == null) {
            restore(context)
        }
        runCatching {
            withContext(Dispatchers.IO) { ApiClient.availableStores() }
        }.onSuccess { values ->
            val list = (0 until values.length()).map { values.getJSONObject(it) }
            _stores.value = list
            _storesLoaded.value = true

            val current = _selectedStoreId.value
            when {
                list.size == 1 -> {
                    val onlyId = list.first().optInt("id").takeIf { it > 0 }
                    if (current != onlyId) {
                        persistSelection(context, onlyId)
                        _selectedStoreId.value = onlyId
                    }
                }
                current != null && list.none { it.optInt("id") == current } -> {
                    persistSelection(context, null)
                    _selectedStoreId.value = null
                }
            }
        }.onFailure { err ->
            if (err is CancellationException) throw err
        }
    }

    fun selectStore(context: Context, storeId: Int?) {
        if (_selectedStoreId.value == storeId) return
        _selectedStoreId.value = storeId
        persistSelection(context, storeId)
        ApiClient.clearResponseCache(context)
    }

    fun clear(context: Context) {
        _stores.value = emptyList()
        _selectedStoreId.value = null
        _storesLoaded.value = false
        persistSelection(context, null)
    }

    fun storeName(storeId: Int?, storeList: List<JSONObject>): String {
        if (storeId == null) return "全部门店"
        return storeList.firstOrNull { it.optInt("id") == storeId }
            ?.displayField("name", "全部门店")
            ?: "全部门店"
    }

    private fun persistSelection(context: Context, storeId: Int?) {
        val editor = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
        if (storeId != null && storeId > 0) {
            editor.putInt(KEY_SELECTED_STORE_ID, storeId)
        } else {
            editor.remove(KEY_SELECTED_STORE_ID)
        }
        editor.apply()
    }
}
