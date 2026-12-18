import Foundation
import UIKit
import CryptoKit

public enum ApiError: LocalizedError {
    case invalidURL
    case invalidResponse(statusCode: Int, message: String)
    case equipmentOccupied(message: String, planId: Int, planCode: String, customerName: String)
    case unauthorized
    case decodingError(Error)
    case networkError(Error)
    
    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "无效的请求地址"
        case .invalidResponse(_, let message): return message
        case .equipmentOccupied(let message, _, _, _): return message
        case .unauthorized: return "登录已过期，请重新登录"
        case .decodingError(let error): return "数据解析失败: \(error.localizedDescription)"
        case .networkError(let error):
            let msg = error.localizedDescription
            if (error as? URLError)?.code == .cancelled || error is CancellationError || msg.lowercased().contains("cancel") {
                return ""
            }
            return "网络连接异常: \(msg)"
        }
    }
}

public final class ApiClient: NSObject, URLSessionTaskDelegate {
    public static let shared = ApiClient()
    
    private let serverUrlKey = "tcm_server_api_base_url"
    private static let defaultBaseURL = "http://127.0.0.1:3000"

    public static func normalizedBaseURL(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return defaultBaseURL }
        let lowercased = trimmed.lowercased()
        if trimmed.contains("://"),
           !lowercased.hasPrefix("http://"),
           !lowercased.hasPrefix("https://") {
            return nil
        }
        let candidate = lowercased.hasPrefix("http://") || lowercased.hasPrefix("https://")
            ? trimmed
            : "http://\(trimmed)"
        guard var components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil else {
            return nil
        }
        if let port = components.port, !(1...65535).contains(port) { return nil }
        components.scheme = scheme
        guard components.url != nil, var result = components.string else { return nil }
        while result.last == "/" { result.removeLast() }
        return result
    }
    
    // 后端服务器地址，支持运行时动态配置与持久化存储
    public var baseURL: String {
        get {
            let url = UserDefaults.standard.string(forKey: serverUrlKey) ?? Self.defaultBaseURL
            return Self.normalizedBaseURL(url) ?? Self.defaultBaseURL
        }
        set {
            guard let sanitized = Self.normalizedBaseURL(newValue) else { return }
            UserDefaults.standard.set(sanitized, forKey: serverUrlKey)
            clearResponseCache()
            NotificationCenter.default.post(name: NSNotification.Name("TCMServerConfigImported"), object: sanitized)
        }
    }
    

    // MARK: - 自动导入服务器配置 (支持 Deep Link 与二维码)
    public func parseServerConfig(from url: URL) -> String? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: true) else {
            return nil
        }
        
        var targetServer: String? = nil
        
        if let queryItems = components.queryItems {
            for item in queryItems {
                let name = item.name.lowercased()
                if (name == "server" || name == "url" || name == "baseurl" || name == "api"),
                   let val = item.value, !val.isEmpty {
                    targetServer = val
                    break
                }
            }
        }
        
        if targetServer == nil {
            if let host = components.host, !host.isEmpty, host != "config" && host != "server" {
                let port = components.port.map { ":\($0)" } ?? ""
                targetServer = "http://\(host)\(port)"
            }
        }
        
        guard let serverStr = targetServer?.trimmingCharacters(in: .whitespacesAndNewlines), !serverStr.isEmpty else {
            return nil
        }
        
        return Self.normalizedBaseURL(serverStr)
    }
    
    @discardableResult
    public func importServerConfig(from url: URL) -> (success: Bool, newURL: String?, message: String) {
        guard let finalURL = parseServerConfig(from: url) else {
            return (false, nil, "无法识别为有效的服务器配置格式")
        }
        
        self.baseURL = finalURL
        NotificationCenter.default.post(name: NSNotification.Name("TCMServerConfigImported"), object: finalURL)
        return (true, finalURL, "成功导入服务器地址: \(finalURL)")
    }
    
    @discardableResult
    public func importServerConfig(from string: String) -> (success: Bool, newURL: String?, message: String) {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed) {
            if url.scheme == "tcmadmin" || url.scheme == "tcm" {
                return importServerConfig(from: url)
            }
            // 如果是标准网页中转落地页 (如 http://域名/app-config?server=...)
            if let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
               let queryItems = components.queryItems,
               queryItems.contains(where: { ["server", "url", "baseurl", "api"].contains($0.name.lowercased()) }) {
                return importServerConfig(from: url)
            }
            // 如果是直接填入的标准后端 HTTP/HTTPS API 根地址
            if url.scheme == "http" || url.scheme == "https" {
                guard let sanitized = Self.normalizedBaseURL(trimmed) else {
                    return (false, nil, "服务器地址无效，请输入包含主机名的 HTTP 或 HTTPS 地址")
                }
                self.baseURL = sanitized
                NotificationCenter.default.post(name: NSNotification.Name("TCMServerConfigImported"), object: sanitized)
                return (true, sanitized, "成功导入服务器地址: \(sanitized)")
            }
        }
        return (false, nil, "无法识别为有效的服务器配置格式")
    }

    private override init() {
        super.init()
        #if os(iOS)
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.clearMemoryCacheOnly()
        }
        #endif
    }
    
    // MARK: - Generic Response Cache
    private final class CacheEntryObject: NSObject, @unchecked Sendable {
        let data: Data
        let savedAt: Date
        init(data: Data, savedAt: Date) {
            self.data = data
            self.savedAt = savedAt
        }
    }
    
    private nonisolated(unsafe) let memoryCache: NSCache<NSString, CacheEntryObject> = {
        let cache = NSCache<NSString, CacheEntryObject>()
        cache.totalCostLimit = 64 * 1024 * 1024 // 64 MB 内存缓存上限
        cache.countLimit = 256
        return cache
    }()
    private nonisolated(unsafe) var memoryKeys = Set<String>()
    private nonisolated(unsafe) var cacheGeneration = 0
    private let cacheQueue = DispatchQueue(label: "com.tcm.apiCache", attributes: .concurrent)
    private let diskQueue = DispatchQueue(label: "com.tcm.apiDiskCache", qos: .utility)

    private func clearMemoryCacheOnly() {
        cacheQueue.async(flags: .barrier) {
            self.memoryCache.removeAllObjects()
            self.memoryKeys.removeAll()
        }
    }

    // MARK: - Disk Cache Utils
    private func cacheFileURL(for key: String, createDirectory: Bool = false) -> URL {
        let fileName = Data(key.utf8).base64EncodedString().replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "+", with: "-")
        let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("api_cache")
        if createDirectory && !FileManager.default.fileExists(atPath: cacheDir.path) {
            try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
            try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: cacheDir.path)
        }
        return cacheDir.appendingPathComponent(fileName)
    }
    
    private func saveToDiskCache(key: String, data: Data) {
        let fileURL = cacheFileURL(for: key, createDirectory: true)
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    
    private func loadFromDiskCache(key: String, ttl: TimeInterval) -> Data? {
        let fileURL = cacheFileURL(for: key)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let modDate = attrs[.modificationDate] as? Date,
              Date().timeIntervalSince(modDate) < ttl else {
            return nil
        }
        return try? Data(contentsOf: fileURL)
    }

    private func loadFromDiskCacheAsync(key: String, ttl: TimeInterval) async -> Data? {
        await withCheckedContinuation { continuation in
            diskQueue.async {
                continuation.resume(returning: self.loadFromDiskCache(key: key, ttl: ttl))
            }
        }
    }
    
    private func removeDiskCache(prefixes: [String]) {
        let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("api_cache")
        guard let files = try? FileManager.default.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: nil) else { return }
        for file in files {
            // decode key
            let fileName = file.lastPathComponent.replacingOccurrences(of: "_", with: "/").replacingOccurrences(of: "-", with: "+")
            if let decodedData = Data(base64Encoded: fileName), let key = String(data: decodedData, encoding: .utf8) {
                if prefixes.contains(where: { key.starts(with: $0) }) {
                    try? FileManager.default.removeItem(at: file)
                }
            }
        }
    }
    
    private func clearAllDiskCache() {
        let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("api_cache")
        try? FileManager.default.removeItem(at: cacheDir)
    }

    

    private lazy var defaultSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }()
    
    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        var modifiedRequest = request
        let previousURL = task.currentRequest?.url
        let nextURL = request.url
        let sameHost = previousURL?.host?.lowercased() == nextURL?.host?.lowercased()
            && previousURL?.port == nextURL?.port
        let safeSchemeChange = previousURL?.scheme?.lowercased() == nextURL?.scheme?.lowercased()
            || nextURL?.scheme?.lowercased() == "https"
        if sameHost && safeSchemeChange,
           let authorization = task.currentRequest?.value(forHTTPHeaderField: "Authorization") {
            modifiedRequest.setValue(authorization, forHTTPHeaderField: "Authorization")
        } else {
            modifiedRequest.setValue(nil, forHTTPHeaderField: "Authorization")
        }
        completionHandler(modifiedRequest)
    }
    
    private lazy var uploadSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 300 // 5 分钟超时，应对几十兆的图片
        config.timeoutIntervalForResource = 600
        config.httpMaximumConnectionsPerHost = 4 // 独立连接池，不影响普通接口请求
        return URLSession(configuration: config)
    }()
    
    private func getCacheTTL(for path: String) -> TimeInterval? {
        let route = path.components(separatedBy: "?").first ?? path
        switch route {
        case "/admin/e6/imports": return 5 * 60
        case "/admin/doctors", "/admin/dictionaries", "/stores", "/admin/store-transfers/stores", "/admin/herb-locations/stores": return 24 * 60 * 60
        case "/admin/herb-locations": return 24 * 60 * 60
        case "/admin/prescriptions", "/admin/processing-plans", "/admin/packages", "/admin/store-transfers", "/admin/store-transfers/stats": return 15 * 60
        // NOTE: /admin/e6-pharmacy/products is deliberately NOT cached so barcode scan and inventory search always fetch live inventory!
        case "/admin/stats", "/admin/products", "/admin/product-differences/stats", "/admin/product-differences/logs", "/admin/yd-goods-check": return 30
        default:
            if route.hasPrefix("/admin/prescriptions/") || route.hasPrefix("/admin/processing-plans/") || route.hasPrefix("/admin/packages/") || route.hasPrefix("/admin/store-transfers/") || route.hasPrefix("/admin/herb-locations/") || route.hasPrefix("/admin/e6/imports/") {
                return 5 * 60
            }
            return nil
        }
    }
    
    private func invalidateCache(for route: String) {
        let prefixes: [String]
        if route.hasPrefix("/admin/processing-plans/") && route.contains("/photos") {
            let planId = route.components(separatedBy: "/")[3]
            prefixes = ["/admin/processing-plans/\(planId)"]
        } else if route.hasPrefix("/admin/prescriptions") {
            prefixes = ["/admin/prescriptions", "/admin/processing-plans", "/admin/stats"]
        } else if route.hasPrefix("/admin/processing-plans") {
            prefixes = ["/admin/processing-plans", "/admin/packages", "/admin/stats"]
        } else if route.hasPrefix("/admin/packages") {
            prefixes = ["/admin/packages", "/admin/processing-plans", "/admin/stats"]
        } else if route.hasPrefix("/admin/store-transfers") {
            prefixes = ["/admin/store-transfers"]
        } else if route.hasPrefix("/admin/yd-goods-check") {
            prefixes = ["/admin/yd-goods-check"]
        } else if route.hasPrefix("/admin/product-differences") {
            prefixes = ["/admin/product-differences", "/admin/products"]
        } else if route.hasPrefix("/admin/herb-locations") {
            prefixes = ["/admin/herb-locations"]
        } else if route.hasPrefix("/admin/e6/imports") {
            prefixes = ["/admin/e6/imports", "/admin/prescriptions", "/admin/processing-plans", "/admin/stats"]
        } else {
            prefixes = ["/admin/prescriptions", "/admin/processing-plans", "/admin/packages", "/admin/stats"]
        }
        
        cacheQueue.async(flags: .barrier) {
            self.cacheGeneration &+= 1
            let keysToRemove = self.memoryKeys.filter { key in
                prefixes.contains { key.starts(with: $0) }
            }
            for key in keysToRemove {
                self.memoryCache.removeObject(forKey: key as NSString)
                self.memoryKeys.remove(key)
            }
        }
        diskQueue.async {
            self.removeDiskCache(prefixes: prefixes)
        }
    }
    
    public func invalidateCache(prefixes: [String]) {
        cacheQueue.async(flags: .barrier) {
            self.cacheGeneration &+= 1
            let keysToRemove = self.memoryKeys.filter { key in
                prefixes.contains { key.starts(with: $0) || key.starts(with: "bytes_" + $0) }
            }
            for key in keysToRemove {
                self.memoryCache.removeObject(forKey: key as NSString)
                self.memoryKeys.remove(key)
            }
        }
        diskQueue.async {
            let expandedPrefixes = prefixes + prefixes.map { "bytes_" + $0 }
            self.removeDiskCache(prefixes: expandedPrefixes)
        }
    }

    public func clearResponseCache() {
        cacheQueue.async(flags: .barrier) {
            self.cacheGeneration &+= 1
            self.memoryCache.removeAllObjects()
            self.memoryKeys.removeAll()
        }
        diskQueue.async {
            self.clearAllDiskCache()
        }
    }
    
    // MARK: - 基础请求方法
    public func request<T: Decodable>(
        path: String,
        method: String = "GET",
        body: [String: Any]? = nil,
        queryParams: [String: String]? = nil,
        baseURLOverride: String? = nil
    ) async throws -> T {
        let requestBaseURL = baseURLOverride ?? baseURL
        let requestToken = await SessionManager.shared.token ?? ""
        let queryString = queryParams?.sorted(by: { $0.key < $1.key }).map { "\($0.key)=\($0.value)" }.joined(separator: "&") ?? ""
        let cacheScopeData = Data("\(requestBaseURL)|\(requestToken)".utf8)
        let cacheScope = SHA256.hash(data: cacheScopeData).map { String(format: "%02x", $0) }.joined()
        let cacheKey = path + (queryString.isEmpty ? "" : "?\(queryString)") + "|scope:\(cacheScope)"
        
        if method == "GET" {
            if let ttl = getCacheTTL(for: path) {
                var cachedData: Data? = nil
                cacheQueue.sync {
                    if let entry = memoryCache.object(forKey: cacheKey as NSString), Date().timeIntervalSince(entry.savedAt) < ttl {
                        cachedData = entry.data
                    }
                }
                
                if cachedData == nil {
                    // Try disk cache on diskQueue so it stays ordered after async invalidations
                    if let diskData = await loadFromDiskCacheAsync(key: cacheKey, ttl: ttl) {
                        cachedData = diskData
                        cacheQueue.async(flags: .barrier) {
                            self.memoryCache.setObject(CacheEntryObject(data: diskData, savedAt: Date()), forKey: cacheKey as NSString, cost: diskData.count)
                            self.memoryKeys.insert(cacheKey)
                        }
                    }
                }
                
                if let data = cachedData {
                    do {
                        return try await Task.detached(priority: .userInitiated) {
                            try JSONDecoder().decode(T.self, from: data)
                        }.value
                    } catch {
                        cacheQueue.async(flags: .barrier) {
                            self.memoryCache.removeObject(forKey: cacheKey as NSString)
                            self.memoryKeys.remove(cacheKey)
                        }
                        diskQueue.async {
                            self.removeDiskCache(prefixes: [cacheKey])
                        }
                    }
                }
            }
        }
        let requestCacheGeneration = cacheQueue.sync { cacheGeneration }
        var urlString = requestBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + path
        if let queryParams = queryParams, !queryParams.isEmpty {
            var components = URLComponents(string: urlString)
            components?.queryItems = queryParams.map { URLQueryItem(name: $0.key, value: $0.value) }
            if let resolved = components?.url?.absoluteString {
                urlString = resolved
            }
        }
        
        guard let url = URL(string: urlString) else {
            throw ApiError.invalidURL
        }
        
        var request = URLRequest(url: url, timeoutInterval: 15.0)
        request.httpMethod = method
        request.addValue("application/json", forHTTPHeaderField: "Accept")
        
        // 自动注入 Bearer Token
        if !requestToken.isEmpty {
            request.addValue("Bearer \(requestToken)", forHTTPHeaderField: "Authorization")
        }
        
        #if os(iOS)
        let deviceName = await UIDevice.current.name
        request.addValue(deviceName, forHTTPHeaderField: "X-Device-Name")
        #endif
        
        if let body = body {
            request.addValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await defaultSession.data(for: request)
        } catch {
            if Task.isCancelled || (error as? URLError)?.code == .cancelled || error is CancellationError {
                throw CancellationError()
            }
            throw ApiError.networkError(error)
        }
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ApiError.invalidResponse(statusCode: -1, message: "服务器未响应")
        }
        
        if httpResponse.statusCode == 401 {
            await MainActor.run {
                // A stale request must not clear a newer login session.
                if SessionManager.shared.token == requestToken {
                    SessionManager.shared.clearSession()
                }
            }
            throw ApiError.unauthorized
        }
        
        guard (200...299).contains(httpResponse.statusCode) else {
            throw parseHttpError(statusCode: httpResponse.statusCode, data: data, fallbackPrefix: "请求失败")
        }
        
        // 解析标准响应体: { code: 0, data: ..., message: "..." }
        do {
            let (targetData, decoded): (Data, T) = try await Task.detached(priority: .userInitiated) {
                let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                let code = json?["code"] as? Int ?? 0
                if code != 0 {
                    let msg = json?["message"] as? String ?? "业务处理失败"
                    throw ApiError.invalidResponse(statusCode: code, message: msg)
                }
                
                let targetData: Data
                if let payload = json?["data"], !(payload is NSNull) {
                    targetData = try JSONSerialization.data(withJSONObject: payload)
                } else {
                    targetData = "{}".data(using: .utf8) ?? Data()
                }
                
                let decoded = try JSONDecoder().decode(T.self, from: targetData)
                return (targetData, decoded)
            }.value
            
            if method == "GET" {
                if self.getCacheTTL(for: path) != nil {
                    self.cacheQueue.async(flags: .barrier) {
                        guard self.cacheGeneration == requestCacheGeneration else { return }
                        self.memoryCache.setObject(CacheEntryObject(data: targetData, savedAt: Date()), forKey: cacheKey as NSString, cost: targetData.count)
                        self.memoryKeys.insert(cacheKey)
                    }
                    self.diskQueue.async {
                        guard self.cacheQueue.sync(execute: { self.cacheGeneration == requestCacheGeneration }) else { return }
                        self.saveToDiskCache(key: cacheKey, data: targetData)
                    }
                }
            } else {
                self.invalidateCache(for: path)
            }
            
            return decoded
        } catch let err as ApiError {
            throw err
        } catch {
            throw ApiError.decodingError(error)
        }
    }

    /// 发送不需要解析 JSON 返回体的请求，只要 HTTP Status 为 2xx 即算成功
    public func requestRaw(
        path: String,
        method: String = "GET",
        body: [String: Any]? = nil
    ) async throws -> Data {
        let requestBaseURL = baseURL
        let requestToken = await SessionManager.shared.token ?? ""
        let urlString = requestBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + path
        
        guard let url = URL(string: urlString) else {
            throw ApiError.invalidURL
        }
        
        var request = URLRequest(url: url, timeoutInterval: 15.0)
        request.httpMethod = method
        request.addValue("application/json", forHTTPHeaderField: "Accept")
        
        if !requestToken.isEmpty {
            request.addValue("Bearer \(requestToken)", forHTTPHeaderField: "Authorization")
        }
        
        #if os(iOS)
        let deviceName = await UIDevice.current.name
        request.addValue(deviceName, forHTTPHeaderField: "X-Device-Name")
        #endif
        
        if let body = body {
            request.addValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await defaultSession.data(for: request)
        } catch {
            if Task.isCancelled || (error as? URLError)?.code == .cancelled || error is CancellationError {
                throw CancellationError()
            }
            throw ApiError.networkError(error)
        }
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ApiError.invalidResponse(statusCode: -1, message: "服务器未响应")
        }
        
        if httpResponse.statusCode == 401 {
            await MainActor.run {
                if SessionManager.shared.token == requestToken {
                    SessionManager.shared.clearSession()
                }
            }
            throw ApiError.unauthorized
        }
        
        guard (200...299).contains(httpResponse.statusCode) else {
            throw parseHttpError(statusCode: httpResponse.statusCode, data: data, fallbackPrefix: "请求失败")
        }
        
        return data
    }

    private func parseHttpError(statusCode: Int, data: Data, fallbackPrefix: String) -> ApiError {
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let errorMsg = json?["message"] as? String ?? "\(fallbackPrefix) (\(statusCode))"
        if statusCode == 409 {
            let nestedData = json?["data"] as? [String: Any]
            let occ = (json?["occupyingPlan"] as? [String: Any]) ?? (nestedData?["occupyingPlan"] as? [String: Any])
            if let occ = occ {
                let planId = (occ["id"] as? Int) ?? (occ["processingPlanId"] as? Int) ?? 0
                let planCode = (occ["planCode"] as? String) ?? ""
                let rx = occ["prescription"] as? [String: Any]
                let customerName = (occ["customerName"] as? String) ?? (rx?["customerName"] as? String) ?? ""
                if planId > 0 || !planCode.isEmpty {
                    return .equipmentOccupied(message: errorMsg, planId: planId, planCode: planCode, customerName: customerName)
                }
            }
        }
        return .invalidResponse(statusCode: statusCode, message: errorMsg)
    }
    
    // MARK: - 1. 认证接口
    public func login(identifier: String, password: String) async throws -> (token: String, user: UserItem) {
        struct LoginResponse: Decodable {
            let token: String
            let user: UserItem
        }
        let res: LoginResponse = try await request(
            path: "/auth/login",
            method: "POST",
            body: ["identifier": identifier, "password": password]
        )
        return (res.token, res.user)
    }

    /// Registers an APNs device token with the backend. Called after login and on token refresh.
    @discardableResult
    public func registerDeviceToken(_ tokenData: Data) async -> Bool {
        let token = tokenData.map { String(format: "%02x", $0) }.joined()
        guard !token.isEmpty else { return false }
        do {
            let _ = try await requestRaw(
                path: "/admin/device-tokens",
                method: "POST",
                body: [
                    "platform": "ios",
                    "token": token,
                    "prescriptionNotify": UserDefaults.standard.object(forKey: "prescription_notify") as? Bool ?? true,
                    "transferNotify": UserDefaults.standard.object(forKey: "transfer_notify") as? Bool ?? true
                ]
            )
            return true
        } catch {
            // Non-critical: log but don't surface to user
            print("[Push] registerDeviceToken failed:", error.localizedDescription)
            return false
        }
    }

    /// Removes the APNs device token from the backend on logout.
    public func unregisterDeviceToken(_ tokenData: Data) async {
        let token = tokenData.map { String(format: "%02x", $0) }.joined()
        guard !token.isEmpty else { return }
        do {
            let _ = try await requestRaw(
                path: "/admin/device-tokens",
                method: "DELETE",
                body: ["token": token]
            )
        } catch {
            print("[Push] unregisterDeviceToken failed:", error.localizedDescription)
        }
    }



    public func updateMe(name: String? = nil, nickname: String?, username: String?, phone: String?, password: String?) async throws -> (token: String, user: UserItem) {
        var body: [String: Any] = [:]
        if let name = name { body["name"] = name }
        if let nickname = nickname { body["nickname"] = nickname }
        if let username = username { body["username"] = username }
        if let phone = phone { body["phone"] = phone }
        if let password = password, !password.isEmpty { body["password"] = password }
        
        struct LoginResponse: Decodable {
            let token: String
            let user: UserItem
        }
        let res: LoginResponse = try await request(
            path: "/user/me",
            method: "PUT",
            body: body
        )
        return (res.token, res.user)
    }
    
    public func me() async throws -> UserItem {
        return try await request(path: "/user/me")
    }
    
    public func fetchSessions() async throws -> [SessionItem] {
        return try await request(path: "/auth/sessions")
    }
    
    public func revokeSession(jti: String) async throws {
        struct EmptyResponse: Decodable {}
        let encodedJti = jti.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? jti
        let _: EmptyResponse = try await request(path: "/auth/sessions/\(encodedJti)", method: "DELETE")
    }
    // MARK: - 2. 处方管理接口
    public func fetchPrescriptions(
        status: Int? = nil,
        keyword: String = "",
        storeId: Int? = nil,
        doctorId: Int? = nil,
        createdDate: String? = nil,
        page: Int = 1,
        pageSize: Int = 20
    ) async throws -> [PrescriptionItem] {
        var params: [String: String] = ["page": "\(page)", "pageSize": "\(pageSize)"]
        if let s = status { params["status"] = "\(s)" }
        if let st = storeId { params["storeId"] = "\(st)" }
        if let doc = doctorId { params["doctorId"] = "\(doc)" }
        if !keyword.isEmpty { params["keyword"] = keyword }
        if let cd = createdDate, !cd.isEmpty { params["createdDate"] = cd }
        
        struct PagedList: Decodable {
            let list: [PrescriptionItem]?
        }
        let res: PagedList = try await request(path: "/admin/prescriptions", queryParams: params)
        return res.list ?? []
    }
    
    public func fetchPrescriptionDetail(id: Int) async throws -> PrescriptionItem? {
        return try await request(path: "/admin/prescriptions/\(id)")
    }
    
    // MARK: - 3. 加工管理接口
    public func fetchProcessingPlans(
        view: String = "today-all",
        keyword: String = "",
        storeId: Int? = nil,
        page: Int = 1,
        pageSize: Int = 20
    ) async throws -> [ProcessingPlanItem] {
        var params: [String: String] = ["view": view, "page": "\(page)", "pageSize": "\(pageSize)"]
        if let st = storeId { params["storeId"] = "\(st)" }
        if !keyword.isEmpty { params["keyword"] = keyword }
        
        struct PagedList: Decodable {
            let list: [ProcessingPlanItem]?
        }
        let res: PagedList = try await request(path: "/admin/processing-plans", queryParams: params)
        return res.list ?? []
    }
    
    public func fetchProcessingPlanByScan(code: String) async throws -> ProcessingPlanItem {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        return try await request(
            path: "/admin/processing-plans/by-scan",
            queryParams: ["code": trimmed]
        )
    }
    
    // MARK: - 4. 包裹管理接口
    public func fetchPackages(
        status: Int? = nil,
        keyword: String = "",
        storeId: Int? = nil,
        sortBy: String? = nil,
        page: Int = 1,
        pageSize: Int = 20
    ) async throws -> [PackageModel] {
        var params: [String: String] = ["page": "\(page)", "pageSize": "\(pageSize)"]
        if let s = status { params["status"] = "\(s)" }
        if let st = storeId { params["storeId"] = "\(st)" }
        if let sb = sortBy { params["sortBy"] = sb }
        if !keyword.isEmpty { params["keyword"] = keyword }
        
        struct PagedList: Decodable {
            let list: [PackageModel]?
        }
        let res: PagedList = try await request(path: "/admin/packages", queryParams: params)
        return res.list ?? []
    }
    
    public func getRelatedPackages(pickupCode: String) async throws -> [PackageModel] {
        let encoded = pickupCode.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? pickupCode
        return try await request(path: "/admin/packages/related/\(encoded)")
    }

    public func verifyPackage(code: String, pickupMethod: Int = 0, expressTrackingNo: String = "", pickupProxyName: String? = nil, pickupProxyPhone: String? = nil, additionalPackageIds: [Int]? = nil, pickupQrContent: String? = nil) async throws -> PackageModel {
        var body: [String: Any] = ["pickupCode": code, "pickupMethod": pickupMethod]
        if let ids = additionalPackageIds, !ids.isEmpty {
            body["additionalPackageIds"] = ids
        }
        if !expressTrackingNo.isEmpty {
            body["expressTrackingNo"] = expressTrackingNo
        }
        if let pn = pickupProxyName, !pn.isEmpty {
            body["pickupProxyName"] = pn
        }
        if let pp = pickupProxyPhone, !pp.isEmpty {
            body["pickupProxyPhone"] = pp
        }
        if let qr = pickupQrContent, !qr.isEmpty {
            body["pickupQrContent"] = qr
        }
        return try await request(
            path: "/admin/packages/verify",
            method: "POST",
            body: body
        )
    }
    
    public func fetchPackageDetail(id: Int) async throws -> PackageModel {
        return try await request(path: "/admin/packages/\(id)")
    }
    
    public func fetchPackageByCode(pickupCode: String) async throws -> PackageModel {
        let encoded = pickupCode.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? pickupCode
        return try await request(path: "/admin/packages/by-code/\(encoded)")
    }
    
    // MARK: - 5. 门店列表
    public func fetchStores() async throws -> [StoreItem] {
        let isSuperAdmin = await MainActor.run { SessionManager.shared.currentUser?.role == 0 }
        guard isSuperAdmin else { return [] }
        struct StoreListResponse: Decodable {
            let list: [StoreItem]?
        }
        let res: StoreListResponse = try await request(
            path: "/stores",
            queryParams: ["page": "1", "pageSize": "100", "status": "1"]
        )
        return res.list ?? []
    }
    
    // 调拨专属门店列表（所有员工可用）
    public func fetchTransferStores() async throws -> [StoreItem] {
        return try await request(path: "/admin/store-transfers/stores")
    }
    
    // MARK: - 6. 库存商品查询 (E6 Pharmacy)
    public func fetchInventory(
        keyword: String = "",
        storeId: Int? = nil,
        page: Int = 1,
        pageSize: Int = 30
    ) async throws -> [InventoryItem] {
        var params: [String: String] = ["page": "\(page)", "pageSize": "\(pageSize)"]
        if let st = storeId { params["storeId"] = "\(st)" }
        if !keyword.isEmpty { params["keyword"] = keyword }
        
        struct InventoryResponse: Decodable {
            let list: [InventoryItem]?
        }
        let res: InventoryResponse = try await request(path: "/admin/e6-pharmacy/products", queryParams: params)
        return res.list ?? []
    }
    
    // MARK: - 7. E6 诊所处方导入
    public func fetchE6Imports(
        keyword: String = "",
        status: Int? = nil,
        orderDate: String? = nil,
        storeId: Int? = nil,
        page: Int = 1,
        pageSize: Int = 20
    ) async throws -> (items: [E6ImportItem], total: Int) {
        var params: [String: String] = ["page": "\(page)", "pageSize": "\(pageSize)"]
        if let s = status { params["status"] = "\(s)" }
        if let od = orderDate, !od.isEmpty { params["orderDate"] = od }
        if let st = storeId { params["storeId"] = "\(st)" }
        if !keyword.isEmpty { params["keyword"] = keyword }
        
        struct E6Pagination: Decodable {
            let total: Int?
        }
        struct E6Response: Decodable {
            let list: [E6ImportItem]?
            let pagination: E6Pagination?
        }
        let res: E6Response = try await request(path: "/admin/e6/imports", queryParams: params)
        let list = res.list ?? []
        let total = res.pagination?.total ?? list.count
        return (list, total)
    }
    
    // MARK: - 8. 斗谱与货位
    public func fetchHerbLocations(storeId: Int? = nil) async throws -> HerbLocationData {
        var params: [String: String] = [:]
        if let st = storeId { params["storeId"] = "\(st)" }
        
        return try await request(path: "/admin/herb-locations", queryParams: params)
    }
    
    public func updateHerbLocation(id: Int, location: String) async throws {
        let body: [String: Any] = [
            "herbId": id,
            "locationCode": location
        ]
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(
            path: "/admin/herb-locations/assignments",
            method: "POST",
            body: body
        )
    }
    
    // MARK: - 9. 统计数据
    public func fetchProcessingStats(storeId: Int? = nil) async throws -> ProcessingStatsModel {
        var params: [String: String] = [:]
        if let st = storeId { params["storeId"] = "\(st)" }
        return try await request(path: "/admin/stats", queryParams: params)
    }
    
    // MARK: - 10. 商品盘点
    public func fetchStocktakingsPage(storeId: Int? = nil, page: Int = 1, pageSize: Int = 20) async throws -> (list: [StocktakingModel], total: Int, pages: Int) {
        var params: [String: String] = ["page": "\(page)", "pageSize": "\(pageSize)"]
        if let st = storeId { params["storeId"] = "\(st)" }
        struct PagedCheck: Decodable {
            let list: [StocktakingModel]?
            let pagination: StocktakingPaginationModel?
        }
        let res: PagedCheck = try await request(path: "/admin/yd-goods-check", queryParams: params)
        return (
            list: res.list ?? [],
            total: res.pagination?.total ?? (res.list?.count ?? 0),
            pages: max(1, res.pagination?.pages ?? 1)
        )
    }

    public func fetchStocktakings(storeId: Int? = nil, page: Int = 1, pageSize: Int = 20) async throws -> [StocktakingModel] {
        return try await fetchStocktakingsPage(storeId: storeId, page: page, pageSize: pageSize).list
    }
    
    // MARK: - 11. 差异商品与统计
    public func fetchDifferences(storeId: Int? = nil, page: Int = 1, pageSize: Int = 30) async throws -> [DifferenceProductModel] {
        var params: [String: String] = ["onlyDifference": "1", "page": "\(page)", "pageSize": "\(pageSize)"]
        if let st = storeId { params["storeId"] = "\(st)" }
        struct DiffResponse: Decodable {
            let list: [DifferenceProductModel]?
        }
        let res: DiffResponse = try await request(path: "/admin/products", queryParams: params)
        return res.list ?? []
    }
    
    public func fetchDifferenceStats(storeId: Int? = nil) async throws -> DifferenceStatsModel {
        var params: [String: String] = [:]
        if let st = storeId { params["storeId"] = "\(st)" }
        return try await request(path: "/admin/product-differences/stats", queryParams: params)
    }
    
    public func fetchDifferenceLogs(keyword: String = "", storeId: Int? = nil, page: Int = 1, pageSize: Int = 20) async throws -> [DifferenceLogModel] {
        var params: [String: String] = ["page": "\(page)", "pageSize": "\(pageSize)"]
        if let st = storeId { params["storeId"] = "\(st)" }
        if !keyword.isEmpty { params["keyword"] = keyword }
        struct DiffLogResponse: Decodable {
            let list: [DifferenceLogModel]?
        }
        let res: DiffLogResponse = try await request(path: "/admin/product-differences/logs", queryParams: params)
        return res.list ?? []
    }
    
    // MARK: - 12. 门店调拨
    public func fetchTransfers(keyword: String = "", status: Int? = nil, overdueOnly: Bool = false, storeId: Int? = nil, page: Int = 1, pageSize: Int = 20) async throws -> [TransferModel] {
        var params: [String: String] = ["page": "\(page)", "pageSize": "\(pageSize)"]
        if overdueOnly {
            params["overdue"] = "1"
        } else if let s = status {
            if s == 99 {
                params["pendingConfirm"] = "1"
            } else {
                params["status"] = "\(s)"
            }
        }
        if let st = storeId { params["storeId"] = "\(st)" }
        if !keyword.isEmpty { params["keyword"] = keyword }
        struct TransferResponse: Decodable {
            let list: [TransferModel]?
        }
        let res: TransferResponse = try await request(path: "/admin/store-transfers", queryParams: params)
        return res.list ?? []
    }
    
    public func fetchTransferDetail(id: Int) async throws -> TransferModel {
        return try await request(path: "/admin/store-transfers/\(id)")
    }
    
    // MARK: - 13. 工序流转
    public func fetchProcessingWorkflow(id: Int) async throws -> WorkflowDetailModel {
        return try await request(path: "/admin/processing-plans/\(id)/workflow")
    }
    
    public func transitionPlan(id: Int, status: Int, createPackage: Bool = false) async throws {
        struct EmptyResponse: Decodable {}
        let body: [String: Any] = ["status": status, "createPackage": createPackage]
        let _: EmptyResponse = try await request(path: "/admin/processing-plans/\(id)/transition", method: "POST", body: body)
    }
    
    private func shanghaiDateString(addingDays days: Int) -> String {
        let shanghaiTz = TimeZone(identifier: "Asia/Shanghai") ?? .current
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = shanghaiTz
        let targetDate = calendar.date(byAdding: .day, value: days, to: Date()) ?? Date()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = shanghaiTz
        return formatter.string(from: targetDate)
    }

    public func delayPlan(id: Int, days: Int = 1) async throws {
        let dateStr = shanghaiDateString(addingDays: days)
        let body: [String: Any] = [
            "scheduleType": 1,
            "processDate": dateStr,
            "days": days
        ]
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/processing-plans/\(id)/delay", method: "POST", body: body)
    }
    
    public func generatePlanPackage(id: Int, itemInfo: String = "") async throws {
        struct EmptyResponse: Decodable {}
        let body: [String: Any] = ["itemInfo": itemInfo]
        let _: EmptyResponse = try await request(path: "/admin/processing-plans/\(id)/generate-package", method: "POST", body: body)
    }
    
    public func cancelPlan(id: Int, reason: String = "") async throws {
        try await transitionPlan(id: id, status: 5)
    }
    
    public func completeDispensing(planId: Int) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/processing-plans/\(planId)/dispensing-complete", method: "POST")
    }
    
    public func startEquipmentUsage(planId: Int, stage: Int) async throws {
        struct EmptyResponse: Decodable {}
        let body: [String: Any] = ["stage": stage]
        let _: EmptyResponse = try await request(path: "/admin/processing-plans/\(planId)/equipment-usages/manual", method: "POST", body: body)
    }
    
    // MARK: - Multipart 上传与文件下载
    public func uploadMultipart(
        path: String,
        fieldName: String = "file",
        fileName: String,
        mimeType: String,
        fileData: Data,
        category: String = "default",
        onProgress: ((Double) -> Void)? = nil
    ) async throws -> [String: Any] {
        let requestBaseURL = baseURL
        let requestToken = await SessionManager.shared.token ?? ""
        try Task.checkCancellation()
        final class UploadProgressDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
            let onProgress: ((Double) -> Void)?
            init(onProgress: ((Double) -> Void)?) { self.onProgress = onProgress }
            func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
                if totalBytesExpectedToSend > 0 {
                    let progress = Double(totalBytesSent) / Double(totalBytesExpectedToSend)
                    onProgress?(progress)
                }
            }
        }
        let delegate = UploadProgressDelegate(onProgress: onProgress)
        
        // 1. 尝试获取直传策略 (request<T> 已自动解包顶层 data)
        struct StrategyData: Decodable {
            let uploadUrl: String?
            let storagePath: String?
        }
        var strategyData: StrategyData? = nil
        do {
            strategyData = try await self.request(
                path: "/admin/upload/strategy",
                queryParams: ["category": category, "filename": fileName, "mimeType": mimeType]
            )
        } catch {
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                throw CancellationError()
            }
            print("OSS upload strategy unavailable: \(error)")
        }
        try Task.checkCancellation()
        
        let uploadUrlString = strategyData?.uploadUrl
        var directUploadAllowed = false
        if let urlStr = uploadUrlString, !urlStr.isEmpty {
            if urlStr.lowercased().hasPrefix("https://") || urlStr.lowercased().hasPrefix("http://") {
                directUploadAllowed = true
            }
        }
        
        if directUploadAllowed, let urlStr = uploadUrlString, let url = URL(string: urlStr) {
            // S3/OSS PUT 直传
            var putReq = URLRequest(url: url)
            putReq.httpMethod = "PUT"
            putReq.setValue(mimeType, forHTTPHeaderField: "Content-Type")
            
            let (data, response) = try await uploadSession.upload(for: putReq, from: fileData, delegate: delegate)
            
            guard let httpRes = response as? HTTPURLResponse else {
                throw ApiError.invalidResponse(statusCode: -1, message: "直传服务器未响应")
            }
            if !(200...299).contains(httpRes.statusCode) {
                let errorMsg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String ?? "直传失败 (\(httpRes.statusCode))"
                throw ApiError.invalidResponse(statusCode: httpRes.statusCode, message: errorMsg)
            }
            
            // 回调后端
            let notifyPayload: [String: Any] = [
                "storagePath": strategyData?.storagePath ?? "",
                "originalName": fileName,
                "mimeType": mimeType,
                "mimetype": mimeType,
                "filename": fileName,
                "size": fileData.count
            ]
            let backendPath = path.components(separatedBy: "?").first ?? path
            struct NotifyRes: Decodable {}
            let _: NotifyRes = try await self.request(path: backendPath, method: "POST", body: notifyPayload, baseURLOverride: requestBaseURL)
            return ["success": true, "storagePath": strategyData?.storagePath ?? ""]
        }
        
        // 2. 降级回传统 Multipart 上传
        let boundary = "Boundary-\(UUID().uuidString)"
        let urlString = requestBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + path
        guard let url = URL(string: urlString) else {
            throw ApiError.invalidURL
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if !requestToken.isEmpty {
            request.setValue("Bearer \(requestToken)", forHTTPHeaderField: "Authorization")
        }
        
        let safeFileName = fileName
            .replacingOccurrences(of: "\"", with: "_")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8) ?? Data())
        body.append("Content-Disposition: form-data; name=\"\(fieldName)\"; filename=\"\(safeFileName)\"\r\n".data(using: .utf8) ?? Data())
        body.append("Content-Type: \(mimeType)\r\n\r\n".data(using: .utf8) ?? Data())
        body.append(fileData)
        body.append("\r\n".data(using: .utf8) ?? Data())
        body.append("--\(boundary)--\r\n".data(using: .utf8) ?? Data())
        
        let (data, response) = try await uploadSession.upload(for: request, from: body, delegate: delegate)
        guard let httpRes = response as? HTTPURLResponse else {
            throw ApiError.invalidResponse(statusCode: -1, message: "服务器未响应")
        }
        if httpRes.statusCode == 401 {
            await MainActor.run {
                if SessionManager.shared.token == requestToken {
                    SessionManager.shared.clearSession()
                }
            }
            throw ApiError.unauthorized
        }
        guard (200...299).contains(httpRes.statusCode) else {
            let errorMsg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String ?? "上传失败 (\(httpRes.statusCode))"
            throw ApiError.invalidResponse(statusCode: httpRes.statusCode, message: errorMsg)
        }
        let bodyJson = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        if let code = bodyJson["code"] as? Int, code != 0 {
            let msg = bodyJson["message"] as? String ?? "上传业务处理失败"
            throw ApiError.invalidResponse(statusCode: code, message: msg)
        }
        return bodyJson
    }
    
    public func requestBytes(path: String) async throws -> Data {
        let requestBaseURL = baseURL
        let requestToken = await SessionManager.shared.token ?? ""
        let cacheScopeData = Data("\(requestBaseURL)|\(requestToken)".utf8)
        let cacheScope = SHA256.hash(data: cacheScopeData).map { String(format: "%02x", $0) }.joined()
        let cacheKey = "bytes_" + path + "|scope:" + cacheScope
        let requestCacheGeneration = cacheQueue.sync { cacheGeneration }
        var cachedData: Data? = nil
        
        cacheQueue.sync {
            // Photos change rarely, cache for 24 hours
            if let entry = memoryCache.object(forKey: cacheKey as NSString), Date().timeIntervalSince(entry.savedAt) < 24 * 60 * 60 {
                cachedData = entry.data
            }
        }
        
        if cachedData == nil,
           let diskData = await loadFromDiskCacheAsync(key: cacheKey, ttl: 24 * 60 * 60) {
            cachedData = diskData
            cacheQueue.async(flags: .barrier) {
                self.memoryCache.setObject(CacheEntryObject(data: diskData, savedAt: Date()), forKey: cacheKey as NSString, cost: diskData.count)
                self.memoryKeys.insert(cacheKey)
            }
        }
        
        if let data = cachedData {
            return data
        }
        
        let urlString = requestBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + path
        guard let url = URL(string: urlString) else { throw ApiError.invalidURL }
        var request = URLRequest(url: url, timeoutInterval: 60.0)
        if !requestToken.isEmpty {
            request.setValue("Bearer \(requestToken)", forHTTPHeaderField: "Authorization")
        }
        #if os(iOS)
        let deviceName = await UIDevice.current.name
        request.setValue(deviceName, forHTTPHeaderField: "X-Device-Name")
        #endif
        let (data, response) = try await defaultSession.data(for: request)
        guard let httpRes = response as? HTTPURLResponse else {
            throw ApiError.invalidResponse(statusCode: -1, message: "获取文件失败")
        }
        if httpRes.statusCode == 401 {
            await MainActor.run {
                if SessionManager.shared.token == requestToken {
                    SessionManager.shared.clearSession()
                }
            }
            throw ApiError.unauthorized
        }
        guard (200...299).contains(httpRes.statusCode) else {
            throw ApiError.invalidResponse(statusCode: (response as? HTTPURLResponse)?.statusCode ?? -1, message: "获取文件失败")
        }
        
        cacheQueue.async(flags: .barrier) {
            guard self.cacheGeneration == requestCacheGeneration else { return }
            self.memoryCache.setObject(CacheEntryObject(data: data, savedAt: Date()), forKey: cacheKey as NSString, cost: data.count)
            self.memoryKeys.insert(cacheKey)
        }
        diskQueue.async {
            guard self.cacheQueue.sync(execute: { self.cacheGeneration == requestCacheGeneration }) else { return }
            self.saveToDiskCache(key: cacheKey, data: data)
        }
        
        return data
    }
    
    // MARK: - 工序与设备流转
    public func startEquipmentUsage(planId: Int, stage: Int, portionNo: Int, equipmentCode: String) async throws {
        struct EmptyResponse: Decodable {}
        let body: [String: Any] = [
            "stage": stage,
            "portionNo": portionNo,
            "equipmentCode": equipmentCode,
            "requestId": "ios-\(Int(Date().timeIntervalSince1970 * 1000))"
        ]
        let _: EmptyResponse = try await request(
            path: "/admin/processing-plans/\(planId)/equipment-usages",
            method: "POST",
            body: body
        )
    }
    
    public func startPackaging(planId: Int, usageId: Int, equipmentCode: String) async throws {
        struct EmptyResponse: Decodable {}
        let body: [String: Any] = [
            "equipmentCode": equipmentCode,
            "requestId": "ios-\(Int(Date().timeIntervalSince1970 * 1000))"
        ]
        let _: EmptyResponse = try await request(
            path: "/admin/processing-plans/\(planId)/equipment-usages/\(usageId)/start-packaging",
            method: "POST",
            body: body
        )
    }
    
    public func finishEquipmentUsage(planId: Int, usageId: Int) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(
            path: "/admin/processing-plans/\(planId)/equipment-usages/\(usageId)/finish",
            method: "POST"
        )
    }
    
    public func voidEquipmentUsage(planId: Int, usageId: Int, reason: String) async throws {
        struct EmptyResponse: Decodable {}
        let body: [String: Any] = ["reason": reason]
        let _: EmptyResponse = try await request(
            path: "/admin/processing-plans/\(planId)/equipment-usages/\(usageId)/void",
            method: "POST",
            body: body
        )
    }
    
    public func transferFaultyEquipment(planId: Int, usageId: Int, reason: String, equipmentCode: String) async throws {
        struct EmptyResponse: Decodable {}
        let body: [String: Any] = [
            "reason": reason,
            "equipmentCode": equipmentCode,
            "requestId": "ios-\(Int(Date().timeIntervalSince1970 * 1000))"
        ]
        let _: EmptyResponse = try await request(
            path: "/admin/processing-plans/\(planId)/equipment-usages/\(usageId)/fault-transfer",
            method: "POST",
            body: body
        )
    }
    
    public func completeDispensing(planId: Int, fileName: String, mimeType: String, data: Data, onProgress: ((Double) -> Void)? = nil) async throws {
        _ = try await uploadMultipart(
            path: "/admin/processing-plans/\(planId)/dispensing-complete",
            fieldName: "file",
            fileName: fileName,
            mimeType: mimeType,
            fileData: data,
            category: "dispensing-photo",
            onProgress: onProgress
        )
    }
    
    public func fetchProcessingPhoto(planId: Int, photoId: Int) async throws -> Data {
        return try await requestBytes(path: "/admin/processing-plans/\(planId)/photos/\(photoId)")
    }
    
    public func deleteProcessingPhoto(planId: Int, photoId: Int) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(
            path: "/admin/processing-plans/\(planId)/photos/\(photoId)",
            method: "DELETE"
        )
    }
    
    public func deleteProcessingPlan(id: Int) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(
            path: "/admin/processing-plans/\(id)",
            method: "DELETE"
        )
    }
    
    public func updateProcessingPlan(id: Int, payload: [String: Any]) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(
            path: "/admin/processing-plans/\(id)",
            method: "PUT",
            body: payload
        )
    }
    

    
    // MARK: - 处方管理接口
    public func createPrescription(payload: [String: Any]) async throws -> PrescriptionItem {
        return try await request(path: "/admin/prescriptions", method: "POST", body: payload)
    }
    
    public func updatePrescription(id: Int, payload: [String: Any]) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/prescriptions/\(id)", method: "PUT", body: payload)
    }
    
    public func deletePrescription(id: Int) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/prescriptions/\(id)", method: "DELETE")
    }
    
    public func uploadPrescriptionAttachment(id: Int, fileName: String, mimeType: String, data: Data, onProgress: ((Double) -> Void)? = nil) async throws {
        _ = try await uploadMultipart(
            path: "/admin/prescriptions/\(id)/attachments",
            fieldName: "file",
            fileName: fileName,
            mimeType: mimeType,
            fileData: data,
            category: "prescription-attachment",
            onProgress: onProgress
        )
    }
    
    public func fetchPrescriptionAttachment(id: Int, attachmentId: Int) async throws -> Data {
        return try await requestBytes(path: "/admin/prescriptions/\(id)/attachments/\(attachmentId)")
    }
    
    public func deletePrescriptionAttachment(id: Int, attachmentId: Int) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/prescriptions/\(id)/attachments/\(attachmentId)", method: "DELETE")
    }
    
    // MARK: - 包裹管理接口
    public func createPackage(payload: [String: Any]) async throws -> PackageModel {
        return try await request(path: "/admin/packages", method: "POST", body: payload)
    }
    
    public func updatePackage(id: Int, payload: [String: Any]) async throws -> PackageModel {
        return try await request(path: "/admin/packages/\(id)", method: "PUT", body: payload)
    }
    
    public func deletePackage(id: Int) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/packages/\(id)", method: "DELETE")
    }
    
    // MARK: - 门店调拨接口
    public func createTransfer(payload: [String: Any]) async throws -> TransferModel {
        return try await request(path: "/admin/store-transfers", method: "POST", body: payload)
    }
    
    public func cancelTransfer(id: Int, reason: String) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/store-transfers/\(id)/cancel", method: "POST", body: ["reason": reason])
    }
    
    public func confirmOutbound(id: Int) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/store-transfers/\(id)/confirm-outbound", method: "POST")
    }
    
    public func confirmReturn(transferId: Int, returnId: Int) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/store-transfers/\(transferId)/returns/\(returnId)/confirm", method: "POST")
    }
    
    func cancelTransferReturn(transferId: Int, returnId: Int) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/store-transfers/\(transferId)/returns/\(returnId)", method: "DELETE")
    }
    
    func updateTransferReturn(transferId: Int, returnId: Int, payload: [String: Any]) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/store-transfers/\(transferId)/returns/\(returnId)", method: "PUT", body: payload)
    }
    
    func confirmReturnOld(transferId: Int, returnId: Int) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/store-transfers/\(transferId)/returns/\(returnId)/confirm", method: "POST")
    }
    
    public func addTransferReturns(transferId: Int, payload: [String: Any]) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/store-transfers/\(transferId)/returns", method: "POST", body: payload)
    }
    
    public func fetchTransferStats(storeId: Int? = nil) async throws -> [String: Int] {
        var qp: [String: String]? = nil
        if let s = storeId { qp = ["storeId": "\(s)"] }
        return try await request(path: "/admin/store-transfers/stats", queryParams: qp)
    }
    
    // MARK: - 库存差异接口
    public func registerDifference(payload: [String: Any]) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/product-differences/register", method: "POST", body: payload)
    }
    
    public func writeOffDifference(payload: [String: Any]) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/product-differences/write-off", method: "POST", body: payload)
    }
    
    public func reverseDifference(logId: Int, reason: String) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/product-differences/logs/\(logId)/reverse", method: "POST", body: ["reason": reason])
    }
    
    public func fetchProductCatalog(keyword: String = "", storeId: Int? = nil) async throws -> [DifferenceProductModel] {
        struct Res: Decodable {
            let list: [DifferenceProductModel]?
        }
        var qp: [String: String] = [:]
        if !keyword.isEmpty { qp["keyword"] = keyword }
        if let st = storeId { qp["storeId"] = "\(st)" }
        let r: Res = try await request(path: "/admin/product-catalog", queryParams: qp.isEmpty ? nil : qp)
        return r.list ?? []
    }
    
    // MARK: - E6 导入接口
    public func mergeE6Imports(payload: [String: Any]) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/e6/imports/merge", method: "POST", body: payload)
    }
    
    public func rejectE6Import(id: Int, reason: String) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/e6/imports/\(id)/reject", method: "POST", body: ["reason": reason])
    }
    
    public func revalidateE6Import(id: Int) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/e6/imports/\(id)/revalidate", method: "POST")
    }
    
    // MARK: - 斗谱与货位接口
    public func fetchHerbLocationMatrix(storeId: Int? = nil, keyword: String = "", type: String = "") async throws -> HerbLocationData {
        var qp: [String: String] = [:]
        if let s = storeId { qp["storeId"] = "\(s)" }
        if !keyword.isEmpty { qp["keyword"] = keyword }
        if !type.isEmpty { qp["type"] = type }
        return try await request(path: "/admin/herb-locations/matrix", queryParams: qp)
    }
    
    public func assignHerbLocation(payload: [String: Any]) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/herb-locations/assignments", method: "POST", body: payload)
    }
    
    public func updateHerb(id: Int, payload: [String: Any]) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/herb-locations/herbs/\(id)", method: "PUT", body: payload)
    }
    
    public func moveHerbLocationAssignment(id: Int, payload: [String: Any]) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/herb-locations/assignments/\(id)", method: "PUT", body: payload)
    }
    
    public func deleteHerbLocationAssignment(id: Int) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/herb-locations/assignments/\(id)", method: "DELETE")
    }
    
    // MARK: - 补充接口 (用于替换 Mock 数据)
    public func fetchEquipmentByCode(code: String, storeId: Int? = nil) async throws -> EquipmentModel? {
        struct PagedList: Decodable {
            let list: [EquipmentModel]?
        }
        let isSuperAdmin = await MainActor.run { SessionManager.shared.currentUser?.role == 0 }
        let selectedStoreId = await MainActor.run { storeId ?? SessionManager.shared.selectedStoreId }
        var params: [String: String] = ["keyword": code]
        if isSuperAdmin, let st = selectedStoreId {
            params["storeId"] = "\(st)"
        }
        let res: PagedList = try await request(
            path: "/admin/processing-equipment",
            queryParams: params
        )
        return res.list?.first
    }
    
    public func fetchStocktakingDetail(id: Int, status: String = "", page: Int = 1, pageSize: Int = 20) async throws -> StocktakingModel {
        var qp: [String: String] = ["page": "\(page)", "pageSize": "\(pageSize)"]
        if !status.isEmpty { qp["status"] = status }
        return try await request(path: "/admin/yd-goods-check/\(id)", queryParams: qp)
    }
    
    public func createGoodsCheck(name: String, type: Int = 1, storeId: Int? = nil) async throws {
        var body: [String: Any] = ["checkName": name, "checkType": type]
        if let st = storeId { body["storeId"] = st }
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/yd-goods-check", method: "POST", body: body)
    }
    
    public func fetchGoodsCheckCandidates(checkId: Int, keyword: String = "") async throws -> [StocktakingCandidateModel] {
        var qp: [String: String] = ["page": "1", "pageSize": "50"]
        if !keyword.isEmpty { qp["keyword"] = keyword }
        return try await request(path: "/admin/yd-goods-check/\(checkId)/candidates", queryParams: qp)
    }
    
    public func addGoodsCheckItem(
        checkId: Int,
        productId: Int,
        quantity: Double,
        itemId: Int? = nil,
        locationCode: String? = nil,
        locationName: String? = nil,
        countLocationCode: String? = nil,
        countLocationName: String? = nil,
        batchNo: String? = nil
    ) async throws {
        var body: [String: Any] = ["productId": productId, "firstCountQty": quantity]
        if let itemId = itemId { body["itemId"] = itemId }
        if let loc = locationCode { body["locationCode"] = loc }
        if let locName = locationName { body["locationName"] = locName }
        if let clc = countLocationCode { body["countLocationCode"] = clc }
        if let cln = countLocationName { body["countLocationName"] = cln }
        if let b = batchNo { body["batchNo"] = b }
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/yd-goods-check/\(checkId)/items", method: "POST", body: body)
    }
    
    public func recountGoodsCheckItem(itemId: Int, quantity: Double) async throws {
        let body: [String: Any] = ["recountQty": quantity]
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/yd-goods-check/items/\(itemId)/recount", method: "PUT", body: body)
    }
    
    public func updateGoodsCheckLocation(itemId: Int, locationCode: String?) async throws {
        let trimmed = (locationCode ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let body: [String: Any] = ["countLocationCode": trimmed]
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/yd-goods-check/items/\(itemId)/location", method: "PUT", body: body)
    }
    
    public func finishGoodsCheck(id: Int) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/yd-goods-check/\(id)/finish", method: "POST")
    }
    
    public func fetchE6ImportDetail(id: Int) async throws -> E6ImportItem {
        return try await request(path: "/admin/e6/imports/\(id)")
    }
    
    public func confirmE6Import(id: Int, payload: [String: Any]? = nil) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(
            path: "/admin/e6/imports/\(id)/confirm",
            method: "POST",
            body: payload
        )
    }
    
    public func createProcessingPlan(payload: [String: Any]) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/processing-plans", method: "POST", body: payload)
    }

    public func createProcessingPlanBatch(payload: [String: Any]) async throws {
        struct EmptyResponse: Decodable {}
        let _: EmptyResponse = try await request(path: "/admin/processing-plans/batch", method: "POST", body: payload)
    }

    public func receiveProcessingNotice(id: Int, daysFromToday: Int = 0) async throws {
        struct EmptyResponse: Decodable {}
        let body: [String: Any] = ["processDate": shanghaiDateString(addingDays: daysFromToday)]
        let _: EmptyResponse = try await request(
            path: "/admin/processing-plans/\(id)/receive-notice",
            method: "POST",
            body: body
        )
    }
    
    // MARK: - 基础字典与医生接口
    public func fetchDoctors() async throws -> [DoctorItem] {
        return try await request(path: "/admin/doctors", queryParams: ["page": "1", "pageSize": "100"])
    }
    
    public func fetchProcessTypes() async throws -> [DictionaryItem] {
        return try await fetchDictionaries(type: "ProcessType")
    }
    
    public func fetchDictionaries(type: String) async throws -> [DictionaryItem] {
        do {
            return try await request(path: "/admin/dictionaries", queryParams: ["type": type])
        } catch {
            return []
        }
    }
    
    public func fetchPrescriptionSources() async throws -> [DictionaryItem] {
        return try await fetchDictionaries(type: "PrescriptionSource")
    }
}
