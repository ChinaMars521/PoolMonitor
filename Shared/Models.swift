import Foundation
import Security
import SwiftUI

// MARK: - API Models (CLIProxyAPI v8 Full Control Center)

struct AppSummary: Codable {
    let updatedAt: TimeInterval
    let pool: PoolSummary
    let providerPools: [ProviderPool]?
    let accounts: [SubAccount]
    let tokens: TokenStats
    let server: ServerSnapshot?
    // Absent on existing full-featured management proxies.
    var monitor: MonitorCapabilities? = nil
}

struct MonitorCapabilities: Codable {
    struct Renewal: Codable {
        let lastCheck: TimeInterval?
        let attempts: Int?
        let recovered: Int?
        let pauseUntil: TimeInterval?
    }

    let mode: String
    let accountActions: Bool
    let oauth: Bool
    let recovery: Bool
    let usage: String
    let lastCollection: TimeInterval?
    let skippedRecords: Int?
    let pricesConfigured: Bool?
    let emailVisible: Bool?
    let renewal: Renewal?

    var modeTitle: String { mode == "demo" ? "服务端演示 · 只读" : "CLIProxyAPI v8" }
    var usageTitle: String {
        switch usage {
        case "queue": return "独占队列 · 最长 90 天"
        case "demo": return "示例数据"
        default: return "未开启采集"
        }
    }
}

struct PoolSummary: Codable {
    let healthyCount: Int
    let totalCount: Int
    let capacityWeight: Double?
    let session: PoolWindow?
    let weekly: PoolWindow?
}

struct PoolWindow: Codable, Identifiable {
    let id: String?
    let label: String?
    let remainingPercent: Int
    let usedPercent: Int
    let available: Int
    let total: Int
    let nextResetAt: TimeInterval?
    let nextRefillPercent: Int
    let paceRemainingPercent: Int?

    var stableId: String { id ?? label ?? "\(remainingPercent)-\(total)" }
}

struct ProviderPool: Codable, Identifiable {
    var id: String { provider }
    let provider: String
    let displayName: String
    let healthyCount: Int
    let totalCount: Int
    let capacityWeight: Double?
    let groups: [ProviderQuotaGroup]
}

struct ProviderQuotaGroup: Codable, Identifiable {
    var id: String { groupName }
    let groupName: String
    let description: String
    let windows: [PoolWindow]
}

struct AccountQuotaGroup: Codable, Identifiable {
    var id: String { groupName }
    let groupName: String
    let description: String
    let windows: [AccountQuotaWindow]
}

struct AccountQuotaWindow: Codable, Identifiable {
    let id: String
    let label: String
    let remainingPercent: Int
    let usedPercent: Int
    let resetAt: TimeInterval?
    let paceRemainingPercent: Int?
}

struct RecentTrafficBucket: Codable, Identifiable {
    var id: String { time }
    let time: String
    let success: Int
    let failed: Int
}

struct CredentialCooldown: Codable, Identifiable {
    var id: String { "\(model)-\(until)" }
    let model: String
    let until: String
    let reason: String
}

struct SubAccount: Codable, Identifiable {
    let id: String
    let name: String
    let email: String
    let provider: String
    let plan: String
    let disabled: Bool
    let healthy: Bool
    let error: String?
    let session: AccountWindow?
    let weekly: AccountWindow?
    let quotaGroups: [AccountQuotaGroup]?
    let subscriptionStart: TimeInterval?
    let subscriptionUntil: TimeInterval?

    // Rich CLIProxyAPI v8 telemetry fields
    let authIndex: String?
    let status: String?
    let statusMessage: String?
    let unavailable: Bool?
    let quotaBlocked: Bool?
    let requiresSignIn: Bool?
    let successCount: Int?
    let failedCount: Int?
    let recentRequests: [RecentTrafficBucket]?
    let cooldowns: [CredentialCooldown]?
    let accessTokenExpiresAt: String?
    let lastRefresh: String?
    let createdAt: String?
    let updatedAt: String?
    let renewalState: String?
    let renewalVerified: Bool?
    let inferenceVerified: Bool?
    let projectId: String?
    let priority: Int?
    let prefix: String?
    let proxyUrl: String?
    var canRefresh: Bool? = nil
    var canAuthorize: Bool? = nil
}

