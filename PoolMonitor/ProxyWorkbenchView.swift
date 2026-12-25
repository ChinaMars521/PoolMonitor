import SwiftUI

/// CLIProxyAPI v8 Full API Workbench:
/// - Sub-tabs: 上游渠道 (ecpa_3.png) | 路由与密钥 | 模型测速 | 插件
struct ProxyWorkbenchView: View {
    @ObservedObject var vm: PoolViewModel
    @Environment(\.colorScheme) private var scheme

    @State private var revealedKeys: Set<String> = []
    @State private var showAddKeyAlert = false
    @State private var customKeyInput = ""
    @State private var modelSearch = ""
    @State private var pluginSubMode = 0 // 0: 已安装, 1: 插件商店
    @State private var pluginSearch = ""
    @State private var pluginFilter = "全部"
    @State private var deletePluginTarget: (id: String, name: String)?

    static let families: [(id: String, name: String, defaultBase: String)] = [
        ("openai-compatibility", "OpenAI 兼容", "https://api.openai.com/v1"),
        ("codex", "Codex API", "https://api.openai.com/v1"),
        ("claude", "Claude API", "https://api.anthropic.com"),
        ("gemini", "Gemini API", "https://generativelanguage.googleapis.com"),
        ("xai", "xAI API", "https://api.x.ai/v1"),
        ("meta", "Meta API", ""),
        ("vertex", "Vertex AI", ""),
    ]

    var body: some View {
        NavigationStack {
            PoolPage { pane in
                if vm.permissions != nil {
                    let groups = Dictionary(grouping: vm.summary?.accounts ?? [], by: \.provider)
                    VStack(alignment: .leading, spacing: 12) {
                        Label("平台健康", systemImage: "chart.bar").font(.headline)
                        if groups.isEmpty { Text("暂无账号").foregroundStyle(.secondary) }
                        ForEach(groups.keys.sorted(), id: \.self) { provider in
                            let accounts = groups[provider] ?? []
                            let healthy = accounts.filter { $0.healthy && !$0.disabled }.count
                            LabeledContent(provider, value: "\(healthy) / \(accounts.count) 健康")
                            CompactGreenBar(percent: 100 * healthy / max(1, accounts.count), height: 5)
                        }
                        Button("查看账号与模型") { vm.selectedTab = .accounts }.buttonStyle(.bordered)
                    }
                    .cpaCard()
                } else {
                    PoolModulePicker(title: "工作台模块", selection: $vm.selectedProxySubTab,
                                     titles: ["上游渠道", "路由与密钥", "模型测速", "插件"],
                                     icons: ["arrow.triangle.branch", "key", "gauge.with.dots.needle.67percent", "puzzlepiece.extension"],
                                     pane: pane)
                }
            } detail: { pane in
                if let status = vm.permissions {
                    ServiceStatusCard(status: status)
                    VStack(alignment: .leading, spacing: 12) {
                        Label("当前服务仅提供监控接口", systemImage: "lock.shield").font(.headline)
                        Text("路由配置、上游密钥、实际测速和插件需要支持相应接口的完整管理代理。查看单个账号支持的模型，请打开账号详情。")
                            .foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                    .cpaCard()
                } else if let srv = vm.summary?.server {
                    switch vm.selectedProxySubTab {
                    case 0: upstreamProvidersView(srv)
                    case 1: routingAndKeysView(srv, pane: pane)
                    case 2: modelsPingView(srv, pane: pane)
                    default: pluginsView(srv, pane: pane)
                    }
                } else {
                    ContentUnavailableView(
                        "暂无代理配置数据",
                        systemImage: "arrow.triangle.branch",
                        description: Text("请下拉刷新同步 CLIProxyAPI v8 运行状态")
                    )
                }
            }
            .background(PoolPalette.canvasBackground(scheme))
            .navigationTitle(vm.permissions == nil ? "API 与路由" : "平台与服务")
            .toolbar {
                PoolMenuToolbar()
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task { await vm.refresh(fresh: false) }
                    } label: {
                        Label(vm.isUpdatingConfig ? "更新中" : "刷新路由", systemImage: "arrow.clockwise")
                    }
                    .disabled(vm.isUpdatingConfig)
                }
            }
            .refreshable { await vm.refresh(fresh: false) }
            .alert("新增客户端访问密钥", isPresented: $showAddKeyAlert) {
                SecureField("留空自动生成", text: $customKeyInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("取消", role: .cancel) { customKeyInput = "" }
                Button("添加") { Task { await addClientKey() } }
            } message: {
                Text("添加到 CLIProxyAPI v8 的 access.api-keys，立即生效无需重启。")
            }
            .confirmationDialog(
                "确认卸载插件？",
                isPresented: Binding(get: { deletePluginTarget != nil }, set: { if !$0 { deletePluginTarget = nil } }),
                titleVisibility: .visible
            ) {
                if let target = deletePluginTarget {
                    Button("卸载 \(target.name)", role: .destructive) {
                        Task { await vm.deletePlugin(id: target.id, name: target.name) }
                        deletePluginTarget = nil
                    }
                }
                Button("取消", role: .cancel) { deletePluginTarget = nil }
            } message: {
                Text("将从服务器插件目录移除该插件文件与配置。")
            }
        }
    }

