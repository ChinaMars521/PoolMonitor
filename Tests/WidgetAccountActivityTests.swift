// Run from PoolMonitorApp with scripts/test-widget-activity.sh.
import Foundation

// These tests link the production models without loading private connection settings.

@main
struct WidgetAccountActivityTests {
    static let now: TimeInterval = 1_800_000_300 // midway through a server bucket

    static func account(_ id: String, _ quota: Int = 100, email: String? = nil,
                        healthy: Bool = true, disabled: Bool = false, provider: String = "codex",
                        buckets: [Int]? = nil) -> [String: Any] {
        var item: [String: Any] = [
            "id": id, "name": id, "email": email ?? "\(id)@example.com", "authIndex": "index-\(id)",
            "provider": provider, "plan": "plus", "disabled": disabled, "healthy": healthy,
            "session": ["remainingPercent": quota, "usedPercent": 100 - quota]
        ]
        if let buckets {
            item["recentRequests"] = buckets.enumerated().map { i, successes in
                ["time": "\(i)", "success": successes, "failed": 4] as [String: Any]
            }
        }
        return item
    }

    static func request(_ alias: String, _ age: Double, failed: Bool = false, provider: String = "codex") -> [String: Any] {
        ["id": "\(alias)-\(age)", "account": alias, "tsMs": Int64(((now - age) * 1000).rounded()),
         "failed": failed, "provider": provider, "model": "sample", "input": 0, "output": 0,
         "reasoning": 0, "cached": 0, "total": 0]
    }

    static func rank(_ accounts: [[String: Any]], _ requests: [[String: Any]]? = nil,
                     after seconds: Double = 0) throws -> WidgetAccountActivity {
        let zero = ["requests": 0, "successRequests": 0, "input": 0, "output": 0,
                    "reasoning": 0, "cached": 0, "total": 0]
        var stats: [String: Any] = ["today": zero, "week": zero, "month": zero, "allTime": zero,
                                    "byModel": [], "byAccount": []]
        stats["recentRequests"] = requests
        let payload: [String: Any] = [
            "accounts": accounts, "tokens": stats, "updatedAt": now,
            "pool": ["healthyCount": accounts.count, "totalCount": accounts.count]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let summary = try JSONDecoder().decode(AppSummary.self, from: data)
        return WidgetAccountActivity(summary: summary, at: Date(timeIntervalSince1970: now + seconds))
    }

    static func main() throws {
        let pool = [account("idle"), account("a", 99), account("b", 92),
                    account("c", 88), account("busy", 3), account("latest", 1)]
        let events = [request(" INDEX-latest ", 1.25), request("busy@example.com", 1.5),
                      request(" BUSY ", 29), request("latest", 180)]
        let ranked = try rank(pool, events)
        precondition(ranked.visibleRows.map(\.id) == ["latest", "busy", "idle", "a"])
        precondition(ranked.firstActive?.id == "latest" && ranked.activeCount == 2)
        precondition(ranked.visibleExpirations.map(\.timeIntervalSince1970) == [now + 598.5, now + 598.75])

        let mixed = try rank(pool + [account("off", disabled: true), account("bad", healthy: false),
                                     account("other", provider: "claude")],
                             [request("off", 1), request("bad", 1), request("other", 1, provider: "claude"),
                              request("busy", 10, failed: true), request("latest", 5, provider: "claude"),
                              request("a", 600), request("b", -60), request("unknown", 1)])
        precondition(mixed.rows.count == pool.count && mixed.firstActive == nil)
        precondition(mixed.visibleRows.map(\.id) == ["idle", "a", "b", "c"])

        let twins = [account("x", 5, email: "User@one.example"), account("y", 7, email: "user@two.example")]
        let ambiguous = try rank(twins, [request("user", 3)])
        precondition(ambiguous.activeCount == 0)
        let exact = try rank(twins, [request("  USER@one.EXAMPLE ", 3)])
        precondition(exact.firstActive?.id == "x" && exact.activeCount == 1)
        let disabledTwin = try rank([twins[0], account("z", email: "user@two.example", disabled: true)],
                                    [request("user", 3)])
        precondition(disabledTwin.firstActive == nil)
        let confirmed = try rank([twins[0], account("y", 7, email: "user@two.example", buckets: [0, 1])],
                                 [request("user", 3)])
        precondition(confirmed.firstActive?.id == "y" && confirmed.activeCount == 1)

        var longName = account("long", email: "test.account.7@example.com")
        longName["name"] = longName["email"]
        let shortened = try rank([longName], [request("test.account.7", 30)])
        precondition(shortened.firstActive?.displayName == "test.account.7")
        let duplicate = try rank([longName, account("second", email: "test.account.7@other.example")],
                                 [request("index-long", 20)])
        precondition(duplicate.firstActive?.displayName == "test.account.7@example.com")

        let buckets = [account("old", buckets: [10, 0]), account("one", 2, buckets: [0, 1]),
                       account("many", 1, buckets: [0, 7])]
        let fallback = try rank(buckets)
        precondition(fallback.rows.map(\.id) == ["many", "one", "old"] && fallback.activeCount == 2)
        precondition(fallback.visibleExpirations.count == 1)
        let expiredBucket = try rank(buckets, after: 300)
        precondition(expiredBucket.firstActive == nil && expiredBucket.rows.first?.id == "old")
        let partial = try rank(pool, events, after: 598.5)
        precondition(partial.activeCount == 1 && partial.firstActive?.id == "latest")
        let offline = try rank(pool, events, after: 598.75)
        precondition(offline.activeCount == 0 && offline.visibleExpirations.isEmpty)
        let ties = try rank(pool.reversed(), [request("busy", 15), request("latest", 15), request("latest", 19)])
        precondition(ties.firstActive?.id == "latest")
        let missing = try rank([])
        precondition(missing.rows.isEmpty && missing.firstActive == nil)

        let large = try rank((0..<100).map { account("acct\($0)") },
                             (0..<60).map { request("acct\(99 - $0)", Double($0)) })
        precondition(large.activeCount == 60 && large.visibleExpirations.count == 4)
        precondition(large.visibleRows.map(\.id) == ["acct99", "acct98", "acct97", "acct96"])
        print("PASS: widget activity ranking, identity, filters, expiry, and 100-account pool")
    }
}
