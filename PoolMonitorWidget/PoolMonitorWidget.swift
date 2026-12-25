import SwiftUI
import WidgetKit
import AppIntents

// MARK: - Interactive Widget Refresh Intent (iOS 17+)

struct RefreshPoolWidgetIntent: AppIntent {
    static var title: LocalizedStringResource = "刷新总池额度"
    static var description = IntentDescription("立即从 CLIProxyAPI 服务器拉取最新总池额度与 Token 用量")

    func perform() async throws -> some IntentResult {
        _ = try? await PoolAPI.shared.fetchSummary(fresh: true)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

// MARK: - Timeline Entry & Fast Auto-Refresh Provider

struct PoolWidgetEntry: TimelineEntry {
    let date: Date
    let summary: AppSummary?
    let error: String?
}

struct PoolTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> PoolWidgetEntry {
        PoolWidgetEntry(date: Date(), summary: Self.sampleSummary, error: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (PoolWidgetEntry) -> Void) {
        let summary = context.isPreview ? Self.sampleSummary : SharedStore.shared.loadCachedSummary()
        completion(PoolWidgetEntry(date: Date(), summary: summary, error: nil))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PoolWidgetEntry>) -> Void) {
        Task {
            let summary: AppSummary?
            let message: String?
            let refreshInterval: TimeInterval
            do {
                summary = try await PoolAPI.shared.fetchSummary(fresh: false)
                message = nil
                refreshInterval = 300
            } catch {
                summary = SharedStore.shared.loadCachedSummary()
                message = summary == nil ? error.localizedDescription : nil
                refreshInterval = 180
            }
            let now = Date()
            var entries = [PoolWidgetEntry(date: now, summary: summary, error: message)]
            if let summary, [.systemSmall, .systemMedium, .systemLarge].contains(context.family) {
                // Clear highlights even if WidgetKit delays the next network refresh.
                let activity = WidgetAccountActivity(summary: summary, at: now)
                for expiry in activity.visibleExpirations {
                    entries.append(PoolWidgetEntry(date: expiry, summary: summary, error: nil))
                }
            }
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(refreshInterval))))
        }
    }

    static var sampleSummary: AppSummary {
        let now = Date().timeIntervalSince1970
        func sampleAccount(_ name: String, _ plan: String, _ session: Int, _ weekly: Int) -> SubAccount {
            SubAccount(
                id: name, name: name, email: "\(name)@example.com", provider: "codex", plan: plan,
                disabled: false, healthy: true, error: nil,
                session: AccountWindow(remainingPercent: session, usedPercent: 100 - session, resetAt: nil, paceRemainingPercent: nil),
                weekly: AccountWindow(remainingPercent: weekly, usedPercent: 100 - weekly, resetAt: nil, paceRemainingPercent: nil),
                quotaGroups: nil, subscriptionStart: nil, subscriptionUntil: nil, authIndex: nil,
                status: nil, statusMessage: nil, unavailable: nil, quotaBlocked: nil, requiresSignIn: nil,
                successCount: nil, failedCount: nil, recentRequests: nil, cooldowns: nil, accessTokenExpiresAt: nil,
                lastRefresh: nil, createdAt: nil, updatedAt: nil, renewalState: nil, renewalVerified: nil,
                inferenceVerified: nil, projectId: nil, priority: nil, prefix: nil, proxyUrl: nil
            )
        }
        func sampleRequest(_ name: String, secondsAgo: TimeInterval) -> RequestRecord {
            RequestRecord(id: name, tsMs: Int64((now - secondsAgo) * 1000), account: name,
                          provider: "codex", model: "codex", failed: false, input: 700, output: 100,
                          reasoning: 0, cached: 0, total: 800, estimatedCostUsd: nil)
        }
        return AppSummary(
            updatedAt: now,
            pool: PoolSummary(
                healthyCount: 4,
                totalCount: 4,
                capacityWeight: 4.0,
                session: PoolWindow(
                    id: "codex-5h",
                    label: "5 小时总池",
                    remainingPercent: 76,
                    usedPercent: 24,
                    available: 4,
                    total: 4,
                    nextResetAt: now + 7200,
                    nextRefillPercent: 25,
                    paceRemainingPercent: 64
                ),
                weekly: PoolWindow(
                    id: "codex-weekly",
                    label: "每周总池",
                    remainingPercent: 88,
                    usedPercent: 12,
                    available: 4,
                    total: 4,
                    nextResetAt: now + 360000,
                    nextRefillPercent: 15,
                    paceRemainingPercent: 80
                )
            ),
            providerPools: nil,
            accounts: [
                sampleAccount("atlas", "plus", 100, 100), sampleAccount("harbor", "team", 48, 72),
                sampleAccount("luna", "plus", 91, 96), sampleAccount("cedar", "plus", 65, 84)
            ],
            tokens: TokenStats(
                today: TokenPeriod(requests: 128, successRequests: 126, input: 14_230_000, output: 68_000, reasoning: 18_200, cached: 12_910_000, total: 14_298_000, estimatedCostUsd: 5.42, savedCostUsd: 31.80),
                week: TokenPeriod(requests: 512, successRequests: 504, input: 62_530_000, output: 295_000, reasoning: 82_000, cached: 54_216_000, total: 62_825_000, estimatedCostUsd: 21.19, savedCostUsd: 124.50),
                month: TokenPeriod(requests: 1205, successRequests: 1188, input: 142_530_000, output: 690_000, reasoning: 190_000, cached: 121_216_000, total: 143_220_000, estimatedCostUsd: 48.19, savedCostUsd: 288.24),
                allTime: TokenPeriod(requests: 1205, successRequests: 1188, input: 142_530_000, output: 690_000, reasoning: 190_000, cached: 121_216_000, total: 143_220_000, estimatedCostUsd: 48.19, savedCostUsd: 288.24),
                byModel: [],
                byAccount: [],
                timeline: nil,
                recentRequests: [sampleRequest("harbor", secondsAgo: 30), sampleRequest("cedar", secondsAgo: 120)]
            ),
            server: nil
        )
    }
}

// MARK: - iOS WidgetKit entry points

#if os(iOS)
struct PoolMonitorWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: PoolWidgetEntry

    private var isLockScreen: Bool {
        switch family {
        case .accessoryRectangular, .accessoryCircular, .accessoryInline:
            return true
        default:
            return false
        }
    }

    var body: some View {
        Group {
            if let summary = entry.summary {
                switch family {
                case .accessoryRectangular:
                    LockScreenRectWidget(summary: summary)
                case .accessoryCircular:
                    LockScreenCircularWidget(summary: summary)
                case .accessoryInline:
                    LockScreenInlineWidget(summary: summary)
                default:
                    PoolHomeWidget(summary: summary, date: entry.date, family: family)
                }
            } else {
                PoolWidgetEmptyView(message: entry.error ?? "点击刷新额度", accessory: isLockScreen)
            }
        }
        .containerBackground(for: .widget) {
            if isLockScreen {
                Color.clear
            } else {
                WidgetAmbientBackground()
            }
        }
    }
}

@main
struct PoolMonitorWidgetBundle: WidgetBundle {
    var body: some Widget {
        PoolMonitorWidget()
    }
}

struct PoolMonitorWidget: Widget {
    let kind = "PoolMonitorWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PoolTimelineProvider()) { entry in
            PoolMonitorWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Codex 额度与账号")
        .description("查看 5 小时和每周剩余额度。近 10 分钟有成功请求的账号优先显示。")
        .contentMarginsDisabled()
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryRectangular,
            .accessoryCircular,
            .accessoryInline,
        ])
    }
}
#endif