    // MARK: - Tab 0: Upstream AI Provider Channels (EasyCLIProxyAPI ecpa_3.png!)

    @ViewBuilder
    private func upstreamProvidersView(_ srv: ServerSnapshot) -> some View {
        let allProviders = srv.providers ?? [:]
        let selectedFamily = vm.selectedProxyFamily
        let currentGroups = allProviders[selectedFamily] ?? []
        let activeSpec = Self.families.first(where: { $0.id == selectedFamily }) ?? Self.families[0]

        // Brand pill selector bar
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Self.families, id: \.id) { fam in
                    let count = (allProviders[fam.id] ?? []).count
                    let isSel = fam.id == selectedFamily
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) { vm.selectedProxyFamily = fam.id }
                    } label: {
                        HStack(spacing: 6) {
                            Text(fam.name)
                                .font(.caption.weight(.semibold))
                            Text("\(count)")
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(
                                    Capsule().fill(isSel ? Color.white.opacity(0.24) : Color.primary.opacity(0.08))
                                )
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(isSel ? PoolPalette.greenStart : PoolPalette.cardBackground(scheme))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(isSel ? Color.clear : PoolPalette.cardBorder(scheme), lineWidth: 0.8)
                        )
                        .foregroundStyle(isSel ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        // Channel Group Panel
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(activeSpec.name).font(.headline)
                    Text("\(currentGroups.count) 个上游渠道组 · 直接写入 v8 config/api-keys")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    vm.openAddProvider(family: activeSpec.id, defaultBaseURL: activeSpec.defaultBase)
                } label: {
                    Label("添加渠道", systemImage: "plus")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(scheme == .dark ? Color.white : Color(red: 0.11, green: 0.12, blue: 0.14)))
                        .foregroundStyle(scheme == .dark ? .black : .white)
                }
                .buttonStyle(.plain)
            }

            if currentGroups.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "network")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                    Text("尚未添加 \(activeSpec.name) 上游渠道")
                        .font(.subheadline.weight(.medium))
                    Text("支持接入第三方中转站或官方 API Key，与 OAuth 订阅池统一路由转发。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else {
                VStack(spacing: 10) {
                    ForEach(Array(currentGroups.enumerated()), id: \.offset) { idx, group in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(group.name)
                                    .font(.subheadline.weight(.bold))
                                if !group.prefix.isEmpty {
                                    Text(group.prefix)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(PoolPalette.blue)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(PoolPalette.blue.opacity(0.12), in: Capsule())
                                }
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { !group.disabled },
                                    set: { isOn in
                                        var updated = currentGroups
                                        updated[idx].disabled = !isOn
                                        Task {
                                            _ = await vm.saveProviders(
                                                family: selectedFamily,
                                                groups: updated,
                                                toast: isOn ? "已启用渠道 \(group.name)" : "已停用渠道 \(group.name)"
                                            )
                                        }
                                    }
                                ))
                                .labelsHidden()
                                .tint(PoolPalette.greenStart)

                                Button(role: .destructive) {
                                    var updated = currentGroups
                                    updated.remove(at: idx)
                                    Task {
                                        _ = await vm.saveProviders(
                                            family: selectedFamily,
                                            groups: updated,
                                            toast: "已删除渠道 \(group.name)"
                                        )
                                    }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundStyle(PoolPalette.rose)
                                }
                                .buttonStyle(.plain)
                            }

                            if !group.baseUrl.isEmpty {
                                Text(group.baseUrl)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }

                            HStack(spacing: 10) {
                                if let firstKey = group.keys.first {
                                    Text(PoolFormat.maskKey(firstKey.apiKey))
                                        .font(.system(.caption2, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                }
                                Text("\(group.keys.count) 个 Key")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text("优先级 \(group.priority)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(12)
                        .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
        .cpaCard()
    }

    // MARK: - Tab 1: Routing Strategy + Client API Keys

    @ViewBuilder
    private func routingAndKeysView(_ srv: ServerSnapshot, pane: PoolPane) -> some View {
        let cols = pane.cardColumns(spacing: 14)

        LazyVGrid(columns: cols, spacing: 14) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("路由调度策略", systemImage: "arrow.triangle.branch")
                        .font(.headline)
                    Spacer()
                    Text(PoolFormat.routingLabel(srv.routingStrategy))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(PoolPalette.greenText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(PoolPalette.greenStart.opacity(0.13), in: Capsule())
                }

                let strategies: [(String, String, String)] = [
                    ("fill-first", "优先填满", "优先用满单个账号额度后再切换"),
                    ("round-robin", "轮询均衡", "按顺序将请求均匀分散到各可用账号"),
                    ("weighted-round-robin", "加权轮询", "按账号权重比例分配请求流量"),
                ]

                VStack(spacing: 8) {
                    ForEach(strategies, id: \.0) { id, title, desc in
                        let selected = srv.routingStrategy.lowercased() == id
                        Button {
                            guard !selected else { return }
                            Task { await vm.updateConfig(path: "routing/strategy", value: id, toast: "路由策略已切换为「\(title)」") }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected ? PoolPalette.greenStart : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                    Text(desc).font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(11)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(selected ? PoolPalette.greenStart.opacity(0.10) : PoolPalette.subtleSurface(scheme)))
                            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(selected ? PoolPalette.greenStart.opacity(0.45) : Color.clear, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(vm.isUpdatingConfig)
                    }
                }

                Divider()

                VStack(spacing: 12) {
                    configToggleRow("会话亲和性", "同一对话粘滞在同子号提升缓存命中", srv.sessionAffinity) { v in
                        Task { await vm.updateConfig(path: "routing/session-affinity", value: v, toast: v ? "已开启会话亲和" : "已关闭会话亲和") }
                    }
                    configToggleRow("关闭账号冷却", "遇到瞬时限流后不进入长时间冷却", srv.disableCooling) { v in
                        Task { await vm.updateConfig(path: "routing/cooldown/disable-cooling", value: v, toast: v ? "已关闭冷却" : "已开启自动冷却") }
                    }
                    configToggleRow("Token 用量采集", "持续记录请求与 Token 消耗到 SQLite", srv.usageStatsEnabled) { v in
                        Task { await vm.updateConfig(path: "observability/usage/usage-statistics-enabled", value: v, toast: v ? "已开启用量采集" : "已关闭用量采集") }
                    }
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("失败重试次数").font(.subheadline.weight(.medium))
                            Text("上游报错后自动故障转移重试").font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Stepper("\(srv.requestRetry) 次", value: Binding(
                            get: { srv.requestRetry },
                            set: { v in Task { await vm.updateConfig(path: "routing/retry/request-retry", value: v, toast: "重试次数已设为 \(v)") } }
                        ), in: 0...10)
                        .fixedSize()
                        .font(.caption.weight(.semibold).monospacedDigit())
                    }
                }
            }
            .cpaCard()

            // Client API Keys Card
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("客户端访问密钥").font(.headline)
                        Text("access.api-keys · 共 \(srv.apiKeys.count) 个 Key").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        customKeyInput = ""
                        showAddKeyAlert = true
                    } label: {
                        Label("添加 Key", systemImage: "plus")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(scheme == .dark ? Color.white : Color(red: 0.11, green: 0.12, blue: 0.14)))
                            .foregroundStyle(scheme == .dark ? .black : .white)
                    }
                    .buttonStyle(.plain)
                }

                VStack(spacing: 10) {
                    ForEach(Array(srv.apiKeys.enumerated()), id: \.offset) { idx, key in
                        let isRevealed = revealedKeys.contains(key)
                        HStack(spacing: 8) {
                            Image(systemName: "key.fill")
                                .font(.caption)
                                .foregroundStyle(PoolPalette.greenStart)
                                .frame(width: 28, height: 28)
                                .background(PoolPalette.greenStart.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Client Key #\(idx + 1)").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                                Text(isRevealed ? key : PoolFormat.maskKey(key))
                                    .font(.system(.caption, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            Button {
                                if isRevealed { revealedKeys.remove(key) } else { revealedKeys.insert(key) }
                            } label: {
                                Image(systemName: isRevealed ? "eye.slash" : "eye").font(.caption).foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            Button { vm.copy(key, label: "访问密钥 #\(idx + 1)") } label: {
                                Image(systemName: "doc.on.doc").font(.caption).foregroundStyle(PoolPalette.blue)
                            }
                            .buttonStyle(.plain)
                            if srv.apiKeys.count > 1 {
                                Button { Task { await deleteClientKey(at: idx, current: srv.apiKeys) } } label: {
                                    Image(systemName: "trash").font(.caption).foregroundStyle(PoolPalette.rose)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(11)
                        .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                }
            }
            .cpaCard()
        }
    }

    @ViewBuilder
    private func configToggleRow(_ title: String, _ subtitle: String, _ isOn: Bool, onChange: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { isOn }, set: { onChange($0) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium))
                Text(subtitle).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .tint(PoolPalette.greenStart)
        .disabled(vm.isUpdatingConfig)
    }

    // MARK: - Tab 2: Live Model Ping & Directory

    @ViewBuilder
    private func modelsPingView(_ srv: ServerSnapshot, pane: PoolPane) -> some View {
        let filtered = srv.models.filter { m in
            let q = modelSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return q.isEmpty || m.lowercased().contains(q)
        }

        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.caption).foregroundStyle(.secondary)
                TextField("搜索 \(srv.models.count) 个暴露模型...", text: $modelSearch)
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(PoolPalette.cardBackground(scheme), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(PoolPalette.cardBorder(scheme), lineWidth: 0.8))

            Button {
                Task { await vm.runQuickHealthCheck(maxModels: 4) }
            } label: {
                HStack(spacing: 5) {
                    if vm.isHealthChecking { ProgressView().scaleEffect(0.75).tint(.white) }
                    else { Image(systemName: "waveform.path.ecg").font(.caption) }
                    Text("批量测速").font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(PoolPalette.greenSolidGradient, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .disabled(vm.isHealthChecking)
        }

        let cols = pane.cardColumns(spacing: 10)

        LazyVGrid(columns: cols, spacing: 10) {
            ForEach(filtered, id: \.self) { modelID in
                let result = vm.modelTests[modelID]
                let isTesting = vm.testingModels.contains(modelID)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Circle().fill(modelTint(for: modelID)).frame(width: 8, height: 8)
                        Text(modelID)
                            .font(.system(.subheadline, design: .monospaced).weight(.medium))
                            .lineLimit(1)
                            .onTapGesture { vm.copy(modelID, label: "模型 \(modelID)") }
                        Spacer()

                        if let result {
                            Text(result.ok ? "\(result.latencyMs)ms" : "失败 \(result.statusCode)")
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .foregroundStyle(result.ok ? PoolPalette.greenText : PoolPalette.rose)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background((result.ok ? PoolPalette.greenStart : PoolPalette.rose).opacity(0.14), in: Capsule())
                        }

                        Button {
                            Task { await vm.testModel(modelID) }
                        } label: {
                            if isTesting {
                                ProgressView().scaleEffect(0.75)
                            } else {
                                Text("测速")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(PoolPalette.blue)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(PoolPalette.blue.opacity(0.12), in: Capsule())
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(isTesting)
                    }

                    if let err = result?.error, !err.isEmpty {
                        Text(err)
                            .font(.caption2)
                            .foregroundStyle(PoolPalette.rose)
                            .lineLimit(2)
                    }
                }
                .cpaCard(padding: 12, cornerRadius: 12)
            }
        }
    }

    private func modelTint(for id: String) -> Color {
        let lower = id.lowercased()
        if lower.contains("claude") { return Color(red: 0.85, green: 0.44, blue: 0.28) }
        if lower.contains("gemini") { return PoolPalette.blue }
        if lower.contains("image") { return PoolPalette.pink }
        if lower.contains("codex") { return PoolPalette.indigo }
        return PoolPalette.greenStart
    }

    // MARK: - Tab 3: Installed Plugins & Official / ECPA Plugin Store

    @ViewBuilder
    private func pluginsView(_ srv: ServerSnapshot, pane: PoolPane) -> some View {
        let storeItems = vm.pluginStore?.plugins ?? []
        let installedFromStore = storeItems.filter(\.installed)
        let installedCount = max(srv.plugins.count, installedFromStore.count)

        HStack(spacing: 8) {
            PoolSectionPicker(title: "插件视图", selection: $pluginSubMode,
                              titles: ["已安装 (\(installedCount))", "插件商店\(storeItems.isEmpty ? "" : " (\(storeItems.count))")"],
                              pane: pane, reservedWidth: 48)

            Button {
                Task { await vm.restartServerService() }
            } label: {
                if vm.isRestartingServer {
                    ProgressView().scaleEffect(0.75)
                } else {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.caption.weight(.semibold))
                }
            }
            .padding(8)
            .background(PoolPalette.cardBackground(scheme), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(PoolPalette.cardBorder(scheme), lineWidth: 0.8))
            .disabled(vm.isRestartingServer)
        }
        .onAppear {
            if vm.pluginStore == nil && !vm.isLoadingPluginStore {
                Task { await vm.fetchPluginStore() }
            }
        }

        if pluginSubMode == 0 {
            installedPluginsSection(srv: srv, storeInstalled: installedFromStore, pane: pane)
        } else {
            pluginStoreSection(storeItems: storeItems, pane: pane)
        }
    }

    @ViewBuilder
    private func installedPluginsSection(srv: ServerSnapshot, storeInstalled: [PluginStoreItem], pane: PoolPane) -> some View {
        // Merge installed entries from store (richer runtime flags) with server snapshot fallback
        let mergedIds = Set(storeInstalled.map(\.id))
        let fallbackOnly = srv.plugins.filter { !mergedIds.contains($0.id) }

        if storeInstalled.isEmpty && fallbackOnly.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "puzzlepiece.extension")
                    .font(.largeTitle)
                    .foregroundStyle(.tertiary)
                Text("尚未安装扩展插件")
                    .font(.subheadline.weight(.semibold))
                Text("切换到「插件商店」即可一键下载并安装官方与社区扩展插件。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button {
                    pluginSubMode = 1
                    if vm.pluginStore == nil { Task { await vm.fetchPluginStore() } }
                } label: {
                    Text("逛一逛插件商店")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .background(PoolPalette.greenSolidGradient, in: Capsule())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity)
            .cpaCard(padding: 24, cornerRadius: 16)
        } else {
            let cols = pane.cardColumns(spacing: 14)
            LazyVGrid(columns: cols, spacing: 14) {
                ForEach(storeInstalled, id: \.uniqueKey) { item in
                    installedPluginCard(
                        id: item.id,
                        name: item.name,
                        version: item.installedVersion.isEmpty ? item.version : item.installedVersion,
                        latestVersion: item.version,
                        enabled: item.enabled,
                        effectiveEnabled: item.effectiveEnabled,
                        updateAvailable: item.updateAvailable,
                        description: item.description,
                        tags: item.tags,
                        storeItem: item
                    )
                }
                ForEach(fallbackOnly) { p in
                    installedPluginCard(
                        id: p.id,
                        name: p.name,
                        version: p.version,
                        latestVersion: p.version,
                        enabled: p.enabled,
                        effectiveEnabled: p.enabled,
                        updateAvailable: false,
                        description: p.description,
                        tags: p.tags,
                        storeItem: nil
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func installedPluginCard(
        id: String,
        name: String,
        version: String,
        latestVersion: String,
        enabled: Bool,
        effectiveEnabled: Bool,
        updateAvailable: Bool,
        description: String,
        tags: [String],
        storeItem: PluginStoreItem?
    ) -> some View {
        let isBusy = storeItem.map { vm.installingPlugins.contains($0.uniqueKey) } ?? false
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "puzzlepiece.extension.fill")
                    .font(.title3)
                    .foregroundStyle(PoolPalette.indigo)
                    .frame(width: 36, height: 36)
                    .background(PoolPalette.indigo.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(name).font(.subheadline.weight(.bold)).lineLimit(1)
                        if !version.isEmpty {
                            Text("v\(version)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 6) {
                        Text(id).font(.caption2.monospaced()).foregroundStyle(.tertiary)
                        if enabled && !effectiveEnabled {
                            Text("需重启生效")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(PoolPalette.amber)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(PoolPalette.amber.opacity(0.14), in: Capsule())
                        }
                    }
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { enabled },
                    set: { newVal in
                        Task { await vm.togglePlugin(id: id, name: name, enabled: newVal) }
                    }
                ))
                .labelsHidden()
                .tint(PoolPalette.greenStart)
            }

            if !description.isEmpty {
                Text(description).font(.caption).foregroundStyle(.secondary).lineLimit(3)
            }

            HStack(spacing: 6) {
                ForEach(tags.prefix(3), id: \.self) { tag in
                    Text(tag)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(PoolPalette.blue)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(PoolPalette.blue.opacity(0.10), in: Capsule())
                }
                Spacer()
                if updateAvailable, let storeItem {
                    Button {
                        Task { await vm.installPlugin(storeItem) }
                    } label: {
                        if isBusy { ProgressView().scaleEffect(0.75) }
                        else {
                            Text("更新 v\(latestVersion)")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(PoolPalette.amber, in: Capsule())
                                .foregroundStyle(.white)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                }
                Button(role: .destructive) {
                    deletePluginTarget = (id: id, name: name)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(PoolPalette.rose)
                        .padding(6)
                        .background(PoolPalette.rose.opacity(0.10), in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .cpaCard()
    }

    @ViewBuilder
    private func pluginStoreSection(storeItems: [PluginStoreItem], pane: PoolPane) -> some View {
        // Search + Refresh bar
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.caption).foregroundStyle(.secondary)
                TextField("搜索插件名、作者或功能...", text: $pluginSearch)
                    .font(.subheadline)
                    .textInputAutocapitalization(.never)
                if !pluginSearch.isEmpty {
                    Button { pluginSearch = "" } label: {
                        Image(systemName: "xmark.circle.fill").font(.caption).foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(PoolPalette.cardBackground(scheme), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(PoolPalette.cardBorder(scheme), lineWidth: 0.8))

            Button {
                Task { await vm.fetchPluginStore() }
            } label: {
                if vm.isLoadingPluginStore { ProgressView().scaleEffect(0.8) }
                else { Image(systemName: "arrow.clockwise").font(.caption.weight(.semibold)) }
            }
            .padding(10)
            .background(PoolPalette.cardBackground(scheme), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(PoolPalette.cardBorder(scheme), lineWidth: 0.8))
        }

        // Category filter chips
        let filters = ["全部", "官方", "Provider", "Auth", "Quota", "Scheduler", "可更新"]
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(filters, id: \.self) { f in
                    let sel = pluginFilter == f
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) { pluginFilter = f }
                    } label: {
                        Text(f)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(sel ? PoolPalette.greenStart : PoolPalette.cardBackground(scheme)))
                            .overlay(Capsule().strokeBorder(sel ? Color.clear : PoolPalette.cardBorder(scheme), lineWidth: 0.8))
                            .foregroundStyle(sel ? .white : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        if vm.isLoadingPluginStore && storeItems.isEmpty {
            VStack(spacing: 10) {
                ProgressView()
                Text("正在从官方与社区源加载插件商店...").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.top, 44)
        } else {
            let filtered = storeItems.filter { item in
                switch pluginFilter {
                case "官方": if item.sourceId != "official" { return false }
                case "可更新": if !item.updateAvailable { return false }
                case "全部": break
                default:
                    if !item.tags.contains(where: { $0.localizedCaseInsensitiveContains(pluginFilter) }) { return false }
                }
                let q = pluginSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if q.isEmpty { return true }
                return item.name.lowercased().contains(q)
                    || item.id.lowercased().contains(q)
                    || item.description.lowercased().contains(q)
                    || item.author.lowercased().contains(q)
                    || item.tags.contains(where: { $0.lowercased().contains(q) })
            }

            if filtered.isEmpty {
                ContentUnavailableView("没有匹配的插件", systemImage: "puzzlepiece.extension")
                    .padding(.top, 36)
            } else {
                Text("共找到 \(filtered.count) 个插件\(filtered.count > 60 ? "（显示前 60 个，可输入关键词精准搜索）" : "")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 2)

                let cols = pane.cardColumns(spacing: 12)
                LazyVGrid(columns: cols, spacing: 12) {
                    ForEach(Array(filtered.prefix(60)), id: \.uniqueKey) { item in
                        let isBusy = vm.installingPlugins.contains(item.uniqueKey)
                        VStack(alignment: .leading, spacing: 9) {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: item.sourceId == "official" ? "checkmark.seal.fill" : "puzzlepiece.extension.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(item.sourceId == "official" ? PoolPalette.greenStart : PoolPalette.indigo)
                                    .frame(width: 34, height: 34)
                                    .background((item.sourceId == "official" ? PoolPalette.greenStart : PoolPalette.indigo).opacity(0.13), in: RoundedRectangle(cornerRadius: 9))

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 5) {
                                        Text(item.name).font(.subheadline.weight(.bold)).lineLimit(1)
                                        if !item.version.isEmpty {
                                            Text("v\(item.version)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                                        }
                                    }
                                    HStack(spacing: 5) {
                                        Text(item.sourceId == "official" ? "官方源" : item.sourceName)
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .foregroundStyle(item.sourceId == "official" ? PoolPalette.greenText : .secondary)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background((item.sourceId == "official" ? PoolPalette.greenStart : Color.gray).opacity(0.12), in: Capsule())
                                        if !item.author.isEmpty {
                                            Text("by \(item.author)")
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                                .lineLimit(1)
                                        }
                                    }
                                }
                                Spacer()

                                // Install / Update / Installed button
                                Button {
                                    Task { await vm.installPlugin(item) }
                                } label: {
                                    if isBusy {
                                        ProgressView().scaleEffect(0.75)
                                            .frame(width: 64, height: 28)
                                    } else if item.updateAvailable {
                                        Text("更新")
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(PoolPalette.amber, in: Capsule())
                                            .foregroundStyle(.white)
                                    } else if item.installed {
                                        Text("已安装")
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(PoolPalette.greenStart.opacity(0.14), in: Capsule())
                                            .foregroundStyle(PoolPalette.greenText)
                                    } else {
                                        Label("安装", systemImage: "arrow.down.circle.fill")
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 6)
                                            .background(PoolPalette.greenSolidGradient, in: Capsule())
                                            .foregroundStyle(.white)
                                    }
                                }
                                .buttonStyle(.plain)
                                .disabled(isBusy)
                            }

                            if !item.description.isEmpty {
                                Text(item.description)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(3)
                            }

                            if !item.tags.isEmpty {
                                HStack(spacing: 5) {
                                    ForEach(item.tags.prefix(4), id: \.self) { tag in
                                        Text(tag)
                                            .font(.system(size: 9.5, weight: .medium))
                                            .foregroundStyle(PoolPalette.blue)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(PoolPalette.blue.opacity(0.09), in: Capsule())
                                    }
                                }
                            }
                        }
                        .cpaCard(padding: 13, cornerRadius: 14)
                    }
                }
            }
        }
    }

    private func addClientKey() async {
        guard let current = vm.summary?.server?.apiKeys else { return }
        let trimmed = customKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let newKey = trimmed.isEmpty ? generateRandomKey() : trimmed
        var updated = current
        updated.append(newKey)
        customKeyInput = ""
        await vm.updateConfig(path: "access/api-keys", value: updated, toast: "已新增客户端密钥")
    }

    private func deleteClientKey(at index: Int, current: [String]) async {
        guard index >= 0, index < current.count, current.count > 1 else { return }
        var updated = current
        updated.remove(at: index)
        await vm.updateConfig(path: "access/api-keys", value: updated, toast: "已删除客户端密钥")
    }

    private func generateRandomKey() -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        return "sk-cpa-" + String((0..<32).map { _ in chars.randomElement()! })
    }
}

// MARK: - Add Upstream Provider Group Sheet (Root-hosted so Duo fold/unfold & app switches never dismiss it!)

struct AddUpstreamProviderSheet: View {
    @ObservedObject var vm: PoolViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var saving = false
    @State private var localError: String?

    private var spec: (id: String, name: String, defaultBase: String) {
        ProxyWorkbenchView.families.first(where: { $0.id == vm.selectedProxyFamily })
            ?? ProxyWorkbenchView.families[0]
    }

    private var existingGroups: [UpstreamProviderGroup] {
        vm.summary?.server?.providers?[spec.id] ?? []
    }

    var body: some View {
        NavigationStack {
            Form {
                if let err = localError {
                    Section {
                        Text(err).font(.footnote).foregroundStyle(PoolPalette.rose)
                    }
                }

                Section("渠道基础信息") {
                    TextField("渠道名称（如主渠道）", text: $vm.draftProviderName)

                    HStack(spacing: 8) {
                        TextField("Base URL", text: $vm.draftProviderBaseURL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("粘贴") {
                            if let s = UIPasteboard.general.string {
                                vm.draftProviderBaseURL = s.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PoolPalette.blue)
                    }

                    HStack(spacing: 8) {
                        SecureField("上游 API Key", text: $vm.draftProviderApiKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(.footnote, design: .monospaced))
                        Button("粘贴") {
                            if let s = UIPasteboard.general.string {
                                vm.draftProviderApiKey = s.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PoolPalette.blue)
                    }
                }

                Section {
                    TextField("模型前缀 Prefix（留空不加前缀）", text: $vm.draftProviderPrefix)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Stepper("优先级：\(vm.draftProviderPriority)", value: $vm.draftProviderPriority, in: -100...100)
                } header: {
                    Text("路由参数（可选）")
                } footer: {
                    Text("切换应用、分屏或折叠/展开屏幕复制密钥时，本界面与已填内容都会自动保留，不会丢失。")
                }
            }
            .navigationTitle("添加 \(spec.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", systemImage: "xmark") {
                        vm.resetProviderDraft()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        Label(saving ? "保存中" : "保存", systemImage: "checkmark")
                    }
                    .disabled(saving || vm.draftProviderApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .interactiveDismissDisabled(saving)
            .onAppear {
                if vm.draftProviderBaseURL.isEmpty {
                    vm.draftProviderBaseURL = spec.defaultBase
                }
            }
        }
    }

    private func save() async {
        localError = nil
        saving = true
        defer { saving = false }
        let trimmedName = vm.draftProviderName.trimmingCharacters(in: .whitespacesAndNewlines)
        let newGroup = UpstreamProviderGroup(
            name: trimmedName.isEmpty ? spec.name : trimmedName,
            baseUrl: vm.draftProviderBaseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            prefix: vm.draftProviderPrefix.trimmingCharacters(in: .whitespacesAndNewlines),
            priority: vm.draftProviderPriority,
            disabled: false,
            keys: [ProviderKeyEntry(apiKey: vm.draftProviderApiKey.trimmingCharacters(in: .whitespacesAndNewlines), proxyUrl: "", weight: 1)]
        )
        var updated = existingGroups
        updated.append(newGroup)
        let ok = await vm.saveProviders(family: spec.id, groups: updated, toast: "已添加 \(newGroup.name)")
        if ok {
            vm.resetProviderDraft()
            dismiss()
        } else {
            localError = "保存失败，请检查 Base URL 与 API Key 格式后重试"
        }
    }
}
