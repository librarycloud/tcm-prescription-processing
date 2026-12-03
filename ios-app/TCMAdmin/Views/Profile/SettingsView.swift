import SwiftUI
import AudioToolbox
import UserNotifications

@MainActor
public struct SettingsView: View {
    @Bindable private var router = Router.shared
    var session = SessionManager.shared
    
    @State private var cacheSize: String = "24.5 MB"
    @State private var isClearingCache = false
    @AppStorage("tcm_server_api_base_url") private var currentServerURL: String = "http://127.0.0.1:3000"
    @AppStorage("keep_screen_awake") private var keepScreenAwake: Bool = false
    @State private var isShowingServerConfig = false
    @State private var configuredBaseURL = ""
    @State private var isShowingServerChangeAlert = false
    @State private var pendingBaseURL = ""
    @State private var serverConfigErrorMessage = ""
    @State private var showServerConfigError = false
    
    public init() {}
    
    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("界面与风格")
                    .scaledFont(16, weight: .bold)
                    .foregroundStyle(Color.ink)
                    .padding(.horizontal, 4)
                
                AppCard(padding: 0) {
                    VStack(spacing: 0) {
                        let modeText = ThemeManager.shared.colorSchemeMode == 1 ? "浅色模式" : (ThemeManager.shared.colorSchemeMode == 2 ? "深色模式" : "跟随系统")
                        ProfileRow(icon: "paintpalette.fill", title: "主题与外观", value: modeText) {
                            router.navigate(to: .themeAppearance)
                        }
                        Divider().padding(.leading, 48)
                        ProfileRow(icon: "bell.badge.fill", title: "通知和声音", showArrow: true) {
                            router.navigate(to: .notificationSound)
                        }
                        Divider().padding(.leading, 48)
                        HStack(spacing: 12) {
                            Image(systemName: "lightbulb.max.fill")
                                .foregroundStyle(Color.appPrimary)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 2) {
                                Toggle("保持屏幕常亮", isOn: $keepScreenAwake)
                                    .scaledFont(15)
                                    .foregroundStyle(Color.ink)
                            }
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 52)
                        .padding(.vertical, 6)
                        .onChange(of: keepScreenAwake) { _, newValue in
                            UIApplication.shared.isIdleTimerDisabled = newValue
                        }
                    }
                }
                
                Text("系统与数据")
                    .scaledFont(16, weight: .bold)
                    .foregroundStyle(Color.ink)
                    .padding(.horizontal, 4)
                    .padding(.top, 8)
                
                AppCard(padding: 0) {
                    VStack(spacing: 0) {
                        ProfileRow(icon: "lock.shield.fill", title: "安全与隐私", showArrow: true) {
                            Router.shared.navigate(to: .securityPrivacy)
                        }
                        Divider().padding(.leading, 48)
                        ProfileRow(icon: "trash.fill", title: "清除缓存", value: isClearingCache ? "清理中..." : cacheSize) {
                            if isClearingCache { return }
                            isClearingCache = true
                            Task {
                                await clearAppCache()
                                cacheSize = "0 KB"
                                isClearingCache = false
                            }
                        }
                        Divider().padding(.leading, 48)
                        ProfileRow(icon: "server.rack", title: "API 服务器地址", value: currentServerURL) {
                            configuredBaseURL = currentServerURL
                            serverConfigErrorMessage = ""
                            isShowingServerConfig = true
                        }
                    }
                }
            }
            .padding(16)
        }
        .task {
            cacheSize = await calculateCacheSize()
        }
        .background(Color.pageBackground)
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)

        .sheet(isPresented: $isShowingServerConfig) {
            NavigationStack {
                Form {
                    Section(header: Text("后端服务 API 地址 (Base URL)"), footer: VStack(alignment: .leading, spacing: 4) {
                        Text("请输入药房系统的后端服务器地址。如不清楚，请联系系统管理员。")
                        if !serverConfigErrorMessage.isEmpty {
                            Text(serverConfigErrorMessage).foregroundStyle(Color.danger)
                        }
                    }) {
                        TextField("http://127.0.0.1:3000", text: $configuredBaseURL)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                    }

                }
                .navigationTitle("服务器设置")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("取消") { isShowingServerConfig = false }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("保存") {
                            let trimmed = configuredBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard let normalized = ApiClient.normalizedBaseURL(trimmed) else {
                                serverConfigErrorMessage = "服务器地址无效，请输入包含主机名的 HTTP 或 HTTPS 地址"
                                showServerConfigError = true
                                return
                            }
                            guard normalized != ApiClient.shared.baseURL else {
                                isShowingServerConfig = false
                                return
                            }
                            if SessionManager.shared.isAuthenticated {
                                // 已登录状态切换服务器 → 弹出确认框
                                pendingBaseURL = normalized
                                isShowingServerChangeAlert = true
                            } else {
                                ApiClient.shared.baseURL = normalized
                                isShowingServerConfig = false
                            }
                        }
                        .fontWeight(.bold)
                    }
                }
            }
        }
        .alert("切换服务器需要重新登录", isPresented: $isShowingServerChangeAlert) {
            Button("取消", role: .cancel) {}
            Button("确认切换", role: .destructive) {
                let newBaseURL = pendingBaseURL
                isShowingServerConfig = false
                Task { @MainActor in
                    // 通知旧服务器退出当前 session；切换服务器时仍会清除本地会话。
                    struct EmptyResponse: Decodable {}
                    do {
                        await PushTokenStore.shared.unregisterCurrentToken()
                        _ = try await ApiClient.shared.request(path: "/auth/logout", method: "POST") as EmptyResponse
                    } catch is CancellationError {
                        return
                    } catch {
                        serverConfigErrorMessage = "旧服务器退出失败，已清除本地登录状态：\(error.localizedDescription)"
                        showServerConfigError = true
                    }
                    
                    ApiClient.shared.baseURL = newBaseURL
                    SessionManager.shared.clearSession()
                }
            }
        } message: {
            Text("切换到新的服务器地址后，当前账号登录状态将被清除，需要重新登录。\n\n新地址：\(pendingBaseURL)")
        }
        .alert("服务器切换提示", isPresented: $showServerConfigError) {
            Button("确定", role: .cancel) { }
        } message: {
            Text(serverConfigErrorMessage)
        }
    }
    
    nonisolated private func calculateCacheSize() async -> String {
        return await Task.detached {
            var totalSize: Int = 0
            
            // 1. URLCache 大小
            totalSize += URLCache.shared.currentDiskUsage
            totalSize += URLCache.shared.currentMemoryUsage
            
            // 2. Caches 文件夹大小 (这里存放着各种图片和临时文件)
            if let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
               let enumerator = FileManager.default.enumerator(at: cacheDir, includingPropertiesForKeys: [.fileSizeKey]) {
                while let item = enumerator.nextObject() {
                    guard let url = item as? URL else { continue }
                    if let attr = try? url.resourceValues(forKeys: [.fileSizeKey]), let size = attr.fileSize {
                        totalSize += size
                    }
                }
            }
            
            let formatter = ByteCountFormatter()
            formatter.allowedUnits = [.useMB, .useKB]
            formatter.countStyle = .file
            return formatter.string(fromByteCount: Int64(totalSize))
        }.value
    }
    
    nonisolated private func clearAppCache() async {
        await Task.detached {
            // 清理系统 URLCache
            URLCache.shared.removeAllCachedResponses()
            
            // 清理 Caches 目录
            if let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
               let contents = try? FileManager.default.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil) {
                for url in contents {
                    try? FileManager.default.removeItem(at: url)
                }
            }
        }.value
        
        // 回到 MainActor 清理 ApiClient 内存缓存
        await MainActor.run {
            ApiClient.shared.clearResponseCache()
        }
    }
}
