import SwiftUI
import Charts

/// Detailed Usage & Cost Analytics modeled after EasyCLIProxyAPI (`ecpa_4.png`):
/// - 3 Sub-tabs: 统计总览 | 费用与模型 | 请求明细 (tappable for per-request inspector!)
struct UsageView: View {
    @ObservedObject var vm: PoolViewModel
    @Environment(\.colorScheme) private var scheme

    @State private var subTab = 0 // 0: 总览, 1: 费用与模型, 2: 请求明细
    @State private var rangeIndex = 3
    @State private var requestSearch = ""
    @State private var onlyFailed = false
    @State private var inspectedRequest: RequestRecord?
    @State private var exportDetails = false

    private var period: TokenPeriod? {
        guard let t = vm.summary?.tokens else { return nil }
        switch rangeIndex {
        case 0: return t.today
        case 1: return t.week
        case 2: return t.month
        default: return t.allTime
        }
    }

    var body: some View {
        NavigationStack {
            let records = subTab == 2 ? filteredRecords : []
            PoolPage { pane in
                if let monitor = vm.summary?.monitor, monitor.usage == "queue" {
                    Text("累计仅含本服务已采集且保留的记录，最长 90 天。未配置单价的模型不计入估算费用。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if vm.summary?.monitor?.usage == "off" {
                    ContentUnavailableView("用量采集已关闭", systemImage: "chart.bar",
                        description: Text("如已有其他统计服务，请保留当前设置。队列中的请求只能由一个服务读取。"))
                    Button("查看服务状态") {
                        vm.consoleTab = 3
                        vm.selectedTab = .console
                    }
                    .buttonStyle(.bordered)
                } else {
                    PoolSectionPicker(title: "视图", selection: $subTab,
                                      titles: ["统计总览", "费用与模型", "请求明细"], pane: pane)
                    switch subTab {
                    case 0: overviewSummary(pane)
                    case 1: costSummary(pane)
                    default: requestFilters(pane, records: records)
                    }
                }
            } detail: { pane in
                if vm.summary?.monitor?.usage != "off" {
                    switch subTab {
                    case 0: overviewCharts(pane)
                    case 1: modelBreakdown(pane)
                    default: requestRecordsContent(pane, records: records)
                    }
                } else if pane.mode == .columns {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("现在可以查看", systemImage: "rectangle.grid.2x2").font(.headline)
                        Text("查看账号状态和上游已返回的额度，无需开启用量采集。").foregroundStyle(.secondary)
                        Button("查看额度") { vm.selectedTab = .dashboard }.buttonStyle(.bordered)
                    }
                    .cpaCard()
                }
            }
            .background(PoolPalette.canvasBackground(scheme))
            .navigationTitle("使用记录")
            .toolbar {
                PoolMenuToolbar()
                ToolbarItemGroup(placement: .primaryAction) {
                    if let summary = vm.summary, summary.monitor?.usage != "off", let jsonText = exportUsageJSON(summary.tokens) {
                        Menu {
                            ShareLink(item: jsonText, preview: SharePreview("PoolMonitor 用量汇总.json")) {
                                Label("仅分享用量汇总", systemImage: "chart.bar")
                            }
                            Button("导出详细用量…", systemImage: "doc.text.magnifyingglass") { exportDetails = true }
                        } label: {
                            Label("分享用量", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button {
                        Task { await vm.refresh(fresh: false) }
                    } label: {
                        Label("刷新用量", systemImage: "arrow.clockwise")
                    }
                }
            }
            .refreshable {
                await vm.refresh(fresh: false)
            }
            .sheet(item: $inspectedRequest) { rec in
                RequestDetailSheet(record: rec)
            }
            .sheet(isPresented: $exportDetails) {
                VStack(alignment: .leading, spacing: 18) {
                    Label("导出详细用量", systemImage: "exclamationmark.shield").font(.headline)
                    Text("详细 JSON 可能包含账号标识、邮箱、模型名、请求 ID、时间和费用。只发送给可信接收方。公开反馈请改用示例数据。")
                    if let stats = vm.summary?.tokens, let data = try? JSONEncoder().encode(stats) {
                        ShareLink(item: String(decoding: data, as: UTF8.self),
                                  preview: SharePreview("PoolMonitor 详细用量.json")) {
                            Label("确认并选择分享对象", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    Button("取消", role: .cancel) { exportDetails = false }
                }
                .padding(24)
                .presentationDetents([.medium, .large])
            }
        }
    }

    // MARK: - Tab 0: Overview + Swift Charts

    @ViewBuilder
    private func overviewSummary(_ pane: PoolPane) -> some View {
        let stacked = pane.largeText || pane.contentWidth < 336
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                             : AnyLayout(HStackLayout(spacing: 12))
        layout {
            let rangeColumns = pane.largeText && pane.contentWidth < 440 ? 2 : 4
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: rangeColumns), spacing: 6) {
                ForEach([(0, "今日"), (1, "7 天"), (2, "30 天"), (3, "累计")], id: \.0) { idx, label in
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) { rangeIndex = idx }
                    } label: {
                        Text(label)
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(
                                Capsule().fill(rangeIndex == idx ? PoolPalette.greenStart : PoolPalette.cardBackground(scheme))
                            )
                            .overlay(
                                Capsule().strokeBorder(rangeIndex == idx ? Color.clear : PoolPalette.cardBorder(scheme), lineWidth: 0.8)
                            )
                            .foregroundStyle(rangeIndex == idx ? .white : .primary)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(rangeIndex == idx ? .isSelected : [])
                }
            }
            .frame(maxWidth: stacked ? .infinity : 350)
            if !stacked { Spacer(minLength: 0) }
            if let count = vm.summary?.tokens.allTime.requests, count > 0 {
                HStack(spacing: 5) {
                    Circle().fill(PoolPalette.greenStart).frame(width: 6, height: 6)
                    Text("累计 \(count) 条")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .layoutPriority(1)
            }
        }

        if let p = period {
            // Use divisors of six so the final row never leaves an orphan card.
            let count = pane.usageMetricColumns
            let kpiCols = Array(repeating: GridItem(.flexible(), spacing: 10), count: count)
            LazyVGrid(columns: kpiCols, spacing: 10) {
                MetricCell(label: "请求总数", value: "\(p.requests)", tint: .primary)
                MetricCell(label: "Token 总量", value: PoolFormat.tokens(p.total), tint: PoolPalette.blue)
                MetricCell(label: "成功率", value: p.requests > 0 ? PoolFormat.percent1(p.successRate) : "—", tint: PoolPalette.greenStart)
                MetricCell(label: "缓存命中率", value: p.input > 0 ? PoolFormat.percent1(p.cacheHitRate) : "—", tint: PoolPalette.amber)
                MetricCell(label: "预估成本", value: PoolFormat.usd(p.estimatedCostUsd), tint: PoolPalette.indigo)
                MetricCell(label: "缓存省下", value: PoolFormat.usd(p.savedCostUsd), tint: PoolPalette.greenText)
            }
        }
    }

    @ViewBuilder
    private func overviewCharts(_ pane: PoolPane) -> some View {
        if let p = period, let stats = vm.summary?.tokens {
            let chartCols = Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top),
                                  count: pane.isWide ? 2 : 1)
            let chartWidth = pane.isWide ? (pane.contentWidth - 14) / 2 : pane.contentWidth
            let stackLegend = pane.largeText || chartWidth < 300
            let rankLayout = stackLegend ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                                         : AnyLayout(HStackLayout(spacing: 6))
            LazyVGrid(columns: chartCols, spacing: 14) {
                trendChartCard(buckets: stats.timeline ?? [], largeText: pane.largeText, width: chartWidth)
                compositionDonutCard(period: p, stackLegend: stackLegend, largeText: pane.largeText,
                                     compact: !stackLegend && chartWidth < 348)
            }

            // Quick Top Models & Accounts preview
            LazyVGrid(columns: chartCols, spacing: 14) {
                if !stats.byModel.isEmpty {
                    let maxTok = max(1, stats.byModel.map(\.total).max() ?? 1)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("模型消耗排行").font(.subheadline.weight(.semibold))
                            Spacer()
                            Button("费用详情 →") { subTab = 1 }
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(PoolPalette.blue)
                        }
                        ForEach(Array(stats.byModel.prefix(6).enumerated()), id: \.element.id) { idx, item in
                            VStack(alignment: .leading, spacing: 5) {
                                rankLayout {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(PoolPalette.chartColors[idx % PoolPalette.chartColors.count])
                                            .frame(width: 7, height: 7)
                                        Text(item.model).font(.caption.weight(.medium)).lineLimit(1)
                                    }
                                    if !stackLegend { Spacer(minLength: 0) }
                                    Text("\(PoolFormat.tokens(item.total)) · \(PoolFormat.usd(item.estimatedCostUsd))")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(pane.largeText ? nil : 1)
                                        .minimumScaleFactor(0.85)
                                        .layoutPriority(1)
                                }
                                CompactGreenBar(
                                    percent: Int((Double(item.total) / Double(maxTok) * 100.0).rounded()),
                                    height: 6,
                                    tint: PoolPalette.chartColors[idx % PoolPalette.chartColors.count]
                                )
                            }
                        }
                    }
                    .cpaCard()
                }

                if !stats.byAccount.isEmpty {
                    let maxTok = max(1, stats.byAccount.map(\.total).max() ?? 1)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("子号消耗排行").font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("\(stats.byAccount.count) 账号").font(.caption2).foregroundStyle(.secondary)
                        }
                        ForEach(stats.byAccount.prefix(6)) { item in
                            VStack(alignment: .leading, spacing: 5) {
                                rankLayout {
                                    Text(item.account).font(.caption.weight(.medium)).lineLimit(1).truncationMode(.middle)
                                    if !stackLegend { Spacer(minLength: 0) }
                                    Text("\(PoolFormat.tokens(item.total)) · \(item.requests)次")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(pane.largeText ? nil : 1)
                                        .minimumScaleFactor(0.85)
                                        .layoutPriority(1)
                                }
                                CompactGreenBar(
                                    percent: Int((Double(item.total) / Double(maxTok) * 100.0).rounded()),
                                    height: 6
                                )
                            }
                        }
                    }
                    .cpaCard()
                }
            }
        } else {
            ContentUnavailableView("暂无用量数据", systemImage: "chart.bar")
                .padding(.top, 50)
        }
    }

    // MARK: - Tab 1: Detailed Cost & Per-Model / Per-Account Table

    @ViewBuilder
    private func costSummary(_ pane: PoolPane) -> some View {
        if let stats = vm.summary?.tokens {
            let stacked = pane.largeText || pane.contentWidth < 362
            let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                                 : AnyLayout(HStackLayout(spacing: 12))
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    Text("累计等效 API 价值")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(PoolFormat.usd(stats.allTime.estimatedCostUsd.map { $0 + (stats.allTime.savedCostUsd ?? 0) }))
                        .font(.title2.weight(.bold).monospacedDigit())
                    Text("按官方标准单价估算（实际走订阅零额外费用）")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                if stacked { Divider() } else { Spacer() }
                VStack(alignment: stacked ? .leading : .trailing, spacing: 4) {
                    Text("Prompt Cache 省下")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(PoolFormat.usd(stats.allTime.savedCostUsd))
                        .font(.title3.weight(.bold).monospacedDigit())
                        .foregroundStyle(PoolPalette.greenText)
                    Text("折后等效 \(PoolFormat.usd(stats.allTime.estimatedCostUsd))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(PoolPalette.blue)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cpaCard()
        }
    }

    @ViewBuilder
    private func modelBreakdown(_ pane: PoolPane) -> some View {
        if let stats = vm.summary?.tokens, !stats.byModel.isEmpty {
            let cardWidth = pane.isWide ? (pane.contentWidth - 12) / 2 : pane.contentWidth
            let compact = pane.largeText || cardWidth < 318
            let cellCount = pane.largeText && cardWidth < 330 ? 1 : (compact ? 2 : 3)
            let cells = Array(repeating: GridItem(.flexible(), spacing: 8), count: cellCount)
            let savings = compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                  : AnyLayout(HStackLayout(spacing: 6))
            VStack(alignment: .leading, spacing: 10) {
                Text("各模型详细 Token 与成本拆解")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 2)

                let cols = pane.isWide
                    ? [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
                    : [GridItem(.flexible())]
                LazyVGrid(columns: cols, spacing: 12) {
                    ForEach(Array(stats.byModel.enumerated()), id: \.element.id) { idx, item in
                        let tint = PoolPalette.chartColors[idx % PoolPalette.chartColors.count]
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Circle().fill(tint).frame(width: 8, height: 8)
                                Text(item.model)
                                    .font(.subheadline.weight(.bold))
                                    .lineLimit(1)
                                Spacer()
                                Text(PoolFormat.usd(item.estimatedCostUsd))
                                    .font(.subheadline.weight(.bold).monospacedDigit())
                                    .foregroundStyle(PoolPalette.blue)
                            }

                            LazyVGrid(columns: cells, spacing: 8) {
                                miniKV("请求数", "\(item.requests) 次")
                                miniKV("输入", PoolFormat.tokens(item.input))
                                miniKV("输出", PoolFormat.tokens(item.output))
                                miniKV("缓存读取", PoolFormat.tokens(item.cached))
                                miniKV("思考", PoolFormat.tokens(item.reasoning))
                                miniKV("缓存命中", PoolFormat.percent1(item.cacheHitRate))
                            }

                            if (item.savedCostUsd ?? 0) > 0 {
                                savings {
                                    Label("缓存命中已节省 \(PoolFormat.usd(item.savedCostUsd))", systemImage: "bolt.fill")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(PoolPalette.greenText)
                                    if !compact { Spacer(minLength: 0) }
                                    Text("总计 \(PoolFormat.tokens(item.total))")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .cpaCard(padding: 14, cornerRadius: 15)
                    }
                }
            }
        } else {
            ContentUnavailableView("暂无模型用量明细", systemImage: "chart.bar")
        }
    }

    @ViewBuilder
    private func miniKV(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.system(size: 10)).foregroundStyle(.secondary)
            Text(v).font(.caption.weight(.semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(7)
        .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: - Swift Charts

    @ViewBuilder
    private func trendChartCard(buckets: [TimelineBucket], largeText: Bool, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Token 趋势").font(.subheadline.weight(.semibold))
                Spacer()
                Text("按模型堆叠").font(.caption2).foregroundStyle(.secondary)
            }

            if buckets.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "chart.bar.xaxis").font(.title2).foregroundStyle(.tertiary)
                    Text("产生代理请求后自动绘制趋势图").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 170)
            } else {
                let uniqueModels = Array(NSOrderedSet(array: buckets.map(\.model))).compactMap { $0 as? String }
                let times = Array(NSOrderedSet(array: buckets.map(\.bucket))).compactMap { $0 as? String }
                let labelWidth = max(42, CGFloat(times.map(\.count).max() ?? 0) * 7 + 8)
                let maxLabels = max(1, Int((width - 90) / (largeText ? 1.5 * labelWidth : labelWidth)))
                let step = max(1, (times.count + maxLabels - 1) / maxLabels)
                let labels = stride(from: 0, to: times.count, by: step).map { times[$0] }
                Chart(buckets) { item in
                    BarMark(x: .value("时间", item.bucket), y: .value("Tokens", item.total))
                        .foregroundStyle(by: .value("模型", item.model))
                        .cornerRadius(4)
                }
                .chartForegroundStyleScale(
                    domain: uniqueModels,
                    range: uniqueModels.indices.map { PoolPalette.chartColors[$0 % PoolPalette.chartColors.count] }
                )
                .chartXAxis {
                    AxisMarks(values: labels) { mark in
                        AxisValueLabel {
                            if let text = mark.as(String.self) {
                                Text(text).font(.caption2.monospacedDigit()).fixedSize()
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { val in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                            .foregroundStyle(Color.primary.opacity(0.1))
                        AxisValueLabel {
                            if let intVal = val.as(Int.self) {
                                Text(PoolFormat.tokens(intVal)).font(.caption2.monospacedDigit())
                            }
                        }
                    }
                }
                .chartLegend(position: .top, alignment: .leading, spacing: 8)
                .frame(height: largeText ? 255 : 190)
            }
        }
        .cpaCard()
    }

    @ViewBuilder
    private func compositionDonutCard(period p: TokenPeriod, stackLegend: Bool, largeText: Bool,
                                      compact: Bool) -> some View {
        let slices: [(String, Int, Color)] = [
            ("未缓存输入", p.uncachedInput, PoolPalette.blue),
            ("缓存读取", p.cached, PoolPalette.amber),
            ("思考推理", p.reasoning, PoolPalette.indigo),
            ("输出", p.output, PoolPalette.greenStart),
        ]
        let sliceTotal = max(1, slices.reduce(0) { $0 + $1.1 })

        VStack(alignment: .leading, spacing: 14) {
            Text("Token 构成").font(.subheadline.weight(.semibold))

            let layout = stackLegend ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(spacing: compact ? 10 : 16))
            layout {
                ZStack {
                    Chart(slices, id: \.0) { item in
                        SectorMark(angle: .value("Tokens", max(item.1, 0)), innerRadius: .ratio(0.64), angularInset: 2)
                            .cornerRadius(4)
                            .foregroundStyle(item.2)
                    }
                    .frame(width: compact ? 114 : 124, height: compact ? 114 : 124)

                    VStack(spacing: 1) {
                        Text(PoolFormat.percent1(p.cacheHitRate))
                            .font(.system(size: compact ? 15 : 17, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("缓存命中").font(.system(size: 9.5)).foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 9) {
                    ForEach(slices, id: \.0) { name, val, color in
                        let pct = Int((Double(val) / Double(sliceTotal) * 100.0).rounded())
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: compact ? 3 : 5) {
                                Circle().fill(color).frame(width: 6, height: 6)
                                Text(name).font(.caption2).foregroundStyle(.secondary)
                                Spacer(minLength: 0)
                                Text(PoolFormat.tokens(val)).font(.caption2.weight(.semibold).monospacedDigit())
                                Text("\(pct)%").font(.caption2.monospacedDigit()).foregroundStyle(.tertiary)
                                    .frame(minWidth: compact ? 24 : 30, alignment: .trailing)
                            }
                            .lineLimit(largeText ? nil : 1)
                            .minimumScaleFactor(0.82)
                            CompactGreenBar(percent: pct, height: 4, tint: color)
                        }
                    }
                }
            }

            let detailLayout = stackLegend ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                           : AnyLayout(HStackLayout(spacing: 12))
            detailLayout {
                Label("请求明细", systemImage: "waveform.path.ecg")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                if !stackLegend { Spacer(minLength: 0) }
                let valuesLayout = largeText ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                             : AnyLayout(HStackLayout(spacing: 14))
                valuesLayout {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("成功").font(.system(size: 10)).foregroundStyle(.secondary)
                        Text("\(p.successRequests)").font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(PoolPalette.greenStart)
                    }
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("失败").font(.system(size: 10)).foregroundStyle(.secondary)
                        Text("\(p.failedRequests)").font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(p.failedRequests > 0 ? PoolPalette.rose : .secondary)
                    }
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("均次 Token").font(.system(size: 10)).foregroundStyle(.secondary)
                        Text(PoolFormat.tokens(p.requests > 0 ? p.total / p.requests : 0)).font(.caption.weight(.bold).monospacedDigit())
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .cpaCard()
    }

    // MARK: - Tab 2: Request Records (Tappable for Inspector!)

    private var filteredRecords: [RequestRecord] {
        (vm.summary?.tokens.recentRequests ?? []).filter { rec in
            if onlyFailed && !rec.failed { return false }
            let q = requestSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if q.isEmpty { return true }
            return rec.model.lowercased().contains(q) || rec.account.lowercased().contains(q)
        }
    }

    @ViewBuilder
    private func requestFilters(_ pane: PoolPane, records: [RequestRecord]) -> some View {
        let layout = pane.largeText ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                    : AnyLayout(HStackLayout(spacing: 8))
        layout {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.caption).foregroundStyle(.secondary)
                TextField("搜索模型或子号...", text: $requestSearch)
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(PoolPalette.cardBackground(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(PoolPalette.cardBorder(scheme), lineWidth: 0.8))

            Button { onlyFailed.toggle() } label: {
                Text("仅失败")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(onlyFailed ? PoolPalette.rose.opacity(0.16) : PoolPalette.cardBackground(scheme)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(onlyFailed ? PoolPalette.rose.opacity(0.5) : PoolPalette.cardBorder(scheme), lineWidth: 0.8))
                    .foregroundStyle(onlyFailed ? PoolPalette.rose : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(onlyFailed ? .isSelected : [])
        }
        if pane.isSplit {
            let failures = records.filter(\.failed).count
            let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: pane.largeText ? 1 : 2)
            LazyVGrid(columns: columns, spacing: 10) {
                MetricCell(label: "匹配请求", value: "\(records.count)", tint: .primary)
                MetricCell(label: "其中失败", value: "\(failures)", tint: failures == 0 ? .secondary : PoolPalette.rose)
            }
        }
    }

    @ViewBuilder
    private func requestRecordsContent(_ pane: PoolPane, records: [RequestRecord]) -> some View {
        if records.isEmpty {
            ContentUnavailableView("没有匹配的请求记录", systemImage: "tray", description: Text("最近 60 条代理请求将显示在此处"))
                .padding(.top, 40)
        } else {
            let columns = Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: pane.isWide ? 2 : 1)
            let cardWidth = pane.isWide ? (pane.contentWidth - 12) / 2 : pane.contentWidth
            let pills = Array(repeating: GridItem(.flexible(), spacing: 6), count: cardWidth < 330 ? 2 : 4)
            let stacked = pane.largeText || cardWidth < 320
            let fields = stacked
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 8))
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(records) { rec in
                    Button { inspectedRequest = rec } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Circle().fill(rec.failed ? PoolPalette.rose : PoolPalette.greenStart).frame(width: 8, height: 8)
                                Text(rec.model).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                                Spacer()
                                Text(PoolFormat.recordTime(rec.tsMs)).font(.caption2.monospacedDigit()).foregroundStyle(.tertiary)
                                Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(.tertiary)
                            }
                            fields {
                                Text("\(rec.provider.uppercased()) · \(rec.account)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                if !stacked { Spacer(minLength: 0) }
                                Text("\(PoolFormat.tokens(rec.total)) · \(PoolFormat.usd(rec.estimatedCostUsd))")
                                    .font(.caption.weight(.bold).monospacedDigit())
                                    .foregroundStyle(PoolPalette.blue)
                                    .layoutPriority(1)
                            }
                            LazyVGrid(columns: pills, alignment: .leading, spacing: 6) {
                                tokenPill("入", rec.input, PoolPalette.blue)
                                tokenPill("缓", rec.cached, PoolPalette.amber)
                                if rec.reasoning > 0 { tokenPill("思", rec.reasoning, PoolPalette.indigo) }
                                tokenPill("出", rec.output, PoolPalette.greenStart)
                            }
                        }
                        .cpaCard(padding: 13, cornerRadius: 14)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func tokenPill(_ prefix: String, _ value: Int, _ color: Color) -> some View {
        HStack(spacing: 3) {
            Text(prefix).font(.system(size: 10, weight: .semibold)).foregroundStyle(color)
            Text(PoolFormat.tokens(value)).font(.system(size: 10.5, weight: .medium).monospacedDigit()).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.82)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color.opacity(0.10), in: Capsule())
    }

    private func exportUsageJSON(_ stats: TokenStats) -> String? {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(stats.shareableTotals) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

// MARK: - Single Request Detail Inspector Sheet

private struct RequestDetailSheet: View {
    let record: RequestRecord
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("请求概览") {
                    LabeledContent("状态") {
                        Text(record.failed ? "失败" : "成功")
                            .fontWeight(.semibold)
                            .foregroundStyle(record.failed ? PoolPalette.rose : PoolPalette.greenText)
                    }
                    LabeledContent("模型", value: record.model)
                    LabeledContent("平台", value: record.provider.uppercased())
                    LabeledContent("调度子号", value: record.account)
                    LabeledContent("请求时间", value: PoolFormat.recordTime(record.tsMs))
                    LabeledContent("请求 ID") {
                        Text(record.id)
                            .font(.caption.monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                Section("Token 精细拆解") {
                    LabeledContent("总 Token", value: "\(record.total.formatted()) (\(PoolFormat.tokens(record.total)))")
                    LabeledContent("总输入 Input", value: record.input.formatted())
                    LabeledContent("未缓存输入", value: record.uncachedInput.formatted())
                    LabeledContent("缓存读取 Cached", value: "\(record.cached.formatted()) (\(PoolFormat.percent1(record.cacheHitRate)))")
                    LabeledContent("思考 Reasoning", value: record.reasoning.formatted())
                    LabeledContent("输出 Output", value: record.output.formatted())
                    LabeledContent("等效成本估值", value: PoolFormat.usd(record.estimatedCostUsd))
                }
            }
            .navigationTitle("请求详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成", systemImage: "checkmark") { dismiss() }
                }
            }
        }
    }
}

private struct MetricCell: View {
    @ScaledMetric(relativeTo: .headline) private var valueSize: CGFloat = 19
    let label: String
    let value: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            Text(value)
                .font(.system(size: valueSize, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cpaCard(padding: 12, cornerRadius: 13)
    }
}