struct AccountWindow: Codable {
    let remainingPercent: Int
    let usedPercent: Int
    let resetAt: TimeInterval?
    let paceRemainingPercent: Int?
}

struct AccountDetailPayload: Codable {
    let id: String
    let models: [String]
    let quotaGroups: [AccountQuotaGroup]
    let quotaError: String?
}

struct TokenStats: Codable {
    let today: TokenPeriod
    let week: TokenPeriod
    let month: TokenPeriod
    let allTime: TokenPeriod
    let byModel: [ModelUsage]
    let byAccount: [AccountUsage]
    let timeline: [TimelineBucket]?
    let recentRequests: [RequestRecord]?

    // Default export. Sharing request-level records requires a separate confirmation.
    var shareableTotals: [String: TokenPeriod] {
        ["today": today, "week": week, "month": month, "allTime": allTime]
    }
}

struct TokenPeriod: Codable {
    let requests: Int
    let successRequests: Int
    let input: Int
    let output: Int
    let reasoning: Int
    let cached: Int
    let total: Int
    let estimatedCostUsd: Double?
    let savedCostUsd: Double?

    var failedRequests: Int { max(0, requests - successRequests) }
    var uncachedInput: Int { max(0, input - cached) }

    var cacheHitRate: Double {
        guard input > 0 else { return 0 }
        return min(100.0, Double(cached) / Double(input) * 100.0)
    }

    var successRate: Double {
        guard requests > 0 else { return 100.0 }
        return min(100.0, Double(successRequests) / Double(requests) * 100.0)
    }
}

struct ModelUsage: Codable, Identifiable {
    var id: String { model }
    let model: String
    let requests: Int
    let input: Int
    let output: Int
    let reasoning: Int
    let cached: Int
    let total: Int
    let estimatedCostUsd: Double?
    let savedCostUsd: Double?

    var cacheHitRate: Double {
        guard input > 0 else { return 0 }
        return min(100.0, Double(cached) / Double(input) * 100.0)
    }
}

struct AccountUsage: Codable, Identifiable {
    var id: String { email }
    let account: String
    let email: String
    let requests: Int
    let input: Int
    let output: Int
    let cached: Int
    let total: Int
    let estimatedCostUsd: Double?
}

struct TimelineBucket: Codable, Identifiable {
    var id: String { "\(bucket)::\(model)" }
    let bucket: String
    let model: String
    let total: Int
    let requests: Int
}

struct RequestRecord: Codable, Identifiable {
    let id: String
    let tsMs: Int64
    let account: String
    let provider: String
    let model: String
    let failed: Bool
    let input: Int
    let output: Int
    let reasoning: Int
    let cached: Int
    let total: Int
    let estimatedCostUsd: Double?

    var uncachedInput: Int { max(0, input - cached) }
    var cacheHitRate: Double {
        guard input > 0 else { return 0 }
        return min(100.0, Double(cached) / Double(input) * 100.0)
    }
}

struct ProviderKeyEntry: Codable, Identifiable, Equatable {
    var id: String { "\(apiKey)-\(weight)" }
    var apiKey: String
    var proxyUrl: String
    var weight: Int
}

struct UpstreamProviderGroup: Codable, Identifiable, Equatable {
    var id: String { "\(name)-\(baseUrl)" }
    var name: String
    var baseUrl: String
    var prefix: String
    var priority: Int
    var disabled: Bool
    var keys: [ProviderKeyEntry]
}

struct ServerSnapshot: Codable {
    let version: String
    let buildDate: String
    let commit: String
    let latestVersion: String
    let port: Int
    let routingStrategy: String
    let sessionAffinity: Bool
    let sessionAffinitySubagents: Bool?
    let forceModelPrefix: Bool?
    let requestRetry: Int
    let maxRetryInterval: Int?
    let disableCooling: Bool
    let saveCooldownStatus: Bool?
    let proxyUrl: String?
    let passthroughHeaders: Bool?
    let bootstrapRetries: Int?
    let debug: Bool
    let loggingToFile: Bool
    let requestLog: Bool
    let usageStatsEnabled: Bool
    let codexApplyPatch: Bool?
    let codexMultiAgentV2: Bool?
    let codexWsCompression: Bool?
    let codexDisableCloaking: Bool?
    let claudeShowCommentary: Bool?
    let claudeDisableCloak: Bool?
    let claudeServerFallback: Bool?
    let codexVideo: Bool?
    let disableImageGen: Bool?
    let apiKeys: [String]
    let models: [String]
    let plugins: [PluginEntry]
    let providers: [String: [UpstreamProviderGroup]]?
    let totalCredentials: Int

