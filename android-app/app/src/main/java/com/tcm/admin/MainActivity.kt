package com.tcm.admin

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.widget.Toast
import com.tcm.admin.util.DeviceUtils
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.navigation.toRoute
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.NavDestination.Companion.hasRoute
import androidx.navigation.NavController
import androidx.navigation.NavDestination
import androidx.navigation.NavGraph.Companion.findStartDestination
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.windowInsetsBottomHeight
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.windowInsetsPadding
import android.graphics.drawable.ColorDrawable
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.Assignment
import androidx.compose.material.icons.automirrored.filled.CompareArrows
import androidx.compose.material.icons.filled.AccountCircle
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.filled.AssignmentTurnedIn
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CloudDownload
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.GridView
import androidx.compose.material.icons.filled.Inventory
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Menu
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.CloudQueue
import androidx.compose.material.icons.filled.QrCodeScanner
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Storefront
import androidx.compose.material.icons.filled.SwapHoriz
import androidx.compose.material.icons.filled.Sync
import androidx.compose.material.icons.filled.SystemUpdate
import androidx.compose.material.icons.filled.Tune
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.TextButton
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.OutlinedButton
import androidx.compose.ui.window.Dialog
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.DrawerValue
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.SmallFloatingActionButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalDrawerSheet
import androidx.compose.material3.ModalNavigationDrawer
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.NavigationDrawerItem
import androidx.compose.material3.NavigationDrawerItemDefaults
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Shapes
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.lightColorScheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.rememberDrawerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.LocalView
import androidx.core.view.WindowCompat
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.tcm.admin.util.CacheManager
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import org.json.JSONObject

import dagger.hilt.android.AndroidEntryPoint

object ServerConfigNotifier {
    val serverConfigRequest = kotlinx.coroutines.flow.MutableSharedFlow<android.net.Uri>(
        replay = 1,
        extraBufferCapacity = 1,
        onBufferOverflow = kotlinx.coroutines.channels.BufferOverflow.DROP_OLDEST,
    )
    val importResult = kotlinx.coroutines.flow.MutableSharedFlow<Pair<Boolean, String>>(
        replay = 1,
        extraBufferCapacity = 1,
        onBufferOverflow = kotlinx.coroutines.channels.BufferOverflow.DROP_OLDEST
    )
    fun notify(success: Boolean, message: String) {
        importResult.tryEmit(success to message)
    }
    fun request(uri: android.net.Uri) {
        serverConfigRequest.tryEmit(uri)
    }
    @OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
    fun consumeRequest() {
        serverConfigRequest.resetReplayCache()
    }
    @OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
    fun consume() {
        importResult.resetReplayCache()
    }
}

@AndroidEntryPoint
class MainActivity : ComponentActivity() {

    companion object {
        val pushExtrasChannel = kotlinx.coroutines.channels.Channel<String>(
            capacity = 1,
            onBufferOverflow = kotlinx.coroutines.channels.BufferOverflow.DROP_OLDEST
        )
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent?.let { handleIntent(it) }
    }

    private fun handleIntent(intent: android.content.Intent?) {
        if (intent == null) return
        var extrasJson = intent.getStringExtra("jpush_extras")
        if (extrasJson.isNullOrBlank()) {
            intent.extras?.let { bundle ->
                val map = mutableMapOf<String, Any?>()
                for (key in bundle.keySet()) {
                    map[key] = bundle.get(key)
                }
                if (map.containsKey("transferId") || map.containsKey("transfer_id") || map.containsKey("planId") || map.containsKey("eventCode") || map.containsKey("businessId")) {
                    extrasJson = org.json.JSONObject(map).toString()
                }
            }
        }
        if (!extrasJson.isNullOrBlank()) {
            ApiClient.clearResponseCache(applicationContext)
            pushExtrasChannel.trySend(extrasJson)
        }
        if (intent.action == android.content.Intent.ACTION_VIEW && intent.data != null) {
            val uri = intent.data!!
            if (uri.scheme == "tcmadmin" || uri.scheme == "tcm") {
                // Never switch the API endpoint from an external intent without an
                // in-app confirmation. This prevents a malicious app from redirecting
                // an authenticated session to an attacker-controlled server.
                ServerConfigNotifier.request(uri)
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            @Suppress("DEPRECATION")
            window.isNavigationBarContrastEnforced = false
            @Suppress("DEPRECATION")
            window.isStatusBarContrastEnforced = false
        }
        @Suppress("DEPRECATION")
        window.statusBarColor = android.graphics.Color.TRANSPARENT
        @Suppress("DEPRECATION")
        window.navigationBarColor = android.graphics.Color.TRANSPARENT
        ApiClient.initBaseUrl(this)
        handleIntent(intent)
        setContent { 
            val context = androidx.compose.ui.platform.LocalContext.current
            val sharedPrefs = context.getSharedPreferences("privacy_prefs", android.content.Context.MODE_PRIVATE)
            var hasAgreedPrivacy by androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf(sharedPrefs.getBoolean("agreed_privacy", false)) }
            
            if (!hasAgreedPrivacy) {
                PrivacyPolicyDialog(
                    onAgree = {
                        sharedPrefs.edit().putBoolean("agreed_privacy", true).apply()
                        TcmApplication.initializeJPush(this@MainActivity)
                        hasAgreedPrivacy = true
                    }
                )
            } else {
                TcmAdminApp() 
            }
        }
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        ApiClient.onTrimMemory(level)
    }
}





