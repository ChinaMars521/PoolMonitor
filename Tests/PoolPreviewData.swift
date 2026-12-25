import Foundation
import SwiftUI

// Local render host. Use the production dashboard with a synthetic, offline model.

@MainActor
final class PoolViewModel: ObservableObject {
    var testMenu: Binding<Bool>?
    var tabState: [AppTab: UUID] = [:]
    @Published var regions = PoolRegions()
    @Published var size = CGSize(width: 670, height: 952)
    @Published var compact = false
    @Published var textSize = DynamicTypeSize.large
    @Published var scheme = ColorScheme.dark
    let summary: AppSummary? = PoolPreviewData.summary
    var modelTests: [String: ModelTestResult] = [:]
    var errorMessage: String?
    var inspectedAccount: SubAccount?
    var isLoading = false, isHealthChecking = false, showUpdateSheet = false
    @Published var selectedTab = AppTab.dashboard
    @Published var consoleTab = 0
    func runQuickHealthCheck() async {}
    func refresh(fresh: Bool) async {}
    func copy(_ value: String, label: String) {}
}

private struct PreviewRegionsKey: EnvironmentKey { static let defaultValue = PoolRegions() }
extension EnvironmentValues {
    var poolPreviewRegions: PoolRegions {
        get { self[PreviewRegionsKey.self] }
        set { self[PreviewRegionsKey.self] = newValue }
    }
}

enum PoolPreviewData {
    /// Synthetic rows, so the dashboard, menu badges and charts can be exercised offline.
    static var summary: AppSummary {
        let sample = PoolTimelineProvider.sampleSummary
        let server = try! JSONDecoder().decode(ServerSnapshot.self, from: Data(#"""
        {
            "version": "8.1.36", "buildDate": "", "commit": "", "latestVersion": "", "port": 8317,
            "routingStrategy": "fill-first", "sessionAffinity": true, "requestRetry": 1,
            "disableCooling": false, "debug": false, "loggingToFile": false, "requestLog": false,
            "usageStatsEnabled": true, "apiKeys": [], "plugins": [], "totalCredentials": 4,
            "models": ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l",
                       "m", "n", "o", "p", "q", "r", "s", "t", "u"]
        }
        """#.utf8))
        let periods = sample.tokens
        let models = ["sample-pro", "sample-mini"].enumerated().map { i, model in
            ModelUsage(model: model, requests: 920 / (i + 1), input: 40_000_000, output: 45_700,
                       reasoning: 3_500, cached: 35_000_000, total: 78_000_000 / (i + 1),
                       estimatedCostUsd: 19.0, savedCostUsd: 21.9)
        }
        let accounts = sample.accounts.enumerated().map { i, account in
            AccountUsage(account: account.name, email: account.name + "@example.com", requests: 120 / (i + 1),
                         input: 4_000_000, output: 81_000, cached: 3_450_000,
                         total: 14_000_000 / (i + 1), estimatedCostUsd: 4.12)
        }
        let timeline = [83, 52, 11, 11, 6, 9, 22, 2].enumerated().map { i, n in
            TimelineBucket(bucket: String(format: "%02d:00", 7 + 2 * i), model: "sample-pro",
                           total: n * 125_000, requests: n)
        }
        let stats = TokenStats(today: periods.today, week: periods.week, month: periods.month,
                               allTime: periods.allTime, byModel: models, byAccount: accounts,
                               timeline: timeline, recentRequests: periods.recentRequests)
        return AppSummary(updatedAt: sample.updatedAt, pool: sample.pool, providerPools: sample.providerPools,
                          accounts: sample.accounts, tokens: stats, server: server)
    }
}