    var hasUpdate: Bool {
        !latestVersion.isEmpty && latestVersion != version
    }

    var proxyHostBase: String {
        let raw = SharedStore.shared.serverURL
        if let comps = URLComponents(string: raw), let scheme = comps.scheme, let host = comps.host {
            return "\(scheme)://\(host):\(port)"
        }
        return "https://pool.example.com"
    }

    var totalUpstreamGroups: Int {
        (providers ?? [:]).values.reduce(0) { $0 + $1.count }
    }
}

struct PluginEntry: Codable, Identifiable {
    let id: String
    let name: String
    let version: String
    let enabled: Bool
    let description: String
    let tags: [String]
}

struct PluginStoreSource: Codable, Identifiable {
    let id: String
    let name: String
}

struct PluginStoreItem: Codable, Identifiable {
    let storeId: String
    let sourceId: String
    let sourceName: String
    let id: String
    let name: String
    let author: String
    let version: String
    let description: String
    let tags: [String]
    let repository: String
    let installed: Bool
    let installedVersion: String
    let enabled: Bool
    let effectiveEnabled: Bool
    let registered: Bool
    let updateAvailable: Bool

    var uniqueKey: String { storeId.isEmpty ? "\(sourceId)/\(id)" : storeId }
}

struct PluginStorePayload: Codable {
    let pluginsEnabled: Bool
    let sources: [PluginStoreSource]
    let plugins: [PluginStoreItem]
}

struct PluginInstallResponse: Codable {
    let ok: Bool?
    let restarted: Bool?
    let restartRequired: Bool?
    let summary: AppSummary?
    let error: String?
}

struct ModelTestResult: Codable, Identifiable {
    var id: String { model }
    let ok: Bool
    let model: String
    let statusCode: Int
    let latencyMs: Int
    let preview: String
    let error: String?
}

struct ServerUpdateStatus: Codable {
    let currentVersion: String
    let latestVersion: String
    let hasUpdate: Bool
    let releaseTag: String
    let publishedAt: String
    let releaseNotes: String
    let assetName: String
    let assetSize: Int
    let updating: Bool
    let stage: String
    let message: String
    let lastError: String?
    let lastUpdatedAt: TimeInterval
}

struct LogsPayload: Codable {
    let lines: [String]
    let loggingToFile: Bool
    let requestLog: Bool
    let debug: Bool
    let error: String?
}

struct YamlPayload: Codable {
    let yaml: String
    let etag: String?
    let rawYaml: String?
}

struct ActionResponse: Codable {
    let ok: Bool?
    let summary: AppSummary?
    let error: String?
}

struct OAuthStartResponse: Codable {
    let status: String?
    let url: String?
    let state: String?
    let user_code: String?
    let flow: String?
    let error: String?
}

// MARK: - Appearance Preference

enum AppAppearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// MARK: - Formatting Helpers

enum PoolFormat {
    static func tokens(_ value: Int) -> String {
        let v = Double(max(0, value))
        if v >= 1_000_000_000 {
            return String(format: "%.2fB", v / 1_000_000_000)
        } else if v >= 1_000_000 {
            return String(format: "%.2fM", v / 1_000_000)
        } else if v >= 1_000 {
            return String(format: "%.1fK", v / 1_000)
        } else {
            return "\(Int(v))"
        }
    }

    static func usd(_ value: Double?) -> String {
        guard let value else { return "未计价" }
        let v = max(0, value)
        if v >= 100 { return String(format: "$%.1f", v) }
        if v >= 1 { return String(format: "$%.2f", v) }
        if v >= 0.01 { return String(format: "$%.3f", v) }
        return v > 0 ? String(format: "$%.4f", v) : "$0.00"
    }

