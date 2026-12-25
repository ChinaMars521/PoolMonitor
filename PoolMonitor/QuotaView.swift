import SwiftUI

struct QuotaView: View {
    @ObservedObject var vm: PoolViewModel
    @Environment(\.colorScheme) private var scheme

    @State private var expandedWindows: Set<String> = []
    @State private var selectedPoolProvider: String = "codex"
    @State private var protocolIndex = 0
    @State private var revealApiKey = false

    var body: some View {
        #if os(macOS) && POOL_LAYOUT_PREVIEW
        dashboard
        #else
        NavigationStack {
            dashboard
                .navigationTitle("运行概览")
                .toolbar {
                    PoolMenuToolbar()
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button {
                            Task { await vm.runQuickHealthCheck() }
                        } label: {
                            Label(vm.isHealthChecking ? "检测中" : "健康检测", systemImage: "waveform.path.ecg")
                        }
                        .disabled(vm.isHealthChecking || vm.summary?.monitor != nil)

                        Button {
                            Task { await vm.refresh(fresh: true) }
                        } label: {
                            Label(vm.isLoading ? "刷新中" : "刷新", systemImage: "arrow.clockwise")
                        }
                        .disabled(vm.isLoading)
                    }
                }
                .refreshable {
                    await vm.refresh(fresh: true)
                }
        }
        #endif
    }

    private var dashboard: some View {
        PoolPage(canSplit: vm.summary != nil) { pane in
            if let err = vm.errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(PoolPalette.amber)
                    Text(err)
                        .font(.footnote)
                    Spacer()
                }
                .padding(12)
                .background(PoolPalette.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            }
            if let summary = vm.summary {
                headerStatusBar(summary: summary, pane: pane)
                if !vm.modelTests.isEmpty { healthCheckBanner }
                kpiOverviewStrip(summary: summary, pane: pane)
                if pane.mode == .columns && summary.monitor == nil { runtimeStatusCard(summary: summary) }
            }
        } detail: { pane in
            if let summary = vm.summary {
                multiProviderPoolsSection(summary: summary, pane: pane)
                LazyVGrid(columns: pane.cardColumns(allowPair: pane.mode != .columns), spacing: 14) {
                    if let monitor = summary.monitor {
                        VStack(alignment: .leading, spacing: 10) {
                            Label(monitor.modeTitle, systemImage: "server.rack").font(.headline)
                            LabeledContent("账号管理", value: monitor.accountActions ? "启停与续期" : "只读")
                            LabeledContent("用量统计", value: monitor.usageTitle)
                            LabeledContent("服务端续期", value: monitor.recovery ? "已开启" : "未开启")
                            Button("查看服务状态") {
                                vm.consoleTab = 3
                                vm.selectedTab = .console
                            }
                            .buttonStyle(.bordered)
                        }
                        .font(.subheadline)
                        .cpaCard()
                    } else {
                        connectToCPACard(server: summary.server)
                        if pane.mode != .columns { runtimeStatusCard(summary: summary) }
                    }
                }
            } else if vm.isLoading {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("正在拉取多平台总池额度…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 42)
            } else {
                ContentUnavailableView(
                    "无法连接到服务器",
                    systemImage: "wifi.slash",
                    description: Text("请下拉刷新或前往「控制台 → 系统」检查地址与密钥")
                )
            }
        }
        .background(PoolPalette.canvasBackground(scheme))
    }

    // MARK: - 1. Status Strip

    @ViewBuilder
    private func headerStatusBar(summary: AppSummary, pane: PoolPane) -> some View {
        let layout = pane.isNarrow || summary.server?.hasUpdate == true
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(PoolPalette.greenSolidGradient)
                        .frame(width: 8, height: 8)
                    Text("运行中")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PoolPalette.greenText)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(PoolPalette.greenStart.opacity(0.13), in: Capsule())

                if let srv = summary.server {
                    Button {
                        if summary.monitor != nil {
                            vm.consoleTab = 3
                            vm.selectedTab = .console
                        } else { vm.showUpdateSheet = true }
                    } label: {
                        HStack(spacing: 5) {
                            Text("v\(srv.version)")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.secondary)
                            if srv.hasUpdate {
                                Text("更新 v\(srv.latestVersion)")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(PoolPalette.amber, in: Capsule())
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
            Text("30s 自动刷新 · \(PoolFormat.updatedTime(summary.updatedAt))")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 2)
    }

    // MARK: - Health Check Live Results Banner

    @ViewBuilder
    private var healthCheckBanner: some View {
        let sorted = vm.modelTests.values.sorted { $0.model < $1.model }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("模型实时健康检测", systemImage: "waveform.path.ecg")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PoolPalette.greenText)
                Spacer()
                Button("清除") { vm.modelTests.removeAll() }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(sorted) { res in
                        HStack(spacing: 6) {
                            Circle()
                                .fill(res.ok ? PoolPalette.greenStart : PoolPalette.rose)
                                .frame(width: 6, height: 6)
                            Text(res.model)
                                .font(.caption2.weight(.semibold).monospaced())
                            Text(res.ok ? "\(res.latencyMs)ms" : "HTTP \(res.statusCode)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(res.ok ? PoolPalette.greenText : PoolPalette.rose)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(PoolPalette.subtleSurface(scheme), in: Capsule())
                    }
                }
            }
        }
        .cpaCard(padding: 12, cornerRadius: 14)
    }

    // MARK: - 2. 4-KPI Bento Card

    @ViewBuilder
    private func kpiOverviewStrip(summary: AppSummary, pane: PoolPane) -> some View {
        let period = summary.tokens.today.requests > 0 ? summary.tokens.today : summary.tokens.allTime
        let prefix = summary.tokens.today.requests > 0 ? "今日" : "累计"
        let totalAccts = max(1, summary.accounts.count)
        let healthyAccts = summary.accounts.filter { $0.healthy && !$0.disabled }.count
        let disabledAccts = summary.accounts.filter { $0.disabled }.count
        let brokenAccts = max(0, summary.accounts.count - healthyAccts - disabledAccts)
        let modelCount = summary.server?.models.count ?? 0
        let upstreamCount = summary.server?.totalUpstreamGroups ?? 0
        let platforms = Set(summary.accounts.map(\.provider)).count
        let savings = summary.tokens.allTime.savedCostUsd.map { " · 省 \(PoolFormat.usd($0))" } ?? ""

        let cols = Array(repeating: GridItem(.flexible(), spacing: 11), count: pane.isWide ? 4 : (pane.largeText && pane.contentWidth < 380 ? 1 : 2))
        LazyVGrid(columns: cols, spacing: 11) {
            Button { vm.selectedTab = .usage } label: {
                VStack(alignment: .leading, spacing: 7) {
                    Text("成功率")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(period.requests > 0 ? PoolFormat.percent1(period.successRate) : "—")
                        .font(.system(size: 25, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    CompactGreenBar(percent: period.requests > 0 ? Int(period.successRate.rounded()) : 0, height: 4)
                    Text(summary.monitor?.usage == "off" ? "未开启用量采集" : "\(prefix) \(period.requests) 次\(savings)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(pane.isNarrow ? 2 : 1)
                        .minimumScaleFactor(0.82)
                }
                .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
                .cpaCard(padding: 13, cornerRadius: 14)
            }
            .buttonStyle(.plain)

            Button { vm.selectedTab = .accounts } label: {
                VStack(alignment: .leading, spacing: 7) {
                    Text("凭证池")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(summary.accounts.count)")
                            .font(.system(size: 25, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        if let w = summary.pool.capacityWeight, w > 0 {
                            Text(String(format: "%.1fx", w))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(PoolPalette.greenText)
                        }
                    }
                    SegmentedStatusBar(
                        segments: [
                            .init(fraction: Double(healthyAccts) / Double(totalAccts), color: PoolPalette.greenStart),
                            .init(fraction: Double(brokenAccts) / Double(totalAccts), color: PoolPalette.rose),
                            .init(fraction: Double(disabledAccts) / Double(totalAccts), color: PoolPalette.amber.opacity(0.7)),
                        ],
                        height: 4
                    )
                    Text("\(healthyAccts) 健康 · \(disabledAccts) 停用 · \(brokenAccts) 异常")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(pane.isNarrow ? 2 : 1)
                        .minimumScaleFactor(0.82)
                }
                .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
                .cpaCard(padding: 13, cornerRadius: 14)
            }
            .buttonStyle(.plain)

            Button { vm.selectedTab = .proxy } label: {
                VStack(alignment: .leading, spacing: 7) {
                    Text(summary.monitor == nil ? "模型与测速" : "已接入平台")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(summary.monitor == nil ? "\(modelCount)" : "\(platforms)")
                        .font(.system(size: 25, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(PoolPalette.blue)
                    Spacer(minLength: 4)
                    Text(summary.monitor == nil ? "暴露模型 · 上游 \(upstreamCount) 渠道" : "查看平台健康与服务状态")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(pane.isNarrow ? 2 : 1)
                        .minimumScaleFactor(0.82)
                }
                .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
                .cpaCard(padding: 13, cornerRadius: 14)
            }
            .buttonStyle(.plain)

            Button { vm.selectedTab = .usage } label: {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("今日 Token")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(PoolPalette.greenStart)
                    }
                    Text(summary.monitor?.usage == "off" ? "未采集" : PoolFormat.tokens(summary.tokens.today.total))
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(PoolPalette.greenText)
                    Spacer(minLength: 4)
                    Text("查看用量与费用")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(pane.isNarrow ? 2 : 1)
                        .minimumScaleFactor(0.82)
                }
                .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
                .cpaCard(padding: 13, cornerRadius: 14)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 3. Multi-Provider Total Pool Section

    @ViewBuilder
    private func multiProviderPoolsSection(summary: AppSummary, pane: PoolPane) -> some View {
        let pools = resolvedPools(summary: summary)
        let activePool = pools.first(where: { $0.provider == selectedPoolProvider }) ?? pools.first

        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Label("实时额度总池", systemImage: "gauge.with.dots.needle.67percent")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if pools.count == 1, let p = activePool {
                    Text("\(p.healthyCount) 健康 · \(String(format: "%.1fx", p.capacityWeight ?? Double(p.healthyCount)))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(PoolPalette.greenText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(PoolPalette.greenStart.opacity(0.13), in: Capsule())
                }
            }
            .padding(.horizontal, 2)

            if pools.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(pools) { pool in
                            let sel = pool.provider == activePool?.provider
                            Button {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    selectedPoolProvider = pool.provider
                                }
                            } label: {
                                Text("\(pool.displayName.replacingOccurrences(of: " 总池", with: "")) (\(pool.healthyCount))")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 8)
                                    .background(
                                        Capsule().fill(sel ? PoolPalette.greenStart : PoolPalette.cardBackground(scheme))
                                    )
                                    .overlay(
                                        Capsule().strokeBorder(sel ? Color.clear : PoolPalette.cardBorder(scheme), lineWidth: 0.8)
                                    )
                                    .foregroundStyle(sel ? .white : .secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if let pool = activePool {
                let providerHealthyAccounts = summary.accounts.filter {
                    $0.provider.lowercased() == pool.provider.lowercased() && $0.healthy && !$0.disabled
                }

                ForEach(pool.groups) { group in
                    if pool.groups.count > 1 {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.groupName)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.primary)
                            if !group.description.isEmpty {
                                Text(group.description)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .padding(.horizontal, 2)
                        .padding(.top, 2)
                    }

                    let cols = pane.cardColumns(allowPair: group.windows.count > 1)
                    LazyVGrid(columns: cols, spacing: 14) {
                        ForEach(group.windows, id: \.stableId) { win in
                            let winKey = "\(pool.provider)::\(group.groupName)::\(win.stableId)"
                            DetailedPoolWindowCard(
                                title: win.label ?? (win.stableId.contains("5h") ? "5 小时总池" : "每周总池"),
                                window: win,
                                provider: pool.provider,
                                groupName: group.groupName,
                                accounts: providerHealthyAccounts,
                                isExpanded: Binding(
                                    get: { expandedWindows.contains(winKey) },
                                    set: { open in
                                        if open { expandedWindows.insert(winKey) }
                                        else { expandedWindows.remove(winKey) }
                                    }
                                ),
                                onInspectAccount: { acct in
                                    vm.inspectedAccount = acct
                                }
                            )
                        }
                    }
                }
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "person.crop.circle.badge.exclamationmark")
                        .font(.title3)
                        .foregroundStyle(PoolPalette.amber)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(summary.monitor == nil ? "暂无已启用的健康账号池" : "暂无有效额度观测")
                            .font(.subheadline.weight(.semibold))
                        Text(summary.monitor == nil ? "前往「账号」启用凭证或进行 OAuth 登录" : "可在「账号」核对状态。上游返回有效额度后，这里才会显示余量。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .cpaCard(padding: 14, cornerRadius: 14)
            }

            // Show quick hint if user has a paused Antigravity/Claude account
            let pausedOther = summary.accounts.filter { $0.provider != "codex" && $0.disabled }
            if !pausedOther.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "pause.circle.fill")
                        .foregroundStyle(PoolPalette.blue)
                        .font(.caption)
                    Text("有 \(pausedOther.count) 个其他平台账号已暂停（如 \(pausedOther[0].provider.capitalized)），在「账号」启用后将自动加入对应平台总池。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("查看") { vm.inspectedAccount = pausedOther[0] }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(PoolPalette.blue)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(PoolPalette.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
        }
    }

    private func resolvedPools(summary: AppSummary) -> [ProviderPool] {
        if let p = summary.providerPools, !p.isEmpty { return p }
        var wins: [PoolWindow] = []
        if let s = summary.pool.session { wins.append(s) }
        if let w = summary.pool.weekly { wins.append(w) }
        guard !wins.isEmpty else { return [] }
        return [
            ProviderPool(
                provider: "codex",
                displayName: "Codex 总池",
                healthyCount: summary.pool.healthyCount,
                totalCount: summary.pool.totalCount,
                capacityWeight: summary.pool.capacityWeight,
                groups: [ProviderQuotaGroup(groupName: "Codex 总池", description: "", windows: wins)]
            )
        ]
    }

    // MARK: - 4A. Connect to CPA Card

    @ViewBuilder
    private func connectToCPACard(server: ServerSnapshot?) -> some View {
        let hostBase = server?.proxyHostBase ?? "https://pool.example.com"
        let endpoints: [(String, String, String)] = [
            ("OpenAI", "\(hostBase)/v1", "OpenAI 兼容格式"),
            ("Claude", hostBase, "Anthropic Messages 格式"),
            ("Gemini", "\(hostBase)/v1beta", "Gemini 原生格式"),
        ]
        let active = endpoints[protocolIndex]
        let firstKey = server?.apiKeys.first ?? ""

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("连接到 CPA")
                        .font(.headline)
                    Text("客户端接入协议与密钥")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 4) {
                    Circle().fill(PoolPalette.greenStart).frame(width: 6, height: 6)
                    Text("可连接")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(PoolPalette.greenText)
                }
            }

            HStack(spacing: 6) {
                ForEach(0..<endpoints.count, id: \.self) { idx in
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) { protocolIndex = idx }
                    } label: {
                        Text(endpoints[idx].0)
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(protocolIndex == idx ? PoolPalette.cardBackground(scheme) : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(protocolIndex == idx ? PoolPalette.cardBorder(scheme) : Color.clear, lineWidth: 0.8)
                            )
                            .foregroundStyle(protocolIndex == idx ? .primary : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("API Base URL").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    Spacer()
                    Text(active.2).font(.caption2).foregroundStyle(.tertiary)
                }
                HStack(spacing: 8) {
                    Text(active.1)
                        .font(.system(.footnote, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button { vm.copy(active.1, label: " \(active.0) Base URL") } label: {
                        Image(systemName: "doc.on.doc").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("访问密钥").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    Spacer()
                    Button("管理密钥 →") { vm.selectedTab = .proxy }
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(PoolPalette.blue)
                }
                HStack(spacing: 8) {
                    Text(firstKey.isEmpty ? "未配置" : (revealApiKey ? firstKey : PoolFormat.maskKey(firstKey)))
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(firstKey.isEmpty ? .tertiary : .primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    if !firstKey.isEmpty {
                        Button { revealApiKey.toggle() } label: {
                            Image(systemName: revealApiKey ? "eye.slash" : "eye").font(.caption).foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        Button { vm.copy(firstKey, label: "客户端访问密钥") } label: {
                            Image(systemName: "doc.on.doc").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .cpaCard()
    }

    // MARK: - 4B. Runtime Control & Token Cost Summary Card

    @ViewBuilder
    private func runtimeStatusCard(summary: AppSummary) -> some View {
        let srv = summary.server
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("节点运行态与成本")
                        .font(.headline)
                    Text("CLIProxyAPI v8 实时参数")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button { vm.selectedTab = .console } label: {
                    Label("控制台", systemImage: "terminal")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(PoolPalette.subtleSurface(scheme), in: Capsule())
                }
                .buttonStyle(.plain)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                Button { vm.showUpdateSheet = true } label: {
                    runtimeCell(
                        label: "内核版本（点击更新）",
                        value: srv.map { "v\($0.version)" + ($0.hasUpdate ? " ↑" : "") } ?? "—",
                        accent: (srv?.hasUpdate ?? false) ? PoolPalette.amber : .primary
                    )
                }
                .buttonStyle(.plain)
                runtimeCell(label: "监听端口", value: srv.map { ":\($0.port)" } ?? ":8317")
                runtimeCell(label: "调度策略", value: srv.map { PoolFormat.routingLabel($0.routingStrategy) } ?? "—")
                runtimeCell(label: "会话亲和", value: (srv?.sessionAffinity ?? false) ? "已开启" : "已关闭")
                runtimeCell(label: "预估总花费", value: PoolFormat.usd(summary.tokens.allTime.estimatedCostUsd))
                runtimeCell(label: "缓存省下", value: PoolFormat.usd(summary.tokens.allTime.savedCostUsd), accent: PoolPalette.greenText)
            }

            Divider()

            Button { vm.selectedTab = .usage } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chart.bar.fill")
                        .font(.subheadline)
                        .foregroundStyle(PoolPalette.blue)
                        .frame(width: 32, height: 32)
                        .background(PoolPalette.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("累计 \(PoolFormat.tokens(summary.tokens.allTime.total)) Tokens")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.primary)
                        Text("今日 \(PoolFormat.tokens(summary.tokens.today.total)) · 缓存命中 \(PoolFormat.percent1(summary.tokens.allTime.cacheHitRate))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
        }
        .cpaCard()
    }

    @ViewBuilder
    private func runtimeCell(label: String, value: String, accent: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(accent)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - Detailed Pool Window Card (Clock Reset + Pace Badge + Click-to-Inspect Sub-accounts)

private struct DetailedPoolWindowCard: View {
    let title: String
    let window: PoolWindow
    let provider: String
    let groupName: String
    let accounts: [SubAccount]
    @Binding var isExpanded: Bool
    let onInspectAccount: (SubAccount) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.spring(duration: 0.25)) { isExpanded.toggle() }
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 6) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        if let pace = PoolFormat.paceBadge(remaining: window.remainingPercent, paceRemaining: window.paceRemainingPercent) {
                            Text(pace.text)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(pace.tint)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(pace.tint.opacity(0.12), in: Capsule())
                        }
                        Spacer()
                        if window.nextRefillPercent > 0, window.nextResetAt != nil {
                            Text("↻ +\(window.nextRefillPercent)%")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(PoolPalette.greenText)
                        }
                    }

                    HStack(alignment: .lastTextBaseline, spacing: 6) {
                        Text("\(window.remainingPercent)%")
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .fixedSize()
                            .foregroundStyle(.primary)
                        ViewThatFits(in: .horizontal) {
                            Text("剩余 · 已用 \(window.usedPercent)%").fixedSize()
                            Text("已用 \(window.usedPercent)%").fixedSize()
                            Text("剩余")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        Spacer(minLength: 0)
                        if let clock = PoolFormat.resetClock(resetAt: window.nextResetAt) {
                            Label(clock, systemImage: "clock")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .layoutPriority(1)
                        }
                    }

                    GreenControlBar(
                        remainingPercent: window.remainingPercent,
                        paceRemainingPercent: window.paceRemainingPercent,
                        leftText: "\(window.available)/\(window.total) 账号可用",
                        rightPill: window.nextResetAt != nil ? PoolFormat.resetCountdown(resetAt: window.nextResetAt) : (window.remainingPercent == 100 ? "全部满额" : "回补时间未知"),
                        height: 38,
                        showChevron: true,
                        isExpanded: isExpanded
                    )
                }
            }
            .buttonStyle(.plain)

            if isExpanded && !accounts.isEmpty {
                Divider()
                VStack(spacing: 10) {
                    ForEach(accounts) { acct in
                        if let aw = extractWindow(from: acct) {
                            Button {
                                onInspectAccount(acct)
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 6) {
                                        Text(acct.name)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(acct.plan.uppercased())
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 1)
                                            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 4))
                                        if let sub = PoolFormat.subscriptionRemaining(until: acct.subscriptionUntil) {
                                            Text(sub.short)
                                                .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                                                .foregroundStyle(sub.tint)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(sub.tint.opacity(0.12), in: Capsule())
                                        }
                                        Spacer()
                                        if let clk = PoolFormat.resetClock(resetAt: aw.resetAt) {
                                            Text(clk)
                                                .font(.system(size: 10).monospacedDigit())
                                                .foregroundStyle(.tertiary)
                                        }
                                        Text("\(aw.remainingPercent)%")
                                            .font(.caption.weight(.bold).monospacedDigit())
                                            .foregroundStyle(aw.remainingPercent > 0 ? PoolPalette.greenText : .secondary)
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 9, weight: .semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    GreenControlBar(
                                        remainingPercent: aw.remainingPercent,
                                        paceRemainingPercent: aw.paceRemainingPercent,
                                        leftText: "",
                                        rightPill: PoolFormat.resetCountdown(resetAt: aw.resetAt),
                                        height: 25
                                    )
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .cpaCard(padding: 15, cornerRadius: 16)
    }

    private func extractWindow(from acct: SubAccount) -> AccountQuotaWindow? {
        if let groups = acct.quotaGroups {
            if let g = groups.first(where: { $0.groupName == groupName }),
               let w = g.windows.first(where: { $0.id == window.id || $0.label == window.label }) {
                return w
            }
            for g in groups {
                if let w = g.windows.first(where: { $0.id == window.id }) { return w }
            }
        }
        if provider == "codex" || provider == "claude" {
            if window.stableId.contains("5h") || title.contains("5") {
                return acct.session.map { AccountQuotaWindow(id: "codex-5h", label: "5 小时", remainingPercent: $0.remainingPercent, usedPercent: $0.usedPercent, resetAt: $0.resetAt, paceRemainingPercent: $0.paceRemainingPercent) }
            } else {
                return acct.weekly.map { AccountQuotaWindow(id: "codex-weekly", label: "每周", remainingPercent: $0.remainingPercent, usedPercent: $0.usedPercent, resetAt: $0.resetAt, paceRemainingPercent: $0.paceRemainingPercent) }
            }
        }
        return nil
    }
}
