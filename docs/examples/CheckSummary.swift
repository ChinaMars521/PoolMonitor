import Foundation

// A standalone, offline check. Keep this file out of both app targets.

@main
struct CheckSummary {
    static func main() throws {
        let url = URL(fileURLWithPath: "docs/examples/summary.json")
        let data = try Data(contentsOf: url)
        let summary = try JSONDecoder().decode(AppSummary.self, from: data)
        let tokens = summary.tokens
        let pool = summary.pool
        precondition(summary.accounts.count == 4 && pool.healthyCount == 4)
        precondition(summary.accounts.allSatisfy { $0.email.hasSuffix("@example.com") })
        precondition(summary.server?.apiKeys.isEmpty == true)
        precondition(pool.session?.remainingPercent == 76 && pool.weekly?.remainingPercent == 88)
        precondition(tokens.allTime.requests == 1205 && tokens.allTime.failedRequests == 17)
        precondition(tokens.byAccount.reduce(0) { $0 + $1.total } == tokens.allTime.total)
        precondition(tokens.byModel.reduce(0) { $0 + $1.total } == tokens.allTime.total)
        let rows = tokens.recentRequests ?? []
        let matches = rows.filter { $0.account == "harbor" }
        precondition(rows.count == 3 && matches.count == 2)
        precondition(matches.filter(\.failed).map(\.id) == ["demo-172"])
        precondition(matches.filter { !$0.failed }.map(\.id) == ["demo-174"])

        // Pin the reference date so the sample still works after its 10-minute window.
        let date = Date(timeIntervalSince1970: summary.updatedAt)
        let active = WidgetAccountActivity(summary: summary, at: date)
        precondition(active.activeCount == 2)
        precondition(active.rows.prefix(2).map(\.displayName) == ["harbor", "cedar"])
        let later = WidgetAccountActivity(summary: summary, at: date.addingTimeInterval(601))
        precondition(later.activeCount == 0)
        print("PASS · 4 accounts · 3 → 2 → 1 requests · demo-172 · 2 → 0 active")

        let now = date.addingTimeInterval(90 * 86400)
        let example = try OfflineSample.load(from: url, now: now)
        precondition(example.updatedAt == now.timeIntervalSince1970)
        precondition(WidgetAccountActivity(summary: example, at: now).activeCount == 2)
        precondition(example.pool.session?.nextResetAt == pool.session?.nextResetAt.map { $0 + 90 * 86400 })
        precondition((try? OfflineSample.load(from: URL(string: "https://example.invalid/summary.json"))) == nil)

        let cache = example.widgetCache
        precondition(cache.accounts.isEmpty && cache.server == nil && cache.providerPools == nil)
        precondition(cache.pool.session?.remainingPercent == 76 && cache.pool.session?.label == nil)
        precondition(cache.tokens.byAccount.isEmpty && cache.tokens.byModel.isEmpty)
        precondition(cache.tokens.timeline == nil && cache.tokens.recentRequests == nil)
        let totals = example.tokens.shareableTotals
        precondition(Set(totals.keys) == ["today", "week", "month", "allTime"])
        precondition(totals["allTime"]?.requests == 1205)
        for payload in [try JSONEncoder().encode(cache), try JSONEncoder().encode(totals)] {
            let json = String(decoding: payload, as: UTF8.self)
            for field in ["@", "harbor", "demo-172", "apiKeys", "sample-pro", "https://", "codex-5h"] {
                precondition(!json.contains(field))
            }
        }

        let origin = "https://pool.example.com/prefix"
        let fixture = UUID().uuidString
        let connection = try ManagementConnection(base: " \(origin)/ ", key: fixture)
        let request = try connection.request("/app/summary?fresh=1")
        precondition(request.url?.absoluteString == origin + "/app/summary?fresh=1")
        precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(fixture)")
        precondition((try? connection.request("//other.example/")) == nil)
        for invalid in ["", "http://pool.example.com", "https://", "https://user@pool.example.com",
                        "https://pool.example.com:65536", origin + "?query", origin + "#fragment",
                        origin + "\\other", origin + " invalid", origin + "\u{0}"] {
            precondition((try? ManagementConnection(base: invalid, key: fixture)) == nil)
        }
        for invalid in ["", " \n", "first\r\nsecond", "embedded space", "null\u{0}byte"] {
            precondition((try? ManagementConnection(base: origin, key: invalid)) == nil)
        }

        // Process-local overrides keep this check out of the app's real preferences and Keychain.
        UserDefaults.standard.setVolatileDomain(["poolmonitor.demo": true], forName: UserDefaults.argumentDomain)
        precondition(SharedStore.shared.isDemo && SharedStore.shared.connection == nil)
        for method in ["GET", "POST"] {
            do {
                _ = try PoolAPI.shared.makeRequest(path: "/app/summary", method: method)
                preconditionFailure("Offline examples must never build a network request")
            } catch PoolAPIError.sampleMode { }
        }
        precondition(PoolFormat.usd(nil) == "未计价" && PoolFormat.usd(0) == "$0.00")
        print("PASS · offline mode · HTTPS validation · aggregate-only cache and default export")
    }
}