    static func percent1(_ value: Double) -> String {
        if value >= 99.95 || value <= 0.05 {
            return "\(Int(value.rounded()))%"
        }
        return String(format: "%.1f%%", value)
    }

    static func resetCountdown(resetAt: TimeInterval?, now: Date = Date()) -> String {
        guard let resetAt else { return "未消耗" }
        let sec = Int(resetAt - now.timeIntervalSince1970)
        if sec <= 0 { return "即将恢复" }
        let days = sec / 86400
        let hours = (sec % 86400) / 3600
        let mins = (sec % 3600) / 60
        if days > 0 {
            return "\(days)天\(hours)小时后"
        } else if hours > 0 {
            return "\(hours)小时\(mins)分后"
        } else {
            return "\(max(1, mins))分钟后"
        }
    }

    static func resetClock(resetAt: TimeInterval?) -> String? {
        guard let resetAt else { return nil }
        let date = Date(timeIntervalSince1970: resetAt)
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = Calendar.current.isDateInToday(date) ? "今天 HH:mm" : "MM/dd HH:mm"
        return df.string(from: date)
    }

    static func paceBadge(remaining: Int, paceRemaining: Int?) -> (text: String, tint: Color)? {
        guard let pace = paceRemaining else { return nil }
        let delta = remaining - pace
        if delta >= 12 {
            return ("充裕 · 低于均速", PoolPalette.greenText)
        } else if delta <= -15 {
            return ("消耗偏快", PoolPalette.amber)
        } else {
            return ("正常节奏", PoolPalette.blue)
        }
    }

    static func updatedTime(_ ts: TimeInterval) -> String {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df.string(from: Date(timeIntervalSince1970: ts))
    }

    static func recordTime(_ tsMs: Int64) -> String {
        let date = Date(timeIntervalSince1970: Double(tsMs) / 1000.0)
        let df = DateFormatter()
        df.dateFormat = Calendar.current.isDateInToday(date) ? "HH:mm:ss" : "MM/dd HH:mm"
        return df.string(from: date)
    }

    static func isoShort(_ iso: String?) -> String {
        guard let iso, !iso.isEmpty else { return "—" }
        let cleaned = iso.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: cleaned) {
            let df = DateFormatter()
            df.dateFormat = "MM/dd HH:mm"
            return df.string(from: d)
        }
        return String(iso.prefix(16))
    }

    static func maskKey(_ key: String) -> String {
        guard key.count > 12 else { return String(repeating: "•", count: max(4, key.count)) }
        return "••••••••"
    }

    static func routingLabel(_ strategy: String) -> String {
        switch strategy.lowercased() {
        case "fill-first": return "优先填满"
        case "round-robin": return "轮询均衡"
        case "weighted-round-robin": return "加权轮询"
        default: return strategy
        }
    }

    static func renewalLabel(_ state: String?) -> String {
        switch (state ?? "").lowercased() {
        case "renewal_verified": return "续签已验证"
        case "awaiting_first_renewal": return "待首次续签"
        case "failed", "error": return "续签失败"
        case "": return "正常"
        default: return state ?? "正常"
        }
    }

    static func subscriptionRemaining(until: TimeInterval?, now: Date = Date()) -> (short: String, detail: String, tint: Color)? {
        guard let until else { return nil }
        let sec = Int(until - now.timeIntervalSince1970)
        if sec <= 0 {
            return ("已过期", "订阅已到期", PoolPalette.rose)
        }
        let days = sec / 86400
        let hours = (sec % 86400) / 3600
        let tint: Color = days <= 2 ? PoolPalette.rose : (days <= 7 ? PoolPalette.amber : PoolPalette.greenText)
        if days > 0 {
            return ("剩 \(days) 天", "剩余 \(days) 天 \(hours) 小时", tint)
        } else {
            let h = max(1, hours)
            return ("剩 \(h)h", "剩余 \(h) 小时", PoolPalette.rose)
        }
    }

    static func subscriptionDate(until: TimeInterval?, includeTime: Bool = false) -> String? {
        guard let until else { return nil }
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = includeTime ? "yyyy/MM/dd HH:mm" : "MM/dd"
        return df.string(from: Date(timeIntervalSince1970: until))
    }

    static func subscriptionProgress(start: TimeInterval?, until: TimeInterval?, now: Date = Date()) -> Int? {
        guard let until else { return nil }
        let nowTs = now.timeIntervalSince1970
        if until <= nowTs { return 0 }
        let span: TimeInterval
        if let start, until > start {
            span = until - start
        } else {
            span = 30 * 86400 // Default 30-day billing cycle
        }
        let ratio = max(0, min(1, (until - nowTs) / span))
        return Int((ratio * 100.0).rounded())
    }
}

