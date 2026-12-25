import Foundation

/// The standalone API reports in-flight counts per provider, not per account.
/// Use completed requests and keep the same definition of recency on every size.
struct WidgetAccountActivity {
    static let window: TimeInterval = 10 * 60

    struct Row: Identifiable {
        let account: SubAccount
        let displayName: String
        let lastSuccess: TimeInterval?
        let recentCount: Int

        var id: String { account.id }
        var isRecent: Bool { lastSuccess != nil }
    }

    let rows: [Row]
    let activeCount: Int
    var visibleRows: ArraySlice<Row> { rows.prefix(4) }
    var firstActive: Row? { activeCount > 0 ? rows.first : nil }

    // Bound the number of follow-up renders regardless of the pool size.
    var visibleExpirations: [Date] {
        let deadlines = visibleRows.compactMap { row in
            row.lastSuccess.map { Date(timeIntervalSince1970: $0 + Self.window) }
        }
        return Set(deadlines).sorted()
    }

    init(summary: AppSummary, at date: Date) {
        let now = date.timeIntervalSince1970
        let codex = summary.accounts.filter { Self.key($0.provider) == "codex" }
        let eligible = codex.filter { $0.healthy && !$0.disabled }

        // The proxy often sends just the email prefix. Include disabled and
        // unhealthy accounts in collision checks so their traffic can't be
        // attributed to an eligible account with the same prefix.
        var owners: [String: Set<String>] = [:]
        for account in codex {
            let prefix = String(account.email.prefix { $0 != "@" })
            for alias in [account.email, prefix, account.name, account.id, account.authIndex ?? ""] {
                let key = Self.key(alias)
                if !key.isEmpty && key != "unknown" {
                    owners[key, default: []].insert(account.id)
                }
            }
        }

        var latest: [String: TimeInterval] = [:]
        var successes: [String: Int] = [:]
        for request in summary.tokens.recentRequests ?? [] {
            let ts = Double(request.tsMs) / 1000
            guard !request.failed, Self.key(request.provider) == "codex",
                  ts > now - Self.window, ts <= now,
                  let matches = owners[Self.key(request.account)],
                  matches.count == 1, let id = matches.first else { continue }
            latest[id] = max(latest[id] ?? ts, ts)
            successes[id, default: 0] += 1
        }

        // CLIProxyAPI returns 20 oldest-to-newest, Unix-aligned 10-minute
        // buckets. The current one covers collisions and the 60-record cap.
        // Its start is the earliest possible success, independent of time zone.
        let bucketStart = floor(summary.updatedAt / Self.window) * Self.window
        let currentBucket = summary.updatedAt <= now && bucketStart > now - Self.window
        let ranked = eligible.map { account -> Row in
            let count = currentBucket ? (account.recentRequests?.last?.success ?? 0) : 0
            let exact = latest[account.id]
            let last = count > 0 ? max(bucketStart, exact ?? bucketStart) : exact
            let name = account.name.isEmpty ? account.email : account.name
            let prefix = String(name.prefix { $0 != "@" })
            let unambiguous = owners[Self.key(prefix)]?.count == 1
            let display = unambiguous && Self.key(name) == Self.key(account.email) ? prefix : name
            return Row(account: account, displayName: display, lastSuccess: last,
                       recentCount: max(count, successes[account.id] ?? 0))
        }.sorted { a, b in
            if a.lastSuccess != b.lastSuccess {
                return (a.lastSuccess ?? -.infinity) > (b.lastSuccess ?? -.infinity)
            }
            if a.recentCount != b.recentCount { return a.recentCount > b.recentCount }
            let left = a.account.session?.remainingPercent ?? 0
            let right = b.account.session?.remainingPercent ?? 0
            return left == right ? a.id < b.id : left > right
        }
        rows = ranked
        activeCount = ranked.prefix(while: \.isRecent).count
    }

    private static func key(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
