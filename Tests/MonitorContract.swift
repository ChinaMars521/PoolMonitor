import Foundation

/// Decode the actual JSON emitted by the Python service using the app and widget types.
@main
struct MonitorContract {
    struct Packet: Decodable {
        let summary: AppSummary
        let detail: AccountDetailPayload
        let status: MonitorCapabilities
        let logs: LogsPayload
    }

    static func main() throws {
        let paths = CommandLine.arguments.dropFirst()
        precondition(!paths.isEmpty)
        for path in paths {
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            let packet = try JSONDecoder().decode(Packet.self, from: data)
            let result = packet.summary
            let account = result.accounts.first { $0.id == packet.detail.id }
            precondition(account != nil && packet.status.mode == result.monitor?.mode)
            precondition(!packet.logs.lines.isEmpty && !packet.logs.loggingToFile)
            let rows = WidgetAccountActivity(summary: result, at: Date(timeIntervalSince1970: result.updatedAt))
            switch packet.status.mode {
            case "demo":
                precondition(!packet.status.accountActions && result.accounts.count == 4)
                precondition(rows.activeCount == 2 && result.tokens.allTime.requests == 1205)
            case "cpa":
                precondition(result.accounts.allSatisfy { $0.email.isEmpty })
                precondition(result.server?.apiKeys.isEmpty == true)
                precondition(result.tokens.allTime.total == 120 && result.tokens.today.cached == 30)
                precondition(result.tokens.recentRequests?.count == 1)
                precondition(account?.canAuthorize == true)
                if account?.disabled == true {
                    precondition(account?.canRefresh == false && rows.rows.isEmpty)
                } else {
                    precondition(account?.canRefresh == true && rows.activeCount == 1)
                    precondition(packet.detail.models == ["sample-pro"])
                    precondition(result.pool.session?.remainingPercent == 75)
                }
            default: preconditionFailure("Unexpected fixture")
            }
            let cache = result.widgetCache
            precondition(cache.accounts.isEmpty && cache.monitor == nil && cache.server == nil)
            precondition(cache.tokens.recentRequests == nil && cache.tokens.byAccount.isEmpty)
            print("PASS · \(packet.status.mode) · app summary, detail, service status, logs and widget")
        }
    }
}