// MARK: - Local connection and read-only demonstration

enum PoolAPIError: LocalizedError {
    case invalidURL, missingKey, secureStorage, sampleMode, decodingFailed, changedConnection
    case httpStatus(Int)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "请输入可信的 HTTPS 管理代理基础地址，不要包含账号、查询参数或片段。"
        case .missingKey: return "请在控制台的系统页填写管理密钥。"
        case .secureStorage: return "无法访问钥匙串，请检查签名和应用组。"
        case .sampleMode: return "离线示例仅供查看。请先在控制台连接自己的服务器。"
        case .decodingFailed: return "返回数据与 PoolMonitor 摘要格式不匹配。"
        case .changedConnection: return "连接已切换，请重新刷新。"
        case .httpStatus(let status): return "服务器返回 HTTP \(status)"
        }
    }
}

struct ManagementConnection: Codable, Equatable {
    let base: String
    let key: String

    init(base: String, key: String) throws {
        let address = base.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: address),
              components.scheme?.lowercased() == "https",
              components.host?.isEmpty == false, components.user == nil,
              components.password == nil, components.query == nil, components.fragment == nil,
              !address.contains("\\"), !address.contains(where: \.isWhitespace),
              !address.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              (1...65535).contains(components.port ?? 443), let url = components.url
        else { throw PoolAPIError.invalidURL }
        let secret = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !secret.isEmpty, secret.utf8.allSatisfy({ (33...126).contains($0) })
        else { throw PoolAPIError.missingKey }
        self.base = url.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.key = secret
    }

    func request(_ path: String, method: String = "GET", body: [String: Any]? = nil) throws -> URLRequest {
        guard path.hasPrefix("/app/"), let url = URL(string: base + path) else {
            throw PoolAPIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return request
    }
}

enum OfflineSample {
    static func load(from url: URL? = Bundle.main.url(forResource: "summary", withExtension: "json"),
                     now: Date = Date()) throws -> AppSummary {
        guard let url, url.isFileURL,
              var doc = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any],
              let ts = doc["updatedAt"] as? Double,
              var tokens = doc["tokens"] as? [String: Any],
              var records = tokens["recentRequests"] as? [[String: Any]],
              var pool = doc["pool"] as? [String: Any] else { throw PoolAPIError.decodingFailed }
        let delta = now.timeIntervalSince1970 - ts
        doc["updatedAt"] = now.timeIntervalSince1970
        for i in records.indices {
            if let ms = records[i]["tsMs"] as? Int64 { records[i]["tsMs"] = ms + Int64(delta * 1000) }
        }
        tokens["recentRequests"] = records
        doc["tokens"] = tokens
        for key in ["session", "weekly"] {
            if var window = pool[key] as? [String: Any], let reset = window["nextResetAt"] as? Double {
                window["nextResetAt"] = reset + delta
                pool[key] = window
            }
        }
        doc["pool"] = pool
        return try JSONDecoder().decode(AppSummary.self, from: JSONSerialization.data(withJSONObject: doc))
    }
}

private extension PoolWindow {
    var numericWindow: PoolWindow {
        PoolWindow(id: nil, label: nil, remainingPercent: remainingPercent, usedPercent: usedPercent,
                   available: available, total: total, nextResetAt: nextResetAt,
                   nextRefillPercent: nextRefillPercent, paceRemainingPercent: paceRemainingPercent)
    }
}

