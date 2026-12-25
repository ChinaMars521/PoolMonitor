import SwiftUI
import WidgetKit

/// Full CLIProxyAPI v8 Console:
/// - 4 Sub-tabs: 实时日志 | 高级配置 | YAML (View + Live Edit!) | 系统
struct SettingsView: View {
    @ObservedObject var vm: PoolViewModel
    @Environment(\.colorScheme) private var scheme

    @State private var logSearch = ""
    @State private var hideManagementTraffic = true

    @State private var yamlSearch = ""
    @State private var yamlEditMode = false
    @State private var yamlDraft = ""

    @State private var proxyURLDraft = ""
    @State private var didSeedProxyDraft = false

    @State private var serverURL = SharedStore.shared.serverURL
    @State private var managementKey = ""
    @State private var showKey = false
    @State private var statusText: String?

    var body: some View {
        NavigationStack {
            PoolPage { pane in
                PoolModulePicker(title: "控制台视图", selection: $vm.consoleTab,
                                 titles: ["日志", "高级配置", "YAML", "系统"],
                                 icons: ["text.alignleft", "slider.horizontal.3", "doc.text", "gearshape"],
                                 pane: pane)
                if vm.consoleTab == 0 {
                    if vm.permissions != nil {
                        HStack {
                            Label("PoolMonitor 服务事件", systemImage: "list.bullet.rectangle")
                            Spacer()
                            Button("刷新") { Task { await vm.fetchLogs() } }
                        }
                        .font(.subheadline.weight(.medium))
                    } else { logControls(pane) }
                }
            } detail: { pane in
                switch vm.consoleTab {
                case 0: liveLogsSection
                case 1, 2:
                    if let capabilities = vm.permissions {
                        ServiceStatusCard(status: capabilities)
                        Text("此管理代理不提供在线配置编辑。请在服务器上修改部署参数。")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else if vm.consoleTab == 1 {
                        advancedConfigSection(pane)
                    } else {
                        yamlViewerSection(pane)
                    }
                default: systemSettingsSection(pane)
                }
            }
            .background(PoolPalette.canvasBackground(scheme))
            .navigationTitle("控制台")
            .toolbar { PoolMenuToolbar() }
            .onChange(of: vm.connectionRevision) { _, _ in
                logSearch = ""
                yamlSearch = ""
                yamlDraft = ""
                yamlEditMode = false
                proxyURLDraft = ""
                didSeedProxyDraft = false
                managementKey = ""
                showKey = false
            }
            .onChange(of: vm.consoleTab) { _, tab in
                if tab == 0 && vm.logsPayload == nil {
                    Task { await vm.fetchLogs() }
                } else if tab == 1, !didSeedProxyDraft, let p = vm.summary?.server?.proxyUrl {
                    proxyURLDraft = p
                    didSeedProxyDraft = true
                } else if tab == 2 && vm.permissions == nil && vm.configYaml.isEmpty {
                    Task { await vm.fetchYaml(includeRaw: false) }
                }
            }
            .task {
                if vm.consoleTab == 0 && vm.logsPayload == nil {
                    await vm.fetchLogs()
                }
            }
        }
    }

    // MARK: - Tab 0: Real-Time Logs

    @ViewBuilder
    private func logControls(_ pane: PoolPane) -> some View {
        let srv = vm.summary?.server
        let loggingOn = vm.logsPayload?.loggingToFile ?? srv?.loggingToFile ?? false
        let reqLogOn = vm.logsPayload?.requestLog ?? srv?.requestLog ?? false
        let debugOn = vm.logsPayload?.debug ?? srv?.debug ?? false

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("日志采集控制", systemImage: "doc.text.magnifyingglass")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button { Task { await vm.fetchLogs() } } label: {
                    if vm.isLoadingLogs { ProgressView().scaleEffect(0.8) }
                    else { Label("刷新", systemImage: "arrow.clockwise").font(.caption.weight(.semibold)) }
                }
                .buttonStyle(.plain)
                .foregroundStyle(PoolPalette.blue)
            }

            let controls = pane.isNarrow
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 8))
            controls {
                logToggleChip("文件日志", active: loggingOn) {
                    Task {
                        await vm.updateConfig(path: "observability/logs/logging-to-file", value: !loggingOn, toast: !loggingOn ? "已开启文件日志" : "已关闭文件日志")
                        await vm.fetchLogs()
                    }
                }
                logToggleChip("请求日志", active: reqLogOn) {
                    Task {
                        await vm.updateConfig(path: "observability/logs/request-log", value: !reqLogOn, toast: !reqLogOn ? "已开启请求日志" : "已关闭请求日志")
                        await vm.fetchLogs()
                    }
                }
                logToggleChip("Debug", active: debugOn) {
                    Task {
                        await vm.updateConfig(path: "observability/logs/debug", value: !debugOn, toast: !debugOn ? "已开启 Debug 日志" : "已关闭 Debug 日志")
                        await vm.fetchLogs()
                    }
                }
                if !pane.isNarrow { Spacer() }
            }
        }
        .cpaCard(padding: 14, cornerRadius: 15)
    }

    @ViewBuilder
    private var liveLogsSection: some View {
        let loggingOn = vm.logsPayload?.loggingToFile ?? vm.summary?.server?.loggingToFile ?? false
        if vm.permissions != nil {
            VStack(alignment: .leading, spacing: 14) {
                Text("仅显示当前 PoolMonitor 进程的事件，最多 250 条。")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(Array((vm.logsPayload?.lines ?? []).reversed().enumerated()), id: \.offset) { _, line in
                    Text(line).font(.caption.monospaced())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cpaCard()
        } else if !loggingOn {
            VStack(spacing: 12) {
                Image(systemName: "terminal").font(.largeTitle).foregroundStyle(.tertiary)
                Text("服务器尚未开启文件日志").font(.subheadline.weight(.semibold))
                Text("CLIProxyAPI v8 默认关闭 logging-to-file。开启后即可在此实时查看代理与上游请求日志。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button {
                    Task {
                        await vm.updateConfig(path: "observability/logs/logging-to-file", value: true, toast: "已开启文件日志")
                        await vm.fetchLogs()
                    }
                } label: {
                    Text("一键开启实时日志")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(PoolPalette.greenSolidGradient, in: Capsule())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity)
            .cpaCard(padding: 24, cornerRadius: 16)
        } else {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.caption).foregroundStyle(.secondary)
                    TextField("过滤日志关键词...", text: $logSearch).font(.caption).textInputAutocapitalization(.never)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(PoolPalette.cardBackground(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(PoolPalette.cardBorder(scheme), lineWidth: 0.8))

                Button { hideManagementTraffic.toggle() } label: {
                    Text(hideManagementTraffic ? "已隐藏管理" : "含管理流量")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hideManagementTraffic ? PoolPalette.blue.opacity(0.14) : PoolPalette.cardBackground(scheme)))
                        .foregroundStyle(hideManagementTraffic ? PoolPalette.blue : .secondary)
                }
                .buttonStyle(.plain)

                Button { Task { await vm.clearLogs() } } label: {
                    Image(systemName: "trash").font(.caption).foregroundStyle(PoolPalette.rose).padding(8)
                        .background(PoolPalette.rose.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            let rawLines = vm.logsPayload?.lines ?? []
            let filtered = rawLines.filter { line in
                if hideManagementTraffic && line.contains("/management/") { return false }
                let q = logSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return q.isEmpty || line.lowercased().contains(q)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("共 \(filtered.count) 行日志").font(.caption2.monospacedDigit()).foregroundStyle(Color.white.opacity(0.6))
                    Spacer()
                    if !filtered.isEmpty {
                        Button("复制全部") { vm.copy(filtered.joined(separator: "\n"), label: "日志") }
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(PoolPalette.greenStart)
                    }
                }
                .padding(.bottom, 4)

                if filtered.isEmpty {
                    Text("暂无符合条件的日志输出，发起请求后刷新查看。")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.5))
                        .padding(.vertical, 24)
                } else {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(filtered.suffix(140).enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(logLineColor(line))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(red: 0.08, green: 0.09, blue: 0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    // MARK: - Tab 1: Complete CLIProxyAPI v8 Visual Config Editor

    @ViewBuilder
    private func advancedConfigSection(_ pane: PoolPane) -> some View {
        if let srv = vm.summary?.server {
            let cols = pane.cardColumns(spacing: 14)

            LazyVGrid(columns: cols, spacing: 14) {
                // Card 1: Network & Outbound Proxy
                VStack(alignment: .leading, spacing: 12) {
                    Label("网络与出站代理", systemImage: "network")
                        .font(.headline)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("全局出站代理 (requests.proxy-url)")
                            .font(.caption).foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            TextField("留空直连，如 socks5://127.0.0.1:7890", text: $proxyURLDraft)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.system(.footnote, design: .monospaced))
                                .padding(9)
                                .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 9))
                            Button("保存") {
                                Task {
                                    await vm.updateConfig(
                                        path: "requests/proxy-url",
                                        value: proxyURLDraft.trimmingCharacters(in: .whitespacesAndNewlines),
                                        toast: "出站代理已更新"
                                    )
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(PoolPalette.greenStart)
                            .font(.caption.weight(.semibold))
                        }
                    }

                    advToggle("透传客户端请求头", "requests.passthrough-headers", srv.passthroughHeaders ?? false, "requests/passthrough-headers")

                    Stepper("流式首包重试：\(srv.bootstrapRetries ?? 0) 次", value: Binding(
                        get: { srv.bootstrapRetries ?? 0 },
                        set: { v in Task { await vm.updateConfig(path: "requests/streaming/bootstrap-retries", value: v, toast: "流式首包重试设为 \(v)") } }
                    ), in: 0...5)
                    .font(.subheadline)
                }
                .cpaCard()

                // Card 2: Routing & Cooldown Fine-Tuning
                VStack(alignment: .leading, spacing: 12) {
                    Label("路由与冷却细粒度", systemImage: "arrow.triangle.2.circlepath.circle")
                        .font(.headline)

                    advToggle("子代理会话亲和", "routing.session-affinity-subagents", srv.sessionAffinitySubagents ?? true, "routing/session-affinity-subagents")
                    advToggle("强制模型前缀匹配", "routing.force-model-prefix", srv.forceModelPrefix ?? false, "routing/force-model-prefix")
                    advToggle("持久化冷却状态", "routing.cooldown.save-cooldown-status", srv.saveCooldownStatus ?? false, "routing/cooldown/save-cooldown-status")

                    Stepper("最大重试间隔：\(srv.maxRetryInterval ?? 30) 秒", value: Binding(
                        get: { srv.maxRetryInterval ?? 30 },
                        set: { v in Task { await vm.updateConfig(path: "routing/retry/max-retry-interval", value: v, toast: "最大重试间隔设为 \(v) 秒") } }
                    ), in: 5...120, step: 5)
                    .font(.subheadline)
                }
                .cpaCard()

                // Card 3: Codex & Claude Protocol Features
                VStack(alignment: .leading, spacing: 12) {
                    Label("Codex 与 Claude 协议增强", systemImage: "sparkles")
                        .font(.headline)

                    advToggle("Codex Apply Patch 优化", "client.codex.enable-apply-patch", srv.codexApplyPatch ?? true, "client/codex/enable-apply-patch")
                    advToggle("Codex Multi-Agent v2", "client.codex.optimize-multi-agent-v2", srv.codexMultiAgentV2 ?? true, "client/codex/optimize-multi-agent-v2")
                    advToggle("Codex WebSocket 压缩", "upstream.codex.websocket-compression", srv.codexWsCompression ?? true, "upstream/codex/websocket-compression")
                    advToggle("关闭 Codex 伪装模式", "upstream.codex.disable-codex-cloaking", srv.codexDisableCloaking ?? false, "upstream/codex/disable-codex-cloaking")
                    advToggle("Claude 显示 Codex 注释", "client.claude.show-codex-commentary", srv.claudeShowCommentary ?? false, "client/claude/show-codex-commentary")
                    advToggle("Claude 服务端自动回退", "upstream.claude.server-side-fallback", srv.claudeServerFallback ?? false, "upstream/claude/server-side-fallback")
                }
                .cpaCard()

                // Card 4: Multimedia Controls
                VStack(alignment: .leading, spacing: 12) {
                    Label("多媒体能力开关", systemImage: "photo.on.rectangle.angled")
                        .font(.headline)

                    advToggle("开启 Codex 视频能力", "multimedia.codex-video", srv.codexVideo ?? false, "multimedia/codex-video")
                    advToggle("禁用图像生成接口", "multimedia.disable-image-generation", srv.disableImageGen ?? false, "multimedia/disable-image-generation")
                }
                .cpaCard()
            }
            .onAppear {
                if !didSeedProxyDraft {
                    proxyURLDraft = srv.proxyUrl ?? ""
                    didSeedProxyDraft = true
                }
            }
        } else {
            ContentUnavailableView("暂无高级配置", systemImage: "slider.horizontal.3")
                .padding(.top, 50)
        }
    }

    @ViewBuilder
    private func advToggle(_ title: String, _ keyPath: String, _ value: Bool, _ apiPath: String) -> some View {
        Toggle(isOn: Binding(
            get: { value },
            set: { newVal in
                Task { await vm.updateConfig(path: apiPath, value: newVal, toast: "\(title)已\(newVal ? "开启" : "关闭")") }
            }
        )) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.medium))
                Text(keyPath).font(.system(size: 10, design: .monospaced)).foregroundStyle(.tertiary)
            }
        }
        .tint(PoolPalette.greenStart)
        .disabled(vm.isUpdatingConfig)
    }

    // MARK: - Tab 2: Config YAML Viewer + Live ETag Editor

    @ViewBuilder
    private func yamlViewerSection(_ pane: PoolPane) -> some View {
        HStack(spacing: 8) {
            if !yamlEditMode {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.caption).foregroundStyle(.secondary)
                    TextField("搜索 config.yaml 配置键...", text: $yamlSearch).font(.caption).textInputAutocapitalization(.never)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(PoolPalette.cardBackground(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(PoolPalette.cardBorder(scheme), lineWidth: 0.8))
            } else {
                Text("编辑模式（ETag 冲突校验）")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PoolPalette.amber)
                Spacer()
            }

            Button {
                if yamlEditMode {
                    yamlEditMode = false
                    yamlDraft = ""
                    vm.rawYaml = ""
                } else {
                    Task {
                        vm.rawYaml = ""
                        await vm.fetchYaml(includeRaw: true)
                        guard !vm.rawYaml.isEmpty else { return }
                        yamlDraft = vm.rawYaml
                        yamlEditMode = true
                    }
                }
            } label: {
                Text(yamlEditMode ? "退出编辑" : "在线编辑")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10).fill(yamlEditMode ? PoolPalette.subtleSurface(scheme) : PoolPalette.blue.opacity(0.14)))
                    .foregroundStyle(yamlEditMode ? .primary : PoolPalette.blue)
            }
            .buttonStyle(.plain)

            if yamlEditMode {
                Button {
                    Task {
                        let ok = await vm.saveRawYaml(yamlDraft)
                        if ok {
                            yamlDraft = ""
                            vm.rawYaml = ""
                            yamlEditMode = false
                        }
                    }
                } label: {
                    Text("保存生效")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(PoolPalette.greenSolidGradient, in: RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(vm.isUpdatingConfig)
            }
        }

        if yamlEditMode {
            TextEditor(text: $yamlDraft)
                .font(.system(size: 11.5, design: .monospaced))
                .frame(minHeight: max(158, min(540, pane.frame.height - 132)))
                .padding(8)
                .background(PoolPalette.cardBackground(scheme), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(PoolPalette.amber.opacity(0.5), lineWidth: 1))
        } else {
            let lines = vm.configYaml.components(separatedBy: .newlines).filter { line in
                let q = yamlSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return q.isEmpty || line.lowercased().contains(q)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("config.yaml（脱敏预览）", systemImage: "doc.plaintext")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.75))
                    Spacer()
                    Button("刷新") { Task { await vm.fetchYaml(includeRaw: false) } }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(PoolPalette.greenStart)
                }

                if vm.isLoadingYaml {
                    ProgressView("正在拉取 config.yaml...").tint(.white).foregroundStyle(.white).padding(.vertical, 30)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { idx, line in
                                HStack(alignment: .top, spacing: 10) {
                                    Text("\(idx + 1)")
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(Color.white.opacity(0.32))
                                        .frame(width: 26, alignment: .trailing)
                                    Text(line)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(line.contains(":") ? Color(red: 0.56, green: 0.82, blue: 0.99) : Color.white.opacity(0.85))
                                }
                            }
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(red: 0.08, green: 0.09, blue: 0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    // MARK: - Tab 3: System & Connection

    @ViewBuilder
    private func systemSettingsSection(_ pane: PoolPane) -> some View {
        let cols = pane.cardColumns(spacing: 14)

        LazyVGrid(columns: cols, spacing: 14) {
            VStack(alignment: .leading, spacing: 14) {
                Label("服务器连接", systemImage: "server.rack").font(.headline)

                VStack(alignment: .leading, spacing: 6) {
                    Text("管理代理地址").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    TextField("https://pool.example.com", text: $serverURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.subheadline, design: .monospaced))
                        .padding(10)
                        .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("应用访问密钥 / 管理密钥").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    HStack {
                        if showKey {
                            TextField("管理密钥", text: $managementKey)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(.system(.footnote, design: .monospaced))
                        } else {
                            SecureField("管理密钥", text: $managementKey).font(.subheadline)
                        }
                        Button { showKey.toggle() } label: {
                            Image(systemName: showKey ? "eye.slash" : "eye").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(10)
                    .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                HStack(spacing: 10) {
                    Button {
                        do {
                            let store = SharedStore.shared
                            let saved = store.connection
                            let useSaved = managementKey.isEmpty && saved?.base == serverURL
                            try store.configure(base: serverURL, key: useSaved ? (saved?.key ?? "") : managementKey)
                            serverURL = store.serverURL
                            managementKey = ""
                            showKey = false
                            vm.clearConnectionData()
                        } catch {
                            statusText = "失败：\(error.localizedDescription)"
                            return
                        }
                        Task {
                            statusText = "正在测试连接..."
                            await vm.refresh(fresh: true)
                            if let err = vm.errorMessage { statusText = "失败：\(err)" }
                            else if let s = vm.summary {
                                statusText = "连接成功 · CLIProxyAPI v\(s.server?.version ?? "8") · \(s.pool.healthyCount) 健康子号"
                            }
                        }
                    } label: {
                        Text("保存并测试")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(PoolPalette.greenSolidGradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)

                    Button {
                        do {
                            try SharedStore.shared.resetToDefaults()
                            vm.clearConnectionData()
                            statusText = nil
                        } catch {
                            statusText = "失败：\(error.localizedDescription)"
                            return
                        }
                        serverURL = SharedStore.shared.serverURL
                        managementKey = ""
                        vm.showToast("已恢复默认配置")
                    } label: {
                        Text(vm.isDemo ? "退出示例" : "恢复默认")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .foregroundStyle(PoolPalette.rose)
                    }
                    .buttonStyle(.plain)
                }

                if let statusText {
                    Text(statusText).font(.caption).foregroundStyle(statusText.hasPrefix("失败") ? PoolPalette.rose : PoolPalette.greenText)
                }
                if vm.isDemo {
                    Text("正在查看只读示例。填写地址与密钥即可连接自己的服务。")
                        .font(.caption).foregroundStyle(.secondary)
                } else if SharedStore.shared.serverURL.isEmpty {
                    Text("使用配套服务时填写 PoolMonitor 的应用访问密钥，CLIProxyAPI 管理密钥只留在服务器。")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("查看离线示例") {
                        statusText = nil
                        serverURL = ""
                        Task { await vm.startDemo() }
                    }
                        .buttonStyle(.bordered)
                } else {
                    Text("管理密钥已保存在钥匙串。更改服务器地址时，请重新输入密钥。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .cpaCard()

            if let capabilities = vm.permissions {
                ServiceStatusCard(status: capabilities)
            }
            VStack(alignment: .leading, spacing: 14) {
                Label("外观、小组件与版本", systemImage: "paintbrush.fill").font(.headline)

                VStack(alignment: .leading, spacing: 6) {
                    Text("界面主题").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    Picker("主题", selection: Binding(get: { vm.appearance }, set: { vm.setAppearance($0) })) {
                        ForEach(AppAppearance.allCases) { item in Text(item.label).tag(item) }
                    }
                    .pickerStyle(.segmented)
                }

                if let srv = vm.summary?.server {
                    Divider()
                    VStack(spacing: 8) {
                        infoLine("服务端内核", "CLIProxyAPI v\(srv.version)")
                        if !srv.latestVersion.isEmpty {
                            infoLine("上游最新", "v\(srv.latestVersion)\(srv.hasUpdate ? " (可更新)" : " (最新)")")
                        }
                        if !srv.commit.isEmpty { infoLine("构建提交", srv.commit) }
                        infoLine("客户端版本", "PoolMonitor v\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—") · iPhone Duo")
                    }

                    HStack(spacing: 10) {
                        Button {
                            vm.showUpdateSheet = true
                        } label: {
                            Label(srv.hasUpdate ? "更新至 v\(srv.latestVersion)" : "检查与手动更新服务端", systemImage: "arrow.down.circle.fill")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(srv.hasUpdate ? PoolPalette.greenStart : PoolPalette.blue.opacity(0.14))
                                )
                                .foregroundStyle(srv.hasUpdate ? .white : PoolPalette.blue)
                        }
                        .buttonStyle(.plain)
                        .disabled(vm.permissions != nil || vm.isDemo)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("桌面与锁屏小组件", systemImage: "rectangle.grid.2x2").font(.subheadline.weight(.semibold))
                        Spacer()
                        Button("立即刷新") {
                            WidgetCenter.shared.reloadAllTimelines()
                            vm.showToast("已通知全部小组件刷新")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PoolPalette.greenText)
                    }
                    Text("小组件支持定时自动刷新与桌面一键点击 ↻ 实时直刷。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .cpaCard()
        }
    }

    @ViewBuilder
    private func logToggleChip(_ label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Circle().fill(active ? PoolPalette.greenStart : Color.gray.opacity(0.5)).frame(width: 6, height: 6)
                Text(label).font(.caption.weight(.semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(active ? PoolPalette.greenStart.opacity(0.14) : PoolPalette.subtleSurface(scheme)))
            .foregroundStyle(active ? PoolPalette.greenText : .secondary)
        }
        .buttonStyle(.plain)
        .disabled(vm.isUpdatingConfig)
    }

    private func logLineColor(_ line: String) -> Color {
        let up = line.uppercased()
        if up.contains("ERROR") || up.contains("FATAL") || up.contains(" 500 ") || up.contains(" 502 ") {
            return Color(red: 1.0, green: 0.45, blue: 0.45)
        }
        if up.contains("WARN") || up.contains(" 429 ") || up.contains(" 401 ") {
            return Color(red: 0.99, green: 0.78, blue: 0.35)
        }
        if up.contains(" 200 ") || up.contains("INFO") {
            return Color(red: 0.45, green: 0.90, blue: 0.68)
        }
        return Color.white.opacity(0.82)
    }

    @ViewBuilder
    private func infoLine(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(v).font(.caption.weight(.medium).monospacedDigit())
        }
    }
}

// MARK: - CLIProxyAPI Manual Server Update Sheet

struct ServerUpdateSheet: View {
    @ObservedObject var vm: PoolViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var confirmForceReinstall = false
    @State private var confirmUpdate = false

    private var st: ServerUpdateStatus? { vm.updateStatus }
    private var currentVer: String { st?.currentVersion.isEmpty == false ? st!.currentVersion : (vm.summary?.server?.version ?? "—") }
    private var latestVer: String { st?.latestVersion.isEmpty == false ? st!.latestVersion : (vm.summary?.server?.latestVersion ?? "—") }
    private var hasUpdate: Bool { st?.hasUpdate ?? (vm.summary?.server?.hasUpdate ?? false) }
    private var isUpdating: Bool { st?.updating ?? false }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    // Version Comparison Hero Card
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(hasUpdate ? PoolPalette.amber.opacity(0.16) : PoolPalette.greenStart.opacity(0.14))
                                    .frame(width: 44, height: 44)
                                Image(systemName: hasUpdate ? "arrow.down.circle.fill" : "checkmark.seal.fill")
                                    .font(.title2)
                                    .foregroundStyle(hasUpdate ? PoolPalette.amber : PoolPalette.greenStart)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("CLIProxyAPI 服务端")
                                    .font(.headline)
                                Text(hasUpdate ? "发现新版本 v\(latestVer) 可更新" : "当前已是最新正式版本")
                                    .font(.caption)
                                    .foregroundStyle(hasUpdate ? PoolPalette.amber : PoolPalette.greenText)
                            }
                            Spacer()
                        }

                        HStack(spacing: 10) {
                            versionTile("当前运行版本", "v\(currentVer)", highlight: false)
                            Image(systemName: "arrow.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.tertiary)
                            versionTile("GitHub 最新版", latestVer == "—" ? "—" : "v\(latestVer)", highlight: hasUpdate)
                        }

                        if let asset = st?.assetName, !asset.isEmpty {
                            HStack {
                                Text("安装包").font(.caption2).foregroundStyle(.secondary)
                                Spacer()
                                Text(asset)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                    }
                    .cpaCard()

                    // Live Update Progress / Error Box
                    if let st, (st.updating || st.stage == "done" || st.stage == "failed" || st.lastError != nil) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                if st.updating {
                                    ProgressView()
                                } else if st.stage == "done" {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(PoolPalette.greenStart)
                                } else if st.stage == "failed" || st.lastError != nil {
                                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(PoolPalette.rose)
                                }
                                Text(st.message.isEmpty ? stageLabel(st.stage) : st.message)
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                            }
                            if let err = st.lastError, !err.isEmpty {
                                Text(err)
                                    .font(.caption)
                                    .foregroundStyle(PoolPalette.rose)
                            }
                        }
                        .cpaCard()
                    }

                    // Action Buttons
                    VStack(spacing: 10) {
                        Button {
                            if hasUpdate {
                                confirmUpdate = true
                            } else {
                                confirmForceReinstall = true
                            }
                        } label: {
                            HStack(spacing: 8) {
                                if isUpdating {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: hasUpdate ? "arrow.down.to.line.circle.fill" : "arrow.triangle.2.circlepath")
                                }
                                Text(isUpdating ? "正在更新中，请稍候..." : (hasUpdate ? "一键更新至 v\(latestVer)" : "强制重新安装 v\(latestVer)"))
                                    .font(.subheadline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(isUpdating ? Color.gray : (hasUpdate ? PoolPalette.greenStart : PoolPalette.blue))
                            )
                            .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        .disabled(isUpdating || latestVer == "—")

                        Button {
                            Task { await vm.checkServerUpdate(fresh: true) }
                        } label: {
                            HStack(spacing: 6) {
                                if vm.isCheckingUpdate { ProgressView().scaleEffect(0.8) }
                                else { Image(systemName: "arrow.clockwise") }
                                Text("检查 GitHub 最新版本")
                                    .font(.subheadline.weight(.medium))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(PoolPalette.cardBackground(scheme), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(PoolPalette.cardBorder(scheme), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                        .disabled(vm.isCheckingUpdate || isUpdating)
                    }

                    // Safety Note
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "shield.checkered")
                            .foregroundStyle(PoolPalette.greenStart)
                            .font(.caption)
                        Text("更新流程自动执行：下载官方 Linux Release → 校验 SHA-256 哈希 → 备份旧二进制 (.bak) → 原子替换并重启 systemd 服务；若健康检查失败将自动回滚。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .background(PoolPalette.greenStart.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    // GitHub Release Notes
                    if let notes = st?.releaseNotes, !notes.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label("更新日志 (\(st?.releaseTag ?? ""))", systemImage: "doc.text")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                if let pub = st?.publishedAt, !pub.isEmpty {
                                    Text(PoolFormat.isoShort(pub))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            Text(notes)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cpaCard()
                    }
                }
                .padding(16)
            }
            .background(PoolPalette.canvasBackground(scheme))
            .navigationTitle("服务端更新")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成", systemImage: "checkmark") { dismiss() }
                }
            }
            .task {
                await vm.checkServerUpdate(fresh: true)
            }
            .confirmationDialog("确认更新 CLIProxyAPI 服务端？", isPresented: $confirmUpdate, titleVisibility: .visible) {
                Button("立即更新至 v\(latestVer)") {
                    Task { await vm.startServerUpdate(force: false) }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将下载官方 v\(latestVer) 并重启 VPS 上的 cliproxyapi.service（约中断 2～3 秒），失败自动回滚。")
            }
            .confirmationDialog("确认重新安装 v\(latestVer)？", isPresented: $confirmForceReinstall, titleVisibility: .visible) {
                Button("重新下载并安装") {
                    Task { await vm.startServerUpdate(force: true) }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("当前已运行最新版本，确认要重新下载并覆盖二进制文件吗？")
            }
        }
    }

    @ViewBuilder
    private func versionTile(_ label: String, _ value: String, highlight: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(highlight ? PoolPalette.amber : .primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func stageLabel(_ stage: String) -> String {
        switch stage {
        case "checking": return "正在检查版本..."
        case "downloading": return "正在下载安装包..."
        case "verifying": return "正在校验 SHA-256..."
        case "installing": return "正在备份并安装..."
        case "restarting": return "正在重启并验证..."
        case "done": return "更新完成"
        case "failed": return "更新失败"
        default: return "就绪"
        }
    }
}

/// Advertised by the included local gateway. Older management proxies omit this object.
struct ServiceStatusCard: View {
    let status: MonitorCapabilities

    private func clock(_ raw: TimeInterval?) -> String {
        guard let raw, raw > 0 else { return "暂无记录" }
        return Date(timeIntervalSince1970: raw).formatted(date: .abbreviated, time: .shortened)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("服务端状态", systemImage: "server.rack").font(.headline)
            LabeledContent("数据来源", value: status.modeTitle)
            LabeledContent("账号启停与刷新", value: status.accountActions ? "允许操作" : "只读")
            LabeledContent("官方 OAuth 授权", value: status.oauth ? "已开启" : "已关闭")
            LabeledContent("显示账号邮箱", value: status.emailVisible == true ? "已开启" : "已隐藏")
            Divider()
            LabeledContent("用量来源", value: status.usageTitle)
            if status.usage == "queue" {
                LabeledContent("上次采集", value: clock(status.lastCollection))
                LabeledContent("跳过的记录", value: String(status.skippedRecords ?? 0))
                LabeledContent("费用估算", value: status.pricesConfigured == true ? "按已配置单价" : "未配置单价")
            }
            LabeledContent("服务端续期", value: status.recovery ? "已开启" : "未开启")
            if status.recovery {
                LabeledContent("上次巡检", value: clock(status.renewal?.lastCheck))
                LabeledContent("续期尝试 / 确认恢复",
                               value: "\(status.renewal?.attempts ?? 0) / \(status.renewal?.recovered ?? 0)")
                if let pause = status.renewal?.pauseUntil, pause > Date().timeIntervalSince1970 {
                    LabeledContent("限流暂停至", value: clock(pause))
                }
            }
            if let url = URL(string: SharedStore.shared.serverURL + "/"), url.scheme == "https" {
                Divider()
                Link(destination: url) { Label("打开网页版控制台", systemImage: "safari") }
                Text("网页需要单独输入应用密钥，打开链接时不会携带密钥。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .cpaCard()
    }
}
