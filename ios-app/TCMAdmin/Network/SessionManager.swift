import Foundation
import Observation
import Network

@Observable
@MainActor
public class SessionManager {
    public static let shared = SessionManager()
    
    public var token: String? = nil
    public var currentUser: UserItem? = nil
    public var isAuthenticated: Bool = false
    public var stores: [StoreItem] = []
    public var selectedStoreId: Int? = nil
    public var storesLoaded: Bool = false
    
    private let tokenKey = "admin_auth_token"
    private let userKey = "admin_auth_user"
    private let selectedStoreKey = "global_selected_store_id"
    
    public var isSuperAdmin: Bool {
        currentUser?.role == 0
    }
    
    public var activeStoreName: String {
        guard let id = selectedStoreId else { return "全部门店" }
        return stores.first(where: { $0.id == id })?.name ?? "全部门店"
    }
    
    private init() {
        restoreSession()
    }
    
    public func saveSession(token: String, user: UserItem) {
        if self.token != token {
            ApiClient.shared.clearResponseCache()
        }
        self.token = token
        self.currentUser = user
        self.isAuthenticated = true
        
        if let tokenData = token.data(using: .utf8) {
            let deleteQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrAccount as String: tokenKey
            ]
            SecItemDelete(deleteQuery as CFDictionary)
            let addQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrAccount as String: tokenKey,
                kSecValueData as String: tokenData,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            ]
            SecItemAdd(addQuery as CFDictionary, nil)
        }
        if let encoded = try? JSONEncoder().encode(user) {
            UserDefaults.standard.set(encoded, forKey: userKey)
        }
        if user.role != 0 {
            self.stores = []
            self.selectedStoreId = nil
            self.storesLoaded = false
            UserDefaults.standard.removeObject(forKey: selectedStoreKey)
        } else {
            let saved = UserDefaults.standard.integer(forKey: selectedStoreKey)
            if self.selectedStoreId == nil && saved > 0 {
                self.selectedStoreId = saved
            }
        }
    }
    
    public func refreshUserProfile() async {
        guard isAuthenticated else { return }
        do {
            let user: UserItem = try await ApiClient.shared.me()
            if self.currentUser != user {
                self.currentUser = user
                if let encoded = try? JSONEncoder().encode(user) {
                    UserDefaults.standard.set(encoded, forKey: userKey)
                }
                if user.role != 0 {
                    self.stores = []
                    self.selectedStoreId = nil
                    self.storesLoaded = false
                    UserDefaults.standard.removeObject(forKey: selectedStoreKey)
                }
            }
            if user.role == 0 {
                await loadStoresIfNeeded(force: true)
            }
        } catch {
            print("[SessionManager] refreshUserProfile failed:", error.localizedDescription)
        }
    }
    
    public func loadStoresIfNeeded(force: Bool = false) async {
        guard isAuthenticated, isSuperAdmin else {
            self.stores = []
            self.selectedStoreId = nil
            self.storesLoaded = false
            return
        }
        if storesLoaded && !force { return }
        do {
            let list = try await ApiClient.shared.fetchStores()
            self.stores = list
            self.storesLoaded = true
            if list.count == 1, let onlyId = list.first?.id {
                self.selectedStoreId = onlyId
                UserDefaults.standard.set(onlyId, forKey: selectedStoreKey)
            } else if let current = self.selectedStoreId, !list.contains(where: { $0.id == current }) {
                self.selectedStoreId = nil
                UserDefaults.standard.removeObject(forKey: selectedStoreKey)
            }
        } catch {
            print("[SessionManager] loadStoresIfNeeded failed:", error.localizedDescription)
        }
    }
    
    public func selectStore(_ storeId: Int?) {
        guard selectedStoreId != storeId else { return }
        self.selectedStoreId = storeId
        if let id = storeId, id > 0 {
            UserDefaults.standard.set(id, forKey: selectedStoreKey)
        } else {
            UserDefaults.standard.removeObject(forKey: selectedStoreKey)
        }
        ApiClient.shared.clearResponseCache()
    }
    
    public func restoreSession() {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: tokenKey, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let tokenData = item as? Data, let savedToken = String(data: tokenData, encoding: .utf8), !savedToken.isEmpty {
            self.token = savedToken
            if let savedUserData = UserDefaults.standard.data(forKey: userKey),
               let user = try? JSONDecoder().decode(UserItem.self, from: savedUserData) {
                self.currentUser = user
                self.isAuthenticated = true
                if user.role == 0 {
                    let saved = UserDefaults.standard.integer(forKey: selectedStoreKey)
                    self.selectedStoreId = saved > 0 ? saved : nil
                } else {
                    self.selectedStoreId = nil
                }
                return
            }
            // A token without a valid user payload cannot authenticate the app.
            let deleteQuery: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: tokenKey]
            SecItemDelete(deleteQuery as CFDictionary)
            UserDefaults.standard.removeObject(forKey: userKey)
        }
        self.token = nil
        self.currentUser = nil
        self.isAuthenticated = false
        self.selectedStoreId = nil
        self.stores = []
        self.storesLoaded = false
    }
    
    public func clearSession() {
        self.token = nil
        self.currentUser = nil
        self.isAuthenticated = false
        self.stores = []
        self.selectedStoreId = nil
        self.storesLoaded = false
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: tokenKey]
        SecItemDelete(query as CFDictionary)
        UserDefaults.standard.removeObject(forKey: userKey)
        UserDefaults.standard.removeObject(forKey: selectedStoreKey)
        ApiClient.shared.clearResponseCache()
        
        // 彻底清空所有路由栈，防止下一次登录时旧页面“复活”
        Task { @MainActor in
            Router.shared.popToRoot()
        }
    }
}

// MARK: - 网络状态监听器 (全局感知无网络/弱网)
@Observable
@MainActor
public class NetworkMonitor {
    public static let shared = NetworkMonitor()
    
    public var isConnected: Bool = true
    public var isExpensive: Bool = false
    
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.tcm.admin.networkmonitor")
    
    private init() {
        monitor.pathUpdateHandler = { path in
            let isConnected = (path.status == .satisfied)
            let isExpensive = path.isExpensive
            Task { @MainActor in
                NetworkMonitor.shared.isConnected = isConnected
                NetworkMonitor.shared.isExpensive = isExpensive
            }
        }
        monitor.start(queue: queue)
    }
}