extension AppSummary {
    // Offline widget fallback holds only aggregate counters and quota windows.
    // Account names, per-request history, endpoint info and provider keys stay out.
    var widgetCache: AppSummary {
        let totals = PoolSummary(healthyCount: pool.healthyCount, totalCount: pool.totalCount,
                                 capacityWeight: pool.capacityWeight, session: pool.session?.numericWindow,
                                 weekly: pool.weekly?.numericWindow)
        return AppSummary(updatedAt: updatedAt, pool: totals, providerPools: nil, accounts: [],
                   tokens: TokenStats(today: tokens.today, week: tokens.week, month: tokens.month,
                                      allTime: tokens.allTime, byModel: [], byAccount: [],
                                      timeline: nil, recentRequests: nil), server: nil)
    }
}

final class SharedStore {
    static let shared = SharedStore()

    private let cacheKey = "poolmonitor.aggregate.v1"
    private let appearanceKey = "poolmonitor.appearance"
    private let sampleKey = "poolmonitor.demo"
    private let defaults: UserDefaults
    private let appGroup: String?
    private let bundle: String

    private init() {
        let identifier = Bundle.main.bundleIdentifier ?? "com.example.poolmonitor"
        bundle = identifier.hasSuffix(".widget") ? String(identifier.dropLast(7)) : identifier
        let group = "group." + bundle
        if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil,
           let suite = UserDefaults(suiteName: group) {
            appGroup = group
            defaults = suite
        } else {
            appGroup = nil
            defaults = .standard
        }
    }