@Composable
private fun TcmAdminApp() {
    val appContext = LocalContext.current.applicationContext
    val restoredSession = remember {
        ApiClient.loadSession(appContext)?.also { loaded ->
            if (loaded.user.optInt("role", -1) == 0) {
                StoreScope.restore(appContext)
            }
        }
    }
    
    var session by remember { mutableStateOf(restoredSession) }
    var scannedEquipmentInfo by remember { mutableStateOf<JSONObject?>(null) }
    val initialStart = remember { if (restoredSession != null) Route.Inventory() else Route.Login }

    LaunchedEffect(restoredSession) {
        if (restoredSession != null) {
            try {
                // Directly attempt FCM registration.
                // If GMS is completely missing, this will fail or throw,
                // and the FCM Service's OnCompleteListener will catch it and fallback to JPush.
                TcmFcmService.registerCurrentToken(appContext)
            } catch (e: Exception) {
                // Absolute fallback just in case the FCM API classes are completely missing
                TcmJPushReceiver.registerCurrentToken(appContext)
            }
        }
    }

    val navController = rememberNavController()

    LaunchedEffect(Unit) {
        // 等待 NavHost 完成初始化，确保 Navigation Graph 已绑定
        while (true) {
            val hasGraph = try {
                navController.currentDestination != null
            } catch (e: Exception) {
                false
            }
            if (hasGraph) break
            kotlinx.coroutines.delay(50)
        }

        for (extrasJson in MainActivity.pushExtrasChannel) {
            try {
                android.util.Log.d("PushNav", "Handling push extras: $extrasJson")
                val rootJson = org.json.JSONObject(extrasJson)
                val json = rootJson.optJSONObject("extras") ?: rootJson.optJSONObject("data") ?: rootJson
                
                val transferIdStr = json.optString("transferId")
                    .ifEmpty { json.optString("transfer_id") }
                    .ifEmpty { json.optString("businessId") }
                    .ifEmpty { json.optString("id") }
                    .ifEmpty { rootJson.optString("transferId") }
                    .ifEmpty { rootJson.optString("businessId") }
                
                val planId = json.optString("planId")
                    .ifEmpty { rootJson.optString("planId") }
                val action = json.optString("action")
                    .ifEmpty { rootJson.optString("action") }
                
                val currentSession = session ?: ApiClient.loadSession(appContext)?.also { session = it }
                if (currentSession == null) {
                    android.util.Log.w("PushNav", "No active session, skipping push navigation")
                    continue
                }
                
                val targetTransferId = transferIdStr.toIntOrNull() 
                    ?: json.optInt("transferId", 0).takeIf { it > 0 }
                    ?: rootJson.optInt("transferId", 0).takeIf { it > 0 }
                    ?: json.optInt("businessId", 0).takeIf { it > 0 }
                    ?: rootJson.optInt("businessId", 0).takeIf { it > 0 }
                
                if (targetTransferId != null) {
                    android.util.Log.d("PushNav", "Navigating to TransferDetail($targetTransferId)")
                    navController.navigate(Route.Transfers) {
                        launchSingleTop = true
                    }
                    navController.navigate(Route.TransferDetail(targetTransferId)) {
                        launchSingleTop = true
                    }
                } else if (planId.isNotEmpty() && action == "processing_completed") {
                    val parsedPlanId = planId.toIntOrNull() ?: 0
                    navController.navigate(Route.Processing) {
                        launchSingleTop = true
                    }
                    if (parsedPlanId > 0) {
                        navController.navigate(
                            Route.WorkflowOperation(
                                currentStep = "processing_completed",
                                action = action,
                                planId = parsedPlanId,
                            )
                        ) {
                            launchSingleTop = true
                        }
                    }
                }
            } catch (e: Exception) {
                android.util.Log.e("PushNav", "Failed to parse push extras", e)
            }
        }
    }

    val e6ImportsListState = rememberE6ImportsListState()
    val prescriptionsListState = rememberLazyListState()
    val processingListState = rememberLazyListState()
    val packagesListState = rememberLazyListState()
    val herbsListState = rememberHerbsListState()
    val profileScrollState = rememberScrollState()
    val inventoryListState = rememberLazyListState()
    val stocktakingListState = rememberLazyListState()
    val stocktakingDetailScrollState = rememberScrollState()
    val differencesListState = rememberLazyListState()
    val transfersListState = rememberLazyListState()
    val navBackStackEntry by navController.currentBackStackEntryAsState()
    val currentDestination = navBackStackEntry?.destination

    
    var showImportAlert by remember { mutableStateOf(false) }
    var importAlertMessage by remember { mutableStateOf("") }
    var importAlertSuccess by remember { mutableStateOf(false) }
    var pendingServerConfig by remember { mutableStateOf<android.net.Uri?>(null) }

    LaunchedEffect(Unit) {
        ServerConfigNotifier.serverConfigRequest.collect { uri ->
            pendingServerConfig = uri
            ServerConfigNotifier.consumeRequest()
        }
    }
    
    LaunchedEffect(Unit) {
        ServerConfigNotifier.importResult.collect { (success, message) ->
            importAlertSuccess = success
            importAlertMessage = message
            showImportAlert = true
            ServerConfigNotifier.consume()
        }
    }
    var loginError by remember { mutableStateOf<String?>(null) }
    var loginLoading by remember { mutableStateOf(false) }
    var stocktakingDetailRevision by remember { mutableStateOf(0) }
    val updatePreferences = remember(appContext) {
        appContext.getSharedPreferences("android_update_check", android.content.Context.MODE_PRIVATE)
    }
    val settingsPreferences = remember(appContext) {
        appContext.getSharedPreferences("app_settings", android.content.Context.MODE_PRIVATE)
    }
    var themeMode by remember(settingsPreferences) {
        mutableStateOf(settingsPreferences.getString("theme_mode", "system") ?: "system")
    }
    var pureBlackMode by remember(settingsPreferences) {
        mutableStateOf(settingsPreferences.getBoolean("pure_black_mode", false))
    }
    var themeAccentKey by remember(settingsPreferences) {
        mutableStateOf(settingsPreferences.getString("theme_accent_key", "blue") ?: "blue")
    }
    var customColorHex by remember(settingsPreferences) {
        mutableStateOf(settingsPreferences.getString("theme_custom_color", "#2563EB") ?: "#2563EB")
    }
    var textScale by remember(settingsPreferences) {
        mutableStateOf(settingsPreferences.getFloat("text_scale", 1.0f))
    }
    var hasAppUpdate by remember(updatePreferences) {
        mutableStateOf(
            updatePreferences.getString("cached_update", null)
                ?.let { value -> runCatching { JSONObject(value).optInt("versionCode", 0) }.getOrDefault(0) }
                ?.let { versionCode -> versionCode > BuildConfig.VERSION_CODE }
                ?: false,
        )
    }

    var showNotificationPermissionDialog by remember { mutableStateOf(false) }

    val notificationPermissionLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestPermission()
    ) { isGranted ->
        if (!isGranted) {
            showNotificationPermissionDialog = true
        }
    }

    LaunchedEffect(Unit) {
        val hasPrompted = settingsPreferences.getBoolean("has_prompted_notification_permission", false)
        if (!hasPrompted) {
            settingsPreferences.edit().putBoolean("has_prompted_notification_permission", true).apply()
            val isEnabled = NotificationManagerCompat.from(appContext).areNotificationsEnabled()
            if (!isEnabled) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    if (ContextCompat.checkSelfPermission(appContext, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                        notificationPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                    } else {
                        showNotificationPermissionDialog = true
                    }
                } else {
                    showNotificationPermissionDialog = true
                }
            }
        }
    }

    val scope = rememberCoroutineScope()

    DisposableEffect(appContext) {
        ApiClient.onUnauthorized = { expiredToken ->
            scope.launch {
                if (session?.token != expiredToken) return@launch
                ApiClient.clearSession(appContext)
                clearRetainedListValues()
                session = null
                navController.navigate(Route.Login) { popUpTo(navController.graph.id) { inclusive = true } }
                Toast.makeText(appContext, "登录已过期，请重新登录", Toast.LENGTH_SHORT).show()
            }
        }
        onDispose { ApiClient.onUnauthorized = null }
    }
    val performLogout: () -> Unit = {
        val tokenToRevoke = ApiClient.token ?: session?.token
        // 1. Immediately clear local session & navigate to Login (0ms instant response)
        ApiClient.clearSession(appContext)
        clearRetainedListValues()
        session = null
        navController.navigate(Route.Login) { popUpTo(navController.graph.id) { inclusive = true } }

        // 2. Unregister push tokens and notify server asynchronously in background
        CoroutineScope(Dispatchers.IO).launch {
            runCatching {
                TcmJPushReceiver.unregisterToken(appContext, tokenToRevoke)
                TcmFcmService.unregisterToken(appContext, tokenToRevoke)
                if (!tokenToRevoke.isNullOrBlank()) {
                    ApiClient.logout(tokenToRevoke)
                }
            }
        }
    }

    val refreshUserProfile: () -> Unit = {
        val currentToken = session?.token ?: ApiClient.token
        if (!currentToken.isNullOrBlank()) {
            scope.launch {
                runCatching {
                    val latestUser = withContext(Dispatchers.IO) { ApiClient.me() }
                    val updatedSession = AdminSession(currentToken, latestUser)
                    ApiClient.saveSession(appContext, updatedSession)
                    session = updatedSession
                }
            }
        }
    }

    LaunchedEffect(session?.token) {
        if (session != null) {
            refreshUserProfile()
        }
    }

    val lifecycleOwner = LocalLifecycleOwner.current
    DisposableEffect(lifecycleOwner, session?.token) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) {
                if (session != null) {
                    refreshUserProfile()
                }
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(observer)
        }
    }

    fun navigateTo(target: Route) {
        navController.navigate(target) {
            launchSingleTop = true
            if (target is Route.Inventory && currentDestination?.hasRoute<Route.Inventory>() == true) {
                popUpTo<Route.Inventory> { inclusive = true }
            }
        }
    }

    fun navigateBack(): Boolean {
        if (navController.previousBackStackEntry != null) {
            return navController.popBackStack()
        }
        return false
    }

    fun switchTab(target: Route) {
        navController.navigate(target) {
            popUpTo(navController.graph.findStartDestination().id) {
                saveState = true
            }
            launchSingleTop = true
            restoreState = true
        }
    }

    fun checkForAppUpdateIfDue() {
        val lastCheckedAt = updatePreferences.getLong("last_update_check_at", 0L)
        val due = lastCheckedAt <= 0L ||
            System.currentTimeMillis() - lastCheckedAt >= 24L * 60L * 60L * 1000L
        if (!due) return

        scope.launch {
            runCatching {
                withContext(Dispatchers.IO) {
                    val deviceId = DeviceUtils.getDeviceId(appContext)
                    ApiClient.androidAppVersion(
                        versionCode = BuildConfig.VERSION_CODE,
                        deviceId = deviceId,
                        context = appContext,
                    )
                }
            }.onSuccess { version ->
                updatePreferences.edit()
                    .putLong("last_update_check_at", System.currentTimeMillis())
                    .putString("cached_update", version.toString())
                    .apply()
                hasAppUpdate = version.optInt("versionCode", 0) > BuildConfig.VERSION_CODE
            }
        }
    }

    val activity = LocalContext.current as? ComponentActivity
    val focusManager = LocalFocusManager.current
    val keyboardController = LocalSoftwareKeyboardController.current
    var lastBackPressTime by remember { mutableStateOf(0L) }
    BackHandler(enabled = currentDestination?.hasRoute<Route.Login>() != true) {
        if (!navigateBack()) {
            val now = System.currentTimeMillis()
            if (now - lastBackPressTime < 2000L) {
                activity?.finish()
            } else {
                keyboardController?.hide()
                focusManager.clearFocus(force = true)
                lastBackPressTime = now
                Toast.makeText(appContext, "再按一次退出应用", Toast.LENGTH_SHORT).show()
            }
        }
    }

    val currentAccent = remember(themeAccentKey, customColorHex) {
        resolveThemeAccent(themeAccentKey, customColorHex)
    }

    val isSystemDark = isSystemInDarkTheme()
    val isDark = when (themeMode) {
        "dark" -> true
        "light" -> false
        else -> isSystemDark
    }

    val colorScheme = when {
        isDark && pureBlackMode -> tcmPureBlackColorScheme(currentAccent)
        isDark -> tcmDarkColorScheme(currentAccent)
        else -> tcmLightColorScheme(currentAccent)
    }

    val view = LocalView.current
    if (!view.isInEditMode) {
        SideEffect {
            val window = (view.context as? android.app.Activity)?.window
            if (window != null) {
                window.setBackgroundDrawable(ColorDrawable(colorScheme.surface.toArgb()))
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    @Suppress("DEPRECATION")
                    window.isNavigationBarContrastEnforced = false
                    @Suppress("DEPRECATION")
                    window.isStatusBarContrastEnforced = false
                }
                @Suppress("DEPRECATION")
                window.statusBarColor = android.graphics.Color.TRANSPARENT
                @Suppress("DEPRECATION")
                window.navigationBarColor = android.graphics.Color.TRANSPARENT

                val insetsController = WindowCompat.getInsetsController(window, view)
                insetsController.isAppearanceLightStatusBars = !isDark
                insetsController.isAppearanceLightNavigationBars = !isDark
            }
        }
    }

    val currentDensity = LocalDensity.current
    val customDensity = remember(currentDensity, textScale) {
        Density(
            density = currentDensity.density,
            fontScale = currentDensity.fontScale * textScale,
        )
    }

    CompositionLocalProvider(LocalDensity provides customDensity) {
        MaterialTheme(
            colorScheme = colorScheme,
            shapes = Shapes(
                small = RoundedCornerShape(6.dp),
                medium = FieldShape,
                large = CardShape,
            ),
        ) {
        Surface(modifier = Modifier.fillMaxSize(), color = PageBackground) {

        pendingServerConfig?.let { uri ->
            val displayUrl = ApiClient.extractServerUrl(uri) ?: uri.toString()
            AlertDialog(
                onDismissRequest = { pendingServerConfig = null },
                title = { Text("确认切换服务器") },
                text = {
                    Text(
                        if (session != null) {
                            "外部链接请求切换服务器。确认后会清除当前登录状态并要求重新登录。\n\n${displayUrl}"
                        } else {
                            "外部链接请求导入服务器地址，请确认地址可信。\n\n${displayUrl}"
                        }
                    )
                },
                confirmButton = {
                    TextButton(onClick = {
                        val target = pendingServerConfig ?: return@TextButton
                        pendingServerConfig = null
                        val wasLoggedIn = session != null
                        val oldToken = ApiClient.token ?: session?.token
                        if (wasLoggedIn) {
                            ApiClient.clearSession(appContext)
                            clearRetainedListValues()
                            session = null
                            navController.navigate(Route.Login) {
                                popUpTo(navController.graph.id) { inclusive = true }
                            }
                            CoroutineScope(Dispatchers.IO).launch {
                                runCatching {
                                    TcmJPushReceiver.unregisterToken(appContext, oldToken)
                                    TcmFcmService.unregisterToken(appContext, oldToken)
                                    if (!oldToken.isNullOrBlank()) {
                                        ApiClient.logout(oldToken)
                                    }
                                }
                            }
                        }
                        scope.launch {
                            val result = withContext(Dispatchers.IO) {
                                ApiClient.importServerConfig(appContext, target)
                            }
                            ServerConfigNotifier.notify(result.first, result.second)
                        }
                    }) { Text("确认") }
                },
                dismissButton = {
                    TextButton(onClick = { pendingServerConfig = null }) { Text("取消") }
                },
            )
        }
                        
        if (showImportAlert) {
            AlertDialog(
                onDismissRequest = { showImportAlert = false },
                title = { Text("服务器配置") },
                text = { Text(importAlertMessage) },
                confirmButton = {
                    TextButton(onClick = { showImportAlert = false }) {
                        Text("好的")
                    }
                }
            )
        }

        if (showNotificationPermissionDialog) {
            AlertDialog(
                onDismissRequest = { showNotificationPermissionDialog = false },
                icon = {
                    Icon(
                        imageVector = Icons.Default.Notifications,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.size(32.dp)
                    )
                },
                title = {
                    Text(
                        text = "开启通知权限提醒",
                        fontWeight = FontWeight.Bold
                    )
                },
                text = {
                    Text("为了能及时接收门店调拨申请、归还确认及库存预警等重要消息提醒，建议开启通知权限。")
                },
                confirmButton = {
                    Button(
                        onClick = {
                            showNotificationPermissionDialog = false
                            openNotificationSettings(appContext)
                        }
                    ) {
                        Text("去开启")
                    }
                },
                dismissButton = {
                    TextButton(onClick = { showNotificationPermissionDialog = false }) {
                        Text("稍后再说")
                    }
                }
            )
        }
        NavHost(
            navController = navController,
            startDestination = initialStart,
            modifier = Modifier.fillMaxSize(),
    enterTransition = { EnterTransition.None },
    exitTransition = { ExitTransition.None },
    popEnterTransition = { EnterTransition.None },
    popExitTransition = { ExitTransition.None }
) {
                composable<Route.Login> {
                    LoginScreen(loginLoading, loginError) { identifier, password ->
                        loginLoading = true
                        loginError = null
                        scope.launch {
                            runCatching {
                                withContext(Dispatchers.IO) { ApiClient.login(identifier, password) }
                            }.onSuccess { value ->
                                ApiClient.saveSession(appContext, value)
                                TcmFcmService.registerCurrentToken(appContext)
                                session = value
                                navController.navigate(Route.Inventory()) {
                                    popUpTo(navController.graph.id) { inclusive = true }
                                }
                            }.onFailure {
                                loginError = it.message ?: "登录失败"
                            }
                            loginLoading = false
                        }
                    }
                }

                composable<Route.Prescriptions> {
                    MainShell(it.toRoute<Route.Prescriptions>(), navController, ::switchTab, ::navigateTo, hasAppUpdate, lazyListState = prescriptionsListState, onScannedEquipmentInfo = { scannedEquipmentInfo = it }) {
                        PrescriptionsScreen(user = session?.user, onNavigate = ::navigateTo, listState = prescriptionsListState)
                    }
                }
                composable<Route.E6Imports> {
                    MainShell(it.toRoute<Route.E6Imports>(), navController, ::switchTab, ::navigateTo, hasAppUpdate, lazyListState = e6ImportsListState.lazyListState, onScannedEquipmentInfo = { scannedEquipmentInfo = it }) {
                        E6ImportsScreen(user = session?.user, onNavigate = ::navigateTo, listState = e6ImportsListState)
                    }
                }
                composable<Route.E6ImportDetail> { entry ->
                    val route = entry.toRoute<Route.E6ImportDetail>()
                    DetailShell("E6订单详情", onBack = { navigateBack() }) {
                        E6ImportDetailScreen(
                            id = route.id,
                            user = session?.user,
                            onConfirm = { item -> navigateTo(Route.E6ImportConfirm(RouteParams.put(item))) },
                            onPrescription = { prescriptionId -> navigateTo(Route.PrescriptionDetail(prescriptionId)) },
                        )
                    }
                }
                composable<Route.E6ImportConfirm> { entry ->
                    val route = entry.toRoute<Route.E6ImportConfirm>()
                    val initial = rememberRouteParam(entry, route.argId) { JSONObject() }
                    DetailShell("确认导入并生成加工计划", onBack = { navigateBack() }) {
                        E6ImportConfirmScreen(
                            initial = initial,
                            mergeIds = route.mergeIds,
                            onDone = {
                                e6ImportsListState.loaded = false
                                e6ImportsListState.items = null
                                invalidateRetainedList("prescriptions")
                                invalidateRetainedList("processing")
                                navigateBack()
                                // Wait, to pop E6ImportDetail we can pop up to it
                            },
                        )
                    }
                }
                composable<Route.Processing> {
                    MainShell(it.toRoute<Route.Processing>(), navController, ::switchTab, ::navigateTo, hasAppUpdate, lazyListState = processingListState, onScannedEquipmentInfo = { scannedEquipmentInfo = it }) {
                        ProcessingScreenV2(user = session?.user, onNavigate = ::navigateTo, listState = processingListState)
                    }
                }
                composable<Route.Packages> {
                    MainShell(it.toRoute<Route.Packages>(), navController, ::switchTab, ::navigateTo, hasAppUpdate, lazyListState = packagesListState, onScannedEquipmentInfo = { scannedEquipmentInfo = it }) {
                        PackagesScreen(user = session?.user, onNavigate = ::navigateTo, listState = packagesListState)
                    }
                }
                composable<Route.Herbs> {
                    MainShell(it.toRoute<Route.Herbs>(), navController, ::switchTab, ::navigateTo, hasAppUpdate, lazyListState = herbsListState.lazyListState, onScannedEquipmentInfo = { scannedEquipmentInfo = it }) {
                        HerbsScreen(user = session?.user, onNavigate = ::navigateTo, listState = herbsListState)
                    }
                }
                composable<Route.Profile> {
                    MainShell(it.toRoute<Route.Profile>(), navController, ::switchTab, ::navigateTo, hasAppUpdate, profileScrollState, onScannedEquipmentInfo = { scannedEquipmentInfo = it }) {
                        ProfileScreen(
                            user = session?.user,
                            onOpenDetails = { navigateTo(Route.ProfileDetail) },
                            onOpenSettings = { navigateTo(Route.Settings) },
                            onOpenAbout = { navigateTo(Route.About) },
                            onEntered = {
                                checkForAppUpdateIfDue()
                                refreshUserProfile()
                            },
                            hasAppUpdate = hasAppUpdate,
                            scrollState = profileScrollState,
                            onSessionUpdated = { updated ->
                                ApiClient.saveSession(appContext, updated)
                                session = updated
                            },
                        )
                    }
                }
                composable<Route.About> {
                    DetailShell("关于药房助手", onBack = { navigateBack() }) {
                        AboutScreen { hasAppUpdate = it }
                    }
                }
                composable<Route.ProfileDetail> {
                    LaunchedEffect(Unit) {
                        refreshUserProfile()
                    }
                    DetailShell("个人资料", onBack = { navigateBack() }) {
                        ProfileDetailScreen(
                            user = session?.user,
                            onLogout = performLogout,
                            onSessionUpdated = { updated ->
                                ApiClient.saveSession(appContext, updated)
                                session = updated
                            },
                        )
                    }
                }
                composable<Route.Settings> {
                    DetailShell("设置", onBack = { navigateBack() }) {
                        SettingsScreen(
                            onOpenThemeAppearance = { navigateTo(Route.ThemeAppearance) },
                            onOpenSecurityPrivacy = { navigateTo(Route.SecurityPrivacy) },
                            onOpenNotificationSettings = { navigateTo(Route.NotificationSettings) },
                            selectedTheme = themeMode,
                            themeAccentKey = themeAccentKey,
                            textScale = textScale,
                            onLogout = performLogout
                        )
                    }
                }
                composable<Route.NotificationSettings> {
                    DetailShell("通知和声音", onBack = { navigateBack() }) {
                        NotificationSettingsScreen()
                    }
                }
                composable<Route.SecurityPrivacy> {
                    DetailShell("安全与隐私", onBack = { navigateBack() }) {
                        SecurityPrivacyScreen()
                    }
                }
                composable<Route.ThemeAppearance> {
                    DetailShell("主题与外观", onBack = { navigateBack() }) {
                        ThemeAppearanceScreen(
                            selectedTheme = themeMode,
                            onThemeSelected = { mode ->
                                themeMode = mode
                                settingsPreferences.edit().putString("theme_mode", mode).apply()
                            },
                            pureBlackMode = pureBlackMode,
                            onPureBlackModeChanged = { enabled ->
                                pureBlackMode = enabled
                                settingsPreferences.edit().putBoolean("pure_black_mode", enabled).apply()
                            },
                            themeAccentKey = themeAccentKey,
                            customColorHex = customColorHex,
                            onThemeAccentSelected = { key ->
                                themeAccentKey = key
                                settingsPreferences.edit().putString("theme_accent_key", key).apply()
                            },
                            onCustomColorChanged = { hex ->
                                customColorHex = hex
                                themeAccentKey = "custom"
                                settingsPreferences.edit()
                                    .putString("theme_custom_color", hex)
                                    .putString("theme_accent_key", "custom")
                                    .apply()
                            },
                            textScale = textScale,
                            onTextScaleChanged = { scale ->
                                textScale = scale
                                settingsPreferences.edit().putFloat("text_scale", scale).apply()
                            },
                        )
                    }
                }

                composable<Route.Inventory> { entry ->
                    val route = entry.toRoute<Route.Inventory>()
                    MainShell(route, navController, ::switchTab, ::navigateTo, hasAppUpdate, lazyListState = inventoryListState, onScannedEquipmentInfo = { scannedEquipmentInfo = it }) {
                        InventoryScreen(
                            user = session?.user,
                            initialQuery = route.initialQuery,
                            scanRequestId = route.scanRequestId,
                            listState = inventoryListState,
                        )
                    }
                }
                composable<Route.PrescriptionDetail> { entry ->
                    val route = entry.toRoute<Route.PrescriptionDetail>()
                    DetailShell("处方详情", onBack = { navigateBack() }) {
                        PrescriptionDetailScreen(
                            id = route.id,
                            user = session?.user,
                            onNavigate = ::navigateTo,
                        )
                    }
                }
                composable<Route.PrescriptionEdit> { entry ->
                    val route = entry.toRoute<Route.PrescriptionEdit>()
                    val initial = rememberRouteParam(entry, route.argId) { JSONObject() }
                    DetailShell(
                        if (initial.has("id")) "编辑处方" else "新建处方",
                        onBack = { navigateBack() },
                    ) {
                        PrescriptionFormScreen(
                            initial = initial,
                            user = session?.user,
                            onSaved = {
                                invalidateRetainedList("prescriptions")
                                navigateBack()
                            },
                        )
                    }
                }
                composable<Route.ProcessingPlanForm> { entry ->
                    val route = entry.toRoute<Route.ProcessingPlanForm>()
                    val initial = rememberRouteParam(entry, route.argId) { JSONObject() }
                    DetailShell(
                        if (initial.has("id")) "编辑加工计划" else "新建加工计划",
                        onBack = { navigateBack() },
                    ) {
                        ProcessingPlanFormScreen(
                            initial = initial,
                            onSaved = {
                                invalidateRetainedList("processing")
                                invalidateRetainedList("prescriptions")
                                navigateBack()
                            },
                        )
                    }
                }
                composable<Route.WorkflowOperation> { entry ->
                    val route = entry.toRoute<Route.WorkflowOperation>()
                    val cachedPlan = if (route.argId.isNotBlank()) {
                        rememberRouteParam<JSONObject?>(entry, route.argId) { null }
                    } else null
                    val plan = cachedPlan ?: route.planId.takeIf { it > 0 }?.let { JSONObject().put("id", it) }
                    if (plan == null) {
                        LaunchedEffect(Unit) { navigateBack() }
                    } else {
                        DetailShell("工序详情", onBack = { navigateBack() }) {
                            WorkflowOperationScreen(
                                plan = plan,
                                onNavigatePrescription = { prescriptionId -> navigateTo(Route.PrescriptionDetail(prescriptionId)) },
                                onPlanStatusChanged = {
                                    invalidateRetainedList("processing")
                                },
                                onNavigatePlan = { targetPlan -> navigateTo(Route.WorkflowOperation(RouteParams.put(targetPlan), "", "open")) },
                            )
                        }
                    }
                }
                composable<Route.PackageDetail> { entry ->
                    val route = entry.toRoute<Route.PackageDetail>()
                    val item = rememberRouteParam<PackageItem?>(entry, route.argId) { null }
                    if (item == null) {
                        LaunchedEffect(Unit) { navigateBack() }
                    } else {
                        DetailShell("包裹详情", onBack = { navigateBack() }) {
                            PackageDetailPage(
                                pkg = item,
                                showStore = session?.user?.optInt("role", -1) == 0,
                                onNavigate = ::navigateTo,
                                onBack = { navigateBack() },
                            )
                        }
                    }
                }
                composable<Route.PackageForm> { entry ->
                    val route = entry.toRoute<Route.PackageForm>()
                    val initial = rememberRouteParam<PackageItem?>(entry, route.argId) { null }
                    DetailShell(
                        if (initial != null) "编辑包裹" else "创建包裹",
                        onBack = { navigateBack() },
                    ) {
                        PackageFormScreen(initial = initial, onSaved = {
                            invalidateRetainedList("packages")
                            navigateBack()
                        })
                    }
                }
                composable<Route.PackageVerify> { entry ->
                    val route = entry.toRoute<Route.PackageVerify>()
                    DetailShell("取货码核销", onBack = { navigateBack() }) {
                        PackageVerifyScreen(initialCode = route.initialCode, onVerified = {
                            invalidateRetainedList("packages")
                            invalidateRetainedList("processing")
                            navigateBack()
                        })
                    }
                }
                composable<Route.HerbLocationAssign> { entry ->
                    val route = entry.toRoute<Route.HerbLocationAssign>()
                    val location = rememberRouteParam(entry, route.argId) { JSONObject() }
                    DetailShell("配置货位", onBack = { navigateBack() }) {
                        HerbLocationAssignScreen(
                            location = location,
                            storeId = route.storeId,
                            onSaved = {
                                herbsListState.invalidate()
                                navigateBack()
                            },
                        )
                    }
                }
                composable<Route.Stocktaking> {
                    DetailShell("商品盘点", onBack = { navigateBack() }, lazyListState = stocktakingListState, showStoreSwitcher = true) {
                        StocktakingScreen(user = session?.user, onNavigate = ::navigateTo, listState = stocktakingListState)
                    }
                }
                composable<Route.StocktakingDetail> { entry ->
                    val route = entry.toRoute<Route.StocktakingDetail>()
                    DetailShell("盘点单明细", onBack = { navigateBack() }, scrollState = stocktakingDetailScrollState) {
                        StocktakingDetailScreen(
                            checkId = route.checkId,
                            user = session?.user,
                            scrollState = stocktakingDetailScrollState,
                            refreshKey = stocktakingDetailRevision,
                        )
                    }
                }
                composable<Route.Differences> {
                    DetailShell("库存差异", onBack = { navigateBack() }, lazyListState = differencesListState, showStoreSwitcher = true) {
                        DifferencesScreen(user = session?.user, listState = differencesListState)
                    }
                }
                composable<Route.Transfers> {
                    DetailShell("门店调拨", onBack = { navigateBack() }, lazyListState = transfersListState, showStoreSwitcher = true) {
                        TransfersScreen(user = session?.user, onNavigate = ::navigateTo, listState = transfersListState)
                    }
                }
                composable<Route.TransferDetail> { entry ->
                    val route = entry.toRoute<Route.TransferDetail>()
                    DetailShell("调拨详情", onBack = { navigateBack() }) {
                        TransferDetailScreen(id = route.id, onBack = { navigateBack() })
                    }
                }
            }
        }
    }
}

    scannedEquipmentInfo?.let { equip ->
        val equipName = equip.optString("name", "设备")
        val equipType = equip.optString("typeName", "")
        val equipNo = equip.optString("equipmentNo", "")
        val statusInt = equip.optInt("status", 1)
        val currentUsage = equip.optJSONObject("currentUsage")
        val statusText = when {
            currentUsage != null -> "使用中"
            statusInt == 1 -> "正常空闲"
            statusInt == 2 -> "维护中"
            statusInt == 0 -> "已停用"
            else -> "空闲"
        }

        AlertDialog(
            onDismissRequest = { scannedEquipmentInfo = null },
            title = { Text(equipName, fontWeight = FontWeight.Bold) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    if (equipType.isNotBlank()) {
                        Text("设备类型：$equipType", fontSize = 14.sp, color = Ink)
                    }
                    if (equipNo.isNotBlank()) {
                        Text("设备编号：$equipNo", fontSize = 14.sp, color = Ink)
                    }
                    Text("当前状态：$statusText", fontSize = 14.sp, color = Ink)
                    Text("该设备当前无正在运行的加工任务，可在加工管理中分配使用。", fontSize = 13.sp, color = Muted)
                }
            },
            confirmButton = {
                Button(
                    onClick = {
                        scannedEquipmentInfo = null
                        switchTab(Route.Processing)
                    },
                    colors = ButtonDefaults.buttonColors(containerColor = Primary),
                ) {
                    Text("前往加工管理")
                }
            },
            dismissButton = {
                OutlinedButton(onClick = { scannedEquipmentInfo = null }) {
                    Text("关闭")
                }
            },
        )
    }

    LaunchedEffect(Unit) {
        withContext(Dispatchers.IO) {
            CacheManager.cleanObsoleteApksAndPatches(appContext)
        }
    }

    LaunchedEffect(session) {
        val currentSession = session
        if (currentSession != null) {
            checkForAppUpdateIfDue()
            val isSuperAdmin = currentSession.user.optInt("role", -1) == 0
            StoreScope.loadStores(appContext, isSuperAdmin)
        } else {
            StoreScope.clear(appContext)
        }
    }
}

@Composable
private fun LoginScreen(loading: Boolean, error: String?, onLogin: (String, String) -> Unit) {
    val context = LocalContext.current
    val baseUrl by ApiClient.baseUrlFlow.collectAsState()
    var configInput by remember { mutableStateOf("") }
    var showConfigDialog by remember { mutableStateOf(false) }

    val scannerLauncher = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        val value = result.data?.getStringExtra(ScannerActivity.SCAN_RESULT)?.trim().orEmpty()
        if (result.resultCode == android.app.Activity.RESULT_OK && value.isNotBlank()) {
            val uri = android.net.Uri.parse(value)
            val importResult = ApiClient.importServerConfig(context, uri)
            Toast.makeText(context, importResult.second, Toast.LENGTH_LONG).show()
            if (importResult.first) {
                configInput = ApiClient.currentBaseUrl
            }
        }
    }

    var identifier by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var webUrlToShow by remember { mutableStateOf<String?>(null) }

    if (showConfigDialog) {
        androidx.compose.material3.AlertDialog(
            onDismissRequest = { showConfigDialog = false },
            title = { Text("配置服务器地址", fontSize = 18.sp, fontWeight = FontWeight.Bold) },
            text = {
                Column {
                    Text("您可以手动输入服务器地址，或者点击右侧扫码按钮扫描二维码进行配置。", fontSize = 13.sp, color = Muted, modifier = Modifier.padding(bottom = 12.dp))
                    OutlinedTextField(
                        value = configInput,
                        onValueChange = { configInput = it },
                        placeholder = { Text("如: https://api.yourdomain.com") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                        trailingIcon = {
                            androidx.compose.material3.IconButton(onClick = {
                                showConfigDialog = false
                                scannerLauncher.launch(Intent(context, ScannerActivity::class.java))
                            }) {
                                Icon(Icons.Default.QrCodeScanner, contentDescription = "Scan config", tint = Primary)
                            }
                        }
                    )
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    if (configInput.isNotBlank()) {
                        val result = ApiClient.importServerConfig(context, android.net.Uri.parse(configInput))
                        Toast.makeText(context, result.second, Toast.LENGTH_SHORT).show()
                        if (result.first) {
                            showConfigDialog = false
                        }
                    }
                }) {
                    Text("保存", fontWeight = FontWeight.Bold)
                }
            },
            dismissButton = {
                TextButton(onClick = { showConfigDialog = false }) {
                    Text("取消", color = Muted)
                }
            }
        )
    }

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .statusBarsPadding()
            .navigationBarsPadding(),
    ) {
        val minHeight = maxHeight
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = minHeight)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 24.dp, vertical = 16.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.SpaceBetween,
        ) {
            Column(
                modifier = Modifier.fillMaxWidth(),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Spacer(Modifier.height(16.dp))

                Surface(
                    modifier = Modifier.size(60.dp),
                    shape = RoundedCornerShape(16.dp),
                    color = Primary,
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Icon(
                            Icons.AutoMirrored.Filled.Assignment,
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.onPrimary,
                            modifier = Modifier.size(32.dp),
                        )
                    }
                }

                Spacer(Modifier.height(12.dp))

                Text(
                    text = "药房助手 管理端",
                    fontSize = 22.sp,
                    fontWeight = FontWeight.Bold,
                    color = Ink,
                )
                Spacer(Modifier.height(4.dp))
                Text(
                    text = "中药代加工与药房工作台管理系统",
                    fontSize = 13.sp,
                    color = Muted,
                )

                Spacer(Modifier.height(24.dp))

                Card(
                    modifier = Modifier.fillMaxWidth(),
                    shape = CardShape,
                    colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
                    border = androidx.compose.foundation.BorderStroke(0.5.dp, Border),
                ) {
                    Column(Modifier.padding(20.dp)) {
                        OutlinedTextField(
                            value = identifier,
                            onValueChange = { identifier = it },
                            label = { Text("用户名 / 手机号") },
                            leadingIcon = { Icon(Icons.Default.Person, contentDescription = null, tint = Muted) },
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth(),
                            shape = FieldShape,
                        )

                        Spacer(Modifier.height(14.dp))

                        OutlinedTextField(
                            value = password,
                            onValueChange = { password = it },
                            label = { Text("登录密码") },
                            leadingIcon = { Icon(Icons.Default.Lock, contentDescription = null, tint = Muted) },
                            visualTransformation = PasswordVisualTransformation(),
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                            singleLine = true,
                            modifier = Modifier.fillMaxWidth(),
                            shape = FieldShape,
                        )

                        if (error != null) {
                            Spacer(Modifier.height(10.dp))
                            Text(
                                text = error,
                                color = Danger,
                                fontSize = 13.sp,
                            )
                        }

                        Spacer(Modifier.height(20.dp))

                        Button(
                            onClick = { onLogin(identifier.trim(), password) },
                            enabled = identifier.isNotBlank() && password.isNotBlank() && !loading,
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(46.dp),
                            shape = FieldShape,
                            colors = ButtonDefaults.buttonColors(containerColor = Primary),
                        ) {
                            Text(
                                text = if (loading) "正在登录..." else "登 录",
                                fontSize = 15.sp,
                                fontWeight = FontWeight.Bold,
                            )
                        }
                    }
                }

                Spacer(Modifier.height(20.dp))

                // 服务器配置快速入口
                Card(
                    modifier = Modifier.fillMaxWidth().clickable {
                        configInput = baseUrl
                        showConfigDialog = true
                    },
                    shape = CardShape,
                    colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
                    border = androidx.compose.foundation.BorderStroke(0.5.dp, Border),
                ) {
                    Row(
                        modifier = Modifier.padding(16.dp).fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Icon(Icons.Default.Settings, contentDescription = null, tint = Primary, modifier = Modifier.size(16.dp))
                                Spacer(Modifier.width(6.dp))
                                Text("服务器配置", fontSize = 14.sp, fontWeight = FontWeight.Bold, color = Ink)
                            }
                            Spacer(Modifier.height(4.dp))
                            Text(baseUrl, fontSize = 12.sp, color = Muted, maxLines = 1)
                        }
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            androidx.compose.material3.IconButton(
                                onClick = {
                                    scannerLauncher.launch(Intent(context, ScannerActivity::class.java))
                                },
                                modifier = Modifier.size(36.dp)
                            ) {
                                Icon(
                                    Icons.Default.QrCodeScanner,
                                    contentDescription = "扫码配置服务器",
                                    tint = Primary,
                                    modifier = Modifier.size(20.dp)
                                )
                            }
                            Spacer(Modifier.width(4.dp))
                            Icon(
                                Icons.Default.Edit,
                                contentDescription = "Edit config",
                                tint = Muted,
                                modifier = Modifier.size(18.dp)
                            )
                        }
                    }
                }
            }

            // 底部协议与版权
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 24.dp, bottom = 4.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(3.dp),
            ) {
                Row(
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        "《隐私政策》",
                        color = Primary,
                        fontSize = 12.sp,
                        modifier = Modifier
                            .clickable { webUrlToShow = "privacy_policy" }
                            .padding(horizontal = 4.dp, vertical = 2.dp)
                    )
                    Text(
                        "·",
                        color = Muted,
                        fontSize = 12.sp,
                        modifier = Modifier.padding(horizontal = 2.dp)
                    )
                    Text(
                        "《用户协议》",
                        color = Primary,
                        fontSize = 12.sp,
                        modifier = Modifier
                            .clickable { webUrlToShow = "user_agreement" }
                            .padding(horizontal = 4.dp, vertical = 2.dp)
                    )
                }

                Text(
                    text = "沪ICP备2026040883号-2A",
                    color = Muted,
                    fontSize = 11.5.sp,
                    modifier = Modifier
                        .clickable {
                            runCatching {
                                val intent = Intent(Intent.ACTION_VIEW, Uri.parse("https://beian.miit.gov.cn/")).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                context.startActivity(intent)
                            }
                        }
                        .padding(vertical = 1.dp)
                )

                Text(
                    text = "上海光影韵律科技有限公司 版权所有",
                    color = Muted.copy(alpha = 0.7f),
                    fontSize = 11.sp,
                )
            }
        }
    }

    LegalDocViewerDialog(docType = webUrlToShow, onDismiss = { webUrlToShow = null })
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun MainShell(
    @Suppress("UNUSED_PARAMETER") current: Route,
    navController: NavController,
    onSwitchTab: (Route) -> Unit,
    onNavigate: (Route) -> Unit,
    showUpdateBadge: Boolean,
    scrollState: ScrollState? = null,
    lazyListState: LazyListState? = null,
    onScannedEquipmentInfo: (JSONObject) -> Unit = {},
    content: @Composable () -> Unit,
) {
    // Always derive the active route from the NavController's live backstack so that
    // both the Drawer and BottomNav stay in sync regardless of which screen called us.
    val navBackStack by navController.currentBackStackEntryAsState()
    val dest = navBackStack?.destination
    val drawerState = rememberDrawerState(initialValue = DrawerValue.Closed)
    
    // Fix: Prevent the drawer from staying open when we navigate back to this screen
    // after having previously navigated away from it via a drawer menu click.
    LaunchedEffect(Unit) {
        if (drawerState.isOpen) {
            drawerState.snapTo(DrawerValue.Closed)
        }
    }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val drawerWidth = 280.dp
    var scanResolving by remember { mutableStateOf(false) }

    val scannerLauncher = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        val value = result.data?.getStringExtra(ScannerActivity.SCAN_RESULT)?.trim().orEmpty()
        if (result.resultCode == android.app.Activity.RESULT_OK && value.isNotBlank()) {
            scope.launch {
                scanResolving = true
                try {
                    when {
                        // 0. 服务器配置扫描 (tcmadmin://config?server=... 或 http://.../app-config?server=...)
                        value.contains("server=") && (value.startsWith("tcmadmin://") || value.startsWith("tcm://") || value.contains("/app-config")) -> {
                            val uri = android.net.Uri.parse(value)
                            val importResult = withContext(Dispatchers.IO) { ApiClient.importServerConfig(context, uri) }
                            Toast.makeText(context, importResult.second, Toast.LENGTH_LONG).show()
                        }
                        // 1. 取货码核销 (TCM:PICKUP:1:...)
                        value.startsWith("TCM:PICKUP:1:") -> {
                            onNavigate(Route.PackageVerify(value))
                        }
                        // 2. 加工计划二维码 (TCM:PLAN:1:...)
                        value.startsWith("TCM:PLAN:1:") -> {
                            val plan = withContext(Dispatchers.IO) { ApiClient.processingPlanByScan(value) }
                            if (plan != null) {
                                onNavigate(Route.WorkflowOperation(RouteParams.put(plan), "", "open"))
                                Toast.makeText(context, "已打开加工计划：${plan.optString("planCode", value)}", Toast.LENGTH_SHORT).show()
                            } else {
                                Toast.makeText(context, "未找到对应加工计划", Toast.LENGTH_SHORT).show()
                            }
                        }
                        // 3. 设备二维码 (TCM:EQUIPMENT:1:...)
                        value.startsWith("TCM:EQUIPMENT:1:") -> {
                            val equip = withContext(Dispatchers.IO) { ApiClient.processingEquipmentByScan(value) }
                            if (equip != null) {
                                val currentUsage = equip.optJSONObject("currentUsage")
                                val occupyingPlan = currentUsage?.optJSONObject("processingPlan")
                                val planCode = occupyingPlan?.optString("planCode").orEmpty()
                                val planId = occupyingPlan?.optInt("id", 0) ?: 0
                                if (planCode.isNotBlank() || planId > 0) {
                                    val fullPlan = withContext(Dispatchers.IO) {
                                        if (planCode.isNotBlank()) ApiClient.processingPlanByScan(planCode)
                                        else ApiClient.processingWorkflow(planId)
                                    } ?: occupyingPlan
                                    if (fullPlan != null) {
                                        onNavigate(Route.WorkflowOperation(RouteParams.put(fullPlan), "", "open"))
                                        Toast.makeText(context, "已定位到设备【${equip.optString("name")}】当前加工计划", Toast.LENGTH_SHORT).show()
                                    } else {
                                        onSwitchTab(Route.Processing)
                                        onScannedEquipmentInfo(equip)
                                    }
                                } else {
                                    onSwitchTab(Route.Processing)
                                    onScannedEquipmentInfo(equip)
                                }
                            } else {
                                Toast.makeText(context, "未找到对应设备信息", Toast.LENGTH_SHORT).show()
                            }
                        }
                        // 4. 其余所有扫码（商品条形码、SKU、药材条码等） -> 默认进入商品库存查询
                        else -> {
                            onNavigate(Route.Inventory(value, System.nanoTime()))
                        }
                    }
                } catch (e: Exception) {
                    Toast.makeText(context, e.message ?: "扫码识别失败", Toast.LENGTH_SHORT).show()
                } finally {
                    scanResolving = false
                }
            }
        }
    }

    ModalNavigationDrawer(
        drawerState = drawerState,
        drawerContent = {
            ModalDrawerSheet(
                modifier = Modifier.fillMaxHeight().width(drawerWidth),
                drawerContainerColor = MaterialTheme.colorScheme.surface,
            ) {
                Spacer(Modifier.height(18.dp))
                Row(
                    modifier = Modifier.padding(horizontal = 18.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Surface(
                        modifier = Modifier.size(38.dp),
                        shape = RoundedCornerShape(10.dp),
                        color = Primary,
                    ) {
                        Box(contentAlignment = Alignment.Center) {
                            Icon(Icons.AutoMirrored.Filled.Assignment, contentDescription = null, tint = MaterialTheme.colorScheme.onPrimary, modifier = Modifier.size(20.dp))
                        }
                    }
                    Spacer(Modifier.width(12.dp))
                    Column {
                        Text("药房助手", fontWeight = FontWeight.Bold, fontSize = 17.sp, color = Ink)
                        Text("中药房移动工作台", color = Muted, fontSize = 12.sp)
                    }
                }
                Spacer(Modifier.height(12.dp))
                HorizontalDivider(Modifier.padding(horizontal = 16.dp), color = CardBorderColor)
                Spacer(Modifier.height(8.dp))

                DrawerItem("库存查询", dest?.hasRoute<Route.Inventory>() == true, Icons.Default.Inventory) {
                    onSwitchTab(Route.Inventory())
                    scope.launch { drawerState.close() }
                }
                DrawerItem("处方管理", dest?.hasRoute<Route.Prescriptions>() == true, Icons.AutoMirrored.Filled.Assignment) {
                    onSwitchTab(Route.Prescriptions)
                    scope.launch { drawerState.close() }
                }
                DrawerItem("E6诊所处方导入", dest?.hasRoute<Route.E6Imports>() == true, Icons.Default.CloudDownload) {
                    onSwitchTab(Route.E6Imports)
                    scope.launch { drawerState.close() }
                }
                DrawerItem("加工管理", dest?.hasRoute<Route.Processing>() == true, Icons.Default.Sync) {
                    onSwitchTab(Route.Processing)
                    scope.launch { drawerState.close() }
                }
                DrawerItem("包裹管理", dest?.hasRoute<Route.Packages>() == true, Icons.Default.AssignmentTurnedIn) {
                    onSwitchTab(Route.Packages)
                    scope.launch { drawerState.close() }
                }
                DrawerItem("斗谱管理", dest?.hasRoute<Route.Herbs>() == true, Icons.Default.GridView) {
                    onSwitchTab(Route.Herbs)
                    scope.launch { drawerState.close() }
                }
                HorizontalDivider(Modifier.padding(vertical = 6.dp, horizontal = 16.dp), color = CardBorderColor)
                DrawerItem("商品盘点", dest?.hasRoute<Route.Stocktaking>() == true, Icons.AutoMirrored.Filled.CompareArrows) {
                    onNavigate(Route.Stocktaking)
                    scope.launch { drawerState.close() }
                }
                DrawerItem("库存差异", dest?.hasRoute<Route.Differences>() == true, Icons.Default.Tune) {
                    onNavigate(Route.Differences)
                    scope.launch { drawerState.close() }
                }
                DrawerItem("门店调拨", dest?.hasRoute<Route.Transfers>() == true, Icons.Default.SwapHoriz) {
                    onNavigate(Route.Transfers)
                    scope.launch { drawerState.close() }
                }
                HorizontalDivider(Modifier.padding(vertical = 6.dp, horizontal = 16.dp), color = CardBorderColor)
                DrawerItem("我的", dest?.hasRoute<Route.Profile>() == true, Icons.Default.AccountCircle) {
                    onSwitchTab(Route.Profile)
                    scope.launch { drawerState.close() }
                }
                DrawerItem("检查新版本（${BuildConfig.VERSION_NAME}）", dest?.hasRoute<Route.About>() == true, Icons.Default.SystemUpdate, showBadge = showUpdateBadge) {
                    onNavigate(Route.About)
                    scope.launch { drawerState.close() }
                }
            }
        },
    ) {
        Scaffold(
            topBar = {
                val topBarTitle = when {
                    dest?.hasRoute<Route.Inventory>() == true -> "库存查询"
                    dest?.hasRoute<Route.Herbs>() == true -> "斗谱管理"
                    dest?.hasRoute<Route.Processing>() == true -> "加工管理"
                    dest?.hasRoute<Route.Packages>() == true -> "包裹管理"
                    dest?.hasRoute<Route.Profile>() == true -> "我的"
                    dest?.hasRoute<Route.Prescriptions>() == true -> "处方管理"
                    dest?.hasRoute<Route.E6Imports>() == true -> "E6诊所处方导入"
                    else -> when (current) {
                        is Route.Inventory -> "库存查询"
                        is Route.Herbs -> "斗谱管理"
                        is Route.Processing -> "加工管理"
                        is Route.Packages -> "包裹管理"
                        is Route.Profile -> "我的"
                        is Route.Prescriptions -> "处方管理"
                        is Route.E6Imports -> "E6诊所处方导入"
                        else -> "药房助手"
                    }
                }
                AppTopBar(
                    title = topBarTitle,
                    onMenu = { scope.launch { drawerState.open() } },
                    onScan = {
                        scannerLauncher.launch(
                            Intent(context, ScannerActivity::class.java)
                        )
                    },
                )
            },
            bottomBar = {
                BottomNav(
                    dest = dest,
                    onSwitchTab = onSwitchTab,
                    onReselect = {
                        scope.launch {
                            scrollState?.animateScrollTo(0)
                            lazyListState?.animateScrollToItem(0)
                        }
                    },
                )
            },
            containerColor = PageBackground,
        ) { padding ->
            Box(Modifier.fillMaxSize().padding(padding).dismissKeyboardOnTap()) {
                content()
                ScrollToTopButton(
                    scrollState = scrollState,
                    lazyListState = lazyListState,
                    modifier = Modifier.align(Alignment.BottomEnd).windowInsetsPadding(androidx.compose.foundation.layout.WindowInsets.navigationBars).padding(16.dp),
                )
            }
        }
    }

    if (scanResolving) {
        Dialog(onDismissRequest = { /* keep open while resolving */ }) {
            Surface(
                shape = RoundedCornerShape(12.dp),
                color = MaterialTheme.colorScheme.surface,
                tonalElevation = 6.dp,
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 24.dp, vertical = 20.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(16.dp),
                ) {
                    CircularProgressIndicator(modifier = Modifier.size(28.dp), color = Primary, strokeWidth = 3.dp)
                    Text("正在识别条码...", fontSize = 15.sp, color = Ink)
                }
            }
        }
    }
}