    private var query: [String: Any] {
        var fields: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: bundle + ".management",
            kSecAttrAccount as String: "connection",
            kSecUseDataProtectionKeychain as String: true
        ]
        if let appGroup { fields[kSecAttrAccessGroup as String] = appGroup }
        return fields
    }

    var isDemo: Bool { defaults.bool(forKey: sampleKey) }
    var connection: ManagementConnection? {
        guard !isDemo else { return nil }
        var fields = query
        fields[kSecReturnData as String] = true
        fields[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(fields as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let saved = try? JSONDecoder().decode(ManagementConnection.self, from: data) else { return nil }
        return try? ManagementConnection(base: saved.base, key: saved.key)
    }
    var serverURL: String { connection?.base ?? "" }

    func configure(base: String, key: String) throws {
        let value = try ManagementConnection(base: base, key: key)
        let attributes: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(value),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        var result = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if result == errSecItemNotFound {
            result = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
        }
        guard result == errSecSuccess else { throw PoolAPIError.secureStorage }
        defaults.removeObject(forKey: cacheKey)
        defaults.removeObject(forKey: sampleKey)
    }

    func startDemo() {
        defaults.removeObject(forKey: cacheKey)
        defaults.set(true, forKey: sampleKey)
    }

    func resetToDefaults() throws {
        // An offline preview can run without a provisioning profile or Keychain access.
        if !isDemo {
            let result = SecItemDelete(query as CFDictionary)
            guard result == errSecSuccess || result == errSecItemNotFound else { throw PoolAPIError.secureStorage }
        }
        defaults.removeObject(forKey: sampleKey)
        defaults.removeObject(forKey: cacheKey)
    }

    var appearance: AppAppearance {
        get { AppAppearance(rawValue: defaults.string(forKey: appearanceKey) ?? "") ?? .system }
        set { defaults.set(newValue.rawValue, forKey: appearanceKey) }
    }

    func saveSummary(_ summary: AppSummary) {
        guard !isDemo, let data = try? JSONEncoder().encode(summary.widgetCache) else { return }
        defaults.set(data, forKey: cacheKey)
    }

    func loadCachedSummary() -> AppSummary? {
        if isDemo { return try? OfflineSample.load() }
        guard let data = defaults.data(forKey: cacheKey) else { return nil }
        return try? JSONDecoder().decode(AppSummary.self, from: data)
    }
}

private final class RedirectBlocker: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

final class PoolAPI {
    static let shared = PoolAPI()
    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 35
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.urlCache = nil
        cfg.httpCookieStorage = nil
        cfg.urlCredentialStorage = nil
        self.session = URLSession(configuration: cfg, delegate: RedirectBlocker(), delegateQueue: nil)
    }

    func makeRequest(path: String, method: String = "GET", body: [String: Any]? = nil) throws -> URLRequest {
        let store = SharedStore.shared
        guard !store.isDemo else { throw PoolAPIError.sampleMode }
        guard let current = store.connection else { throw PoolAPIError.missingKey }
        return try current.request(path, method: method, body: body)
    }

    private func send<T: Decodable>(_ req: URLRequest, as type: T.Type) async throws -> T {
        let (data, response) = try await session.data(for: req)
        guard let current = SharedStore.shared.connection,
              req.url?.absoluteString.hasPrefix(current.base + "/app/") == true,
              req.value(forHTTPHeaderField: "Authorization") == "Bearer \(current.key)" else {
            throw PoolAPIError.changedConnection
        }
        guard let http = response as? HTTPURLResponse else { throw PoolAPIError.decodingFailed }
        guard (200..<300).contains(http.statusCode) else { throw PoolAPIError.httpStatus(http.statusCode) }
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw PoolAPIError.decodingFailed }
    }

    func fetchSummary(fresh: Bool = false) async throws -> AppSummary {
        if SharedStore.shared.isDemo { return try OfflineSample.load() }
        let req = try makeRequest(path: fresh ? "/app/summary?fresh=1" : "/app/summary")
        let summary = try await send(req, as: AppSummary.self)
        SharedStore.shared.saveSummary(summary)
        return summary
    }

    func fetchAccountDetail(id: String) async throws -> AccountDetailPayload {
        let enc = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id
        let req = try makeRequest(path: "/app/accounts/detail?id=\(enc)")
        return try await send(req, as: AccountDetailPayload.self)
    }

    func updateAccountFields(id: String, priority: Int, prefix: String, proxyUrl: String) async throws -> ActionResponse {
        let req = try makeRequest(
            path: "/app/accounts/fields",
            method: "POST",
            body: ["id": id, "priority": priority, "prefix": prefix, "proxy_url": proxyUrl]
        )
        let res = try await send(req, as: ActionResponse.self)
        if let s = res.summary { SharedStore.shared.saveSummary(s) }
        return res
    }

    func testModel(_ modelId: String) async throws -> ModelTestResult {
        let req = try makeRequest(path: "/app/models/test", method: "POST", body: ["model": modelId])
        return try await send(req, as: ModelTestResult.self)
    }

    func fetchUpdateStatus(fresh: Bool = false) async throws -> ServerUpdateStatus {
        let req = try makeRequest(path: fresh ? "/app/server/update-status?fresh=1" : "/app/server/update-status")
        return try await send(req, as: ServerUpdateStatus.self)
    }

    func triggerServerUpdate(force: Bool = false) async throws -> ServerUpdateStatus {
        let req = try makeRequest(path: "/app/server/update", method: "POST", body: ["force": force])
        return try await send(req, as: ServerUpdateStatus.self)
    }

    func fetchPluginStore() async throws -> PluginStorePayload {
        let req = try makeRequest(path: "/app/plugins/store")
        return try await send(req, as: PluginStorePayload.self)
    }

    func installPlugin(id: String, sourceId: String, version: String? = nil) async throws -> PluginInstallResponse {
        var body: [String: Any] = ["id": id, "sourceId": sourceId]
        if let version, !version.isEmpty { body["version"] = version }
        var req = try makeRequest(path: "/app/plugins/install", method: "POST", body: body)
        req.timeoutInterval = 95
        let res = try await send(req, as: PluginInstallResponse.self)
        if let s = res.summary { SharedStore.shared.saveSummary(s) }
        return res
    }

    func togglePlugin(id: String, enabled: Bool) async throws -> ActionResponse {
        let req = try makeRequest(path: "/app/plugins/toggle", method: "POST", body: ["id": id, "enabled": enabled])
        let res = try await send(req, as: ActionResponse.self)
        if let s = res.summary { SharedStore.shared.saveSummary(s) }
        return res
    }

    func deletePlugin(id: String) async throws -> ActionResponse {
        let req = try makeRequest(path: "/app/plugins/delete", method: "POST", body: ["id": id])
        let res = try await send(req, as: ActionResponse.self)
        if let s = res.summary { SharedStore.shared.saveSummary(s) }
        return res
    }

    func restartServer() async throws -> ActionResponse {
        let req = try makeRequest(path: "/app/server/restart", method: "POST", body: [:])
        let res = try await send(req, as: ActionResponse.self)
        if let s = res.summary { SharedStore.shared.saveSummary(s) }
        return res
    }

    func saveProviders(family: String, groups: [UpstreamProviderGroup]) async throws -> ActionResponse {
        let encoded = groups.map { g -> [String: Any] in
            [
                "name": g.name,
                "baseUrl": g.baseUrl,
                "prefix": g.prefix,
                "priority": g.priority,
                "disabled": g.disabled,
                "keys": g.keys.map { ["apiKey": $0.apiKey, "proxyUrl": $0.proxyUrl, "weight": $0.weight] },
            ]
        }
        let req = try makeRequest(
            path: "/app/providers/save",
            method: "POST",
            body: ["family": family, "groups": encoded]
        )
        let res = try await send(req, as: ActionResponse.self)
        if let s = res.summary { SharedStore.shared.saveSummary(s) }
        return res
    }

    func fetchLogs(limit: Int = 250) async throws -> LogsPayload {
        let req = try makeRequest(path: "/app/logs?limit=\(limit)")
        return try await send(req, as: LogsPayload.self)
    }

    func clearLogs() async throws -> ActionResponse {
        let req = try makeRequest(path: "/app/logs/clear", method: "POST", body: [:])
        return try await send(req, as: ActionResponse.self)
    }

    func fetchConfigYaml(includeRaw: Bool = false) async throws -> YamlPayload {
        let req = try makeRequest(path: includeRaw ? "/app/config/yaml?raw=1" : "/app/config/yaml")
        return try await send(req, as: YamlPayload.self)
    }

    func saveConfigYaml(content: String, etag: String) async throws -> ActionResponse {
        let req = try makeRequest(path: "/app/config/yaml", method: "POST", body: ["content": content, "etag": etag])
        let res = try await send(req, as: ActionResponse.self)
        if let s = res.summary { SharedStore.shared.saveSummary(s) }
        return res
    }

    func updateConfig(path: String, value: Any) async throws -> ActionResponse {
        let req = try makeRequest(path: "/app/config/update", method: "POST", body: ["path": path, "value": value])
        let res = try await send(req, as: ActionResponse.self)
        if let s = res.summary { SharedStore.shared.saveSummary(s) }
        return res
    }

    func toggleAccount(id: String, disabled: Bool) async throws -> ActionResponse {
        let req = try makeRequest(path: "/app/accounts/toggle", method: "POST", body: ["id": id, "disabled": disabled])
        let res = try await send(req, as: ActionResponse.self)
        if let s = res.summary { SharedStore.shared.saveSummary(s) }
        return res
    }

    func deleteAccount(id: String) async throws -> ActionResponse {
        let req = try makeRequest(path: "/app/accounts/delete", method: "POST", body: ["id": id])
        let res = try await send(req, as: ActionResponse.self)
        if let s = res.summary { SharedStore.shared.saveSummary(s) }
        return res
    }

    func refreshAccount(id: String) async throws -> ActionResponse {
        let req = try makeRequest(path: "/app/accounts/refresh", method: "POST", body: ["id": id])
        let res = try await send(req, as: ActionResponse.self)
        if let s = res.summary { SharedStore.shared.saveSummary(s) }
        return res
    }

    func resetAccountCooldown(id: String) async throws -> ActionResponse {
        let req = try makeRequest(path: "/app/accounts/cooldown-reset", method: "POST", body: ["id": id])
        let res = try await send(req, as: ActionResponse.self)
        if let s = res.summary { SharedStore.shared.saveSummary(s) }
        return res
    }

    func startOAuth(provider: String, target: String? = nil) async throws -> OAuthStartResponse {
        var fields = ["provider": provider]
        if let target { fields["id"] = target }
        let req = try makeRequest(path: "/app/oauth/start", method: "POST", body: fields)
        return try await send(req, as: OAuthStartResponse.self)
    }

    func submitOAuthCallback(provider: String, redirectURL: String) async throws -> ActionResponse {
        let req = try makeRequest(path: "/app/oauth/callback", method: "POST", body: ["provider": provider, "redirectUrl": redirectURL])
        let res = try await send(req, as: ActionResponse.self)
        if let s = res.summary { SharedStore.shared.saveSummary(s) }
        return res
    }
}