@Composable
private fun DrawerItem(
    label: String,
    selected: Boolean,
    icon: androidx.compose.ui.graphics.vector.ImageVector? = null,
    showBadge: Boolean = false,
    onClick: () -> Unit,
) {
    NavigationDrawerItem(
        label = {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(label, fontSize = 14.sp, fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal)
                if (showBadge) {
                    Spacer(Modifier.width(6.dp))
                    Surface(Modifier.size(8.dp), shape = CircleShape, color = Danger) {}
                }
            }
        },
        icon = if (icon != null) { { Icon(icon, contentDescription = null, modifier = Modifier.size(20.dp)) } } else null,
        selected = selected,
        onClick = onClick,
        shape = RoundedCornerShape(8.dp),
        modifier = Modifier.padding(horizontal = 10.dp, vertical = 2.dp).height(44.dp),
        colors = NavigationDrawerItemDefaults.colors(
            selectedContainerColor = PrimarySoft,
            selectedTextColor = PrimaryDark,
            selectedIconColor = Primary,
            unselectedTextColor = Ink,
            unselectedIconColor = Muted,
        ),
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun DetailShell(
    title: String,
    onBack: () -> Unit,
    scrollState: ScrollState? = null,
    lazyListState: LazyListState? = null,
    showStoreSwitcher: Boolean = false,
    content: @Composable () -> Unit,
) {
    Scaffold(
        topBar = {
            Column {
                TopAppBar(
                    title = {
                        Text(
                            text = title,
                            fontWeight = FontWeight.Bold,
                            fontSize = 18.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    },
                    navigationIcon = {
                        IconButton(onClick = onBack) {
                            Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "返回")
                        }
                    },
                    actions = {
                        if (showStoreSwitcher) {
                            StoreSwitcherActionButton(modifier = Modifier.padding(end = 10.dp))
                        }
                    },
                    colors = TopAppBarDefaults.topAppBarColors(
                        containerColor = MaterialTheme.colorScheme.surface,
                        scrolledContainerColor = MaterialTheme.colorScheme.surface,
                    ),
                )
                HorizontalDivider(color = CardBorderColor, thickness = 0.5.dp)
            }
        },
        containerColor = PageBackground,
        contentWindowInsets = WindowInsets(0, 0, 0, 0),
    ) { padding ->
        Box(Modifier.fillMaxSize().padding(top = padding.calculateTopPadding()).dismissKeyboardOnTap()) {
            content()
            ScrollToTopButton(
                scrollState = scrollState,
                lazyListState = lazyListState,
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .windowInsetsPadding(WindowInsets.navigationBars)
                    .padding(16.dp),
            )
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun AppTopBar(title: String, onMenu: () -> Unit, onScan: () -> Unit) {
    Column {
        TopAppBar(
            title = {
                Text(
                    text = title,
                    fontWeight = FontWeight.Bold,
                    fontSize = 18.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            },
            navigationIcon = {
                IconButton(onClick = onMenu) {
                    Icon(Icons.Default.Menu, contentDescription = "打开菜单")
                }
            },
            actions = {
                StoreSwitcherActionButton(modifier = Modifier.padding(end = 2.dp))
                IconButton(onClick = onScan) {
                    Icon(Icons.Default.QrCodeScanner, contentDescription = "扫码", tint = Primary)
                }
            },
            colors = TopAppBarDefaults.topAppBarColors(
                containerColor = MaterialTheme.colorScheme.surface,
                scrolledContainerColor = MaterialTheme.colorScheme.surface,
            ),
        )
        HorizontalDivider(color = CardBorderColor, thickness = 0.5.dp)
    }
}

@Composable
private fun StoreSwitcherActionButton(modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val stores by StoreScope.stores.collectAsStateWithLifecycle()
    val selectedStoreId by StoreScope.selectedStoreId.collectAsStateWithLifecycle()
    var menuExpanded by remember { mutableStateOf(false) }

    if (stores.isEmpty()) return
    val canDropdown = stores.size > 1
    val activeStoreName = StoreScope.storeName(selectedStoreId, stores)

    Box(modifier = modifier) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier
                .clip(RoundedCornerShape(14.dp))
                .background(PrimarySoft)
                .then(
                    if (canDropdown) Modifier.clickable { menuExpanded = true } else Modifier
                )
                .padding(horizontal = 9.dp, vertical = 5.dp),
        ) {
            Icon(
                Icons.Default.Storefront,
                contentDescription = null,
                tint = Primary,
                modifier = Modifier.size(13.dp),
            )
            Spacer(Modifier.width(4.dp))
            Text(
                text = activeStoreName,
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                color = Primary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.widthIn(max = 104.dp),
            )
            if (canDropdown) {
                Spacer(Modifier.width(2.dp))
                Icon(
                    Icons.Default.ArrowDropDown,
                    contentDescription = "切换门店",
                    tint = Primary,
                    modifier = Modifier.size(16.dp),
                )
            }
        }

        if (canDropdown) {
            DropdownMenu(
                expanded = menuExpanded,
                onDismissRequest = { menuExpanded = false },
            ) {
                DropdownMenuItem(
                    text = {
                        Text(
                            text = "全部门店",
                            fontWeight = if (selectedStoreId == null) FontWeight.SemiBold else FontWeight.Normal,
                            color = if (selectedStoreId == null) Primary else Ink,
                        )
                    },
                    trailingIcon = if (selectedStoreId == null) {
                        { Icon(Icons.Default.Check, contentDescription = null, tint = Primary, modifier = Modifier.size(18.dp)) }
                    } else null,
                    onClick = {
                        menuExpanded = false
                        StoreScope.selectStore(context, null)
                    },
                )
                stores.forEach { store ->
                    val sid = store.optInt("id")
                    val name = store.displayField("name", "门店")
                    val isSelected = selectedStoreId == sid
                    DropdownMenuItem(
                        text = {
                            Text(
                                text = name,
                                fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Normal,
                                color = if (isSelected) Primary else Ink,
                            )
                        },
                        trailingIcon = if (isSelected) {
                            { Icon(Icons.Default.Check, contentDescription = null, tint = Primary, modifier = Modifier.size(18.dp)) }
                        } else null,
                        onClick = {
                            menuExpanded = false
                            StoreScope.selectStore(context, sid)
                        },
                    )
                }
            }
        }
    }
}

@Composable
private fun BottomNav(
    dest: NavDestination?,
    onSwitchTab: (Route) -> Unit,
    onReselect: () -> Unit,
) {
    val items = listOf(
        Route.Inventory() to ("库存查询" to Icons.Default.Inventory),
        Route.Herbs to ("斗谱" to Icons.Default.GridView),
        Route.Processing to ("加工" to Icons.Default.Sync),
        Route.Packages to ("包裹" to Icons.Default.AssignmentTurnedIn),
        Route.Profile to ("我的" to Icons.Default.AccountCircle),
    )
    Surface(
        color = MaterialTheme.colorScheme.surface,
        tonalElevation = 1.dp,
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .windowInsetsPadding(WindowInsets.navigationBars),
        ) {
            HorizontalDivider(color = CardBorderColor.copy(alpha = 0.65f), thickness = 0.5.dp)
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = 58.dp)
                        .padding(vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    items.forEach { (target, pair) ->
                        val isSelected = when (target) {
                            is Route.Inventory -> dest?.hasRoute<Route.Inventory>() == true
                            is Route.Herbs -> dest?.hasRoute<Route.Herbs>() == true
                            is Route.Processing -> dest?.hasRoute<Route.Processing>() == true
                            is Route.Packages -> dest?.hasRoute<Route.Packages>() == true
                            is Route.Profile -> dest?.hasRoute<Route.Profile>() == true
                            else -> false
                        }
                        val iconScale by animateFloatAsState(
                            targetValue = if (isSelected) 1.12f else 1.0f,
                            animationSpec = spring(
                                dampingRatio = Spring.DampingRatioMediumBouncy,
                                stiffness = Spring.StiffnessLow,
                            ),
                            label = "navIconScale",
                        )
                        val contentColor by animateColorAsState(
                            targetValue = if (isSelected) Primary else Muted,
                            label = "navContentColor",
                        )
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .clickable(
                                    interactionSource = remember { MutableInteractionSource() },
                                    indication = null,
                                ) {
                                    if (isSelected) onReselect() else onSwitchTab(target)
                                },
                            contentAlignment = Alignment.Center,
                        ) {
                            Column(
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.Center,
                            ) {
                                Box(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(12.dp))
                                        .background(if (isSelected) PrimarySoft else Color.Transparent)
                                        .padding(horizontal = 10.dp, vertical = 2.dp),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Icon(
                                        pair.second,
                                        contentDescription = pair.first,
                                        tint = contentColor,
                                        modifier = Modifier
                                            .size(20.dp)
                                            .graphicsLayer(
                                                scaleX = iconScale,
                                                scaleY = iconScale,
                                            ),
                                    )
                                }
                                Spacer(Modifier.height(2.dp))
                                Text(
                                    text = pair.first,
                                    fontSize = 10.5.sp,
                                    fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Normal,
                                    color = contentColor,
                                    maxLines = 1,
                                )
                            }
                    }
                }
            }
        }
    }
}

@Composable
private fun ScrollToTopButton(
    scrollState: ScrollState? = null,
    lazyListState: LazyListState? = null,
    modifier: Modifier = Modifier,
) {
    val shouldShow = when {
        lazyListState != null -> lazyListState.firstVisibleItemIndex >= 3
        scrollState != null -> {
            val twoScreens = scrollState.viewportSize * 2
            twoScreens > 0 && scrollState.value >= twoScreens
        }
        else -> false
    }
    if (!shouldShow) return

    val scope = rememberCoroutineScope()
    SmallFloatingActionButton(
        onClick = {
            scope.launch {
                lazyListState?.animateScrollToItem(0)
                scrollState?.animateScrollTo(0)
            }
        },
        modifier = modifier,
        shape = CircleShape,
        containerColor = Primary,
        contentColor = MaterialTheme.colorScheme.onPrimary,
    ) {
        Icon(
            Icons.Default.KeyboardArrowUp,
            contentDescription = "返回顶部",
            modifier = Modifier.size(22.dp),
        )
    }
}

private fun openNotificationSettings(context: Context) {
    val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
        } else {
            action = Settings.ACTION_APPLICATION_DETAILS_SETTINGS
            data = Uri.parse("package:${context.packageName}")
        }
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    try {
        context.startActivity(intent)
    } catch (_: Exception) {
        try {
            val fallbackIntent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.parse("package:${context.packageName}")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(fallbackIntent)
        } catch (_: Exception) {}
    }
}
