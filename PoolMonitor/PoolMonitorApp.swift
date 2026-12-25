import SwiftUI
import WidgetKit
import UIKit
import BackgroundTasks

@MainActor
final class PoolViewModel: ObservableObject {
    @Published var summary: AppSummary?
    @Published var logsPayload: LogsPayload?
    @Published var configYaml: String = ""
    @Published var rawYaml: String = ""
    @Published var yamlEtag: String = ""

    @Published var isLoading = false
    @Published var isLoadingLogs = false
    @Published var isLoadingYaml = false
    @Published var isUpdatingConfig = false

    @Published var modelTests: [String: ModelTestResult] = [:]
    @Published var testingModels: Set<String> = []
    @Published var isHealthChecking = false

    @Published var errorMessage: String?
    @Published var toastMessage: String?
    @Published var selectedTab: AppTab = .console
    @Published private(set) var isDemo = SharedStore.shared.isDemo
    @Published private(set) var connectionRevision = 0
    @Published var consoleTab = SharedStore.shared.serverURL.isEmpty ? 3 : 0
    var permissions: MonitorCapabilities? { summary?.monitor }
    var canChangeAccount: Bool { !isDemo && (permissions?.accountActions ?? true) }
    var canAuthorize: Bool { !isDemo && (permissions?.oauth ?? true) }
    @Published var appearance: AppAppearance = SharedStore.shared.appearance

    @Published var showUpdateSheet = false
    @Published var showAddProviderSheet = false
    @Published var oauthTarget: OAuthProviderSpec?
    @Published var inspectedAccount: SubAccount?

    // Persistent sheet drafts & tab states (survive iPhone Duo fold/unfold & app switches!)
    @Published var selectedProxySubTab: Int = 0
    @Published var selectedProxyFamily: String = "openai-compatibility"
    @Published var draftProviderName: String = ""
    @Published var draftProviderBaseURL: String = ""
    @Published var draftProviderApiKey: String = ""
    @Published var draftProviderPrefix: String = ""
    @Published var draftProviderPriority: Int = 10
    @Published var draftOAuthCallbackURL: String = ""

    @Published var updateStatus: ServerUpdateStatus?
    @Published var isCheckingUpdate = false

    @Published var pluginStore: PluginStorePayload?
    @Published var isLoadingPluginStore = false
    @Published var installingPlugins: Set<String> = []
    @Published var isRestartingServer = false

    func openAddProvider(family: String, defaultBaseURL: String) {
        if selectedProxyFamily != family {
            selectedProxyFamily = family
            draftProviderBaseURL = defaultBaseURL
        } else if draftProviderBaseURL.isEmpty {
            draftProviderBaseURL = defaultBaseURL
        }
        showAddProviderSheet = true
    }

    func resetProviderDraft() {
        draftProviderName = ""
        draftProviderBaseURL = ""
        draftProviderApiKey = ""
        draftProviderPrefix = ""
        draftProviderPriority = 10
    }

    init() {
        if isDemo || !SharedStore.shared.serverURL.isEmpty { selectedTab = .dashboard }
    }

    func clearConnectionData() {
        connectionRevision += 1
        isLoading = false
        summary = nil
        inspectedAccount = nil
        logsPayload = nil
        configYaml = ""
        rawYaml = ""
        yamlEtag = ""
        errorMessage = nil
        modelTests.removeAll()
        draftOAuthCallbackURL = ""
        oauthTarget = nil
        toastMessage = nil
        pluginStore = nil
        updateStatus = nil
        resetProviderDraft()
        isDemo = SharedStore.shared.isDemo
        WidgetCenter.shared.reloadAllTimelines()
    }

    func startDemo() async {
        SharedStore.shared.startDemo()
        clearConnectionData()
        await refresh()
        selectedTab = .dashboard
    }

    func setAppearance(_ value: AppAppearance) {
        appearance = value
        SharedStore.shared.appearance = value
    }

    func copy(_ text: String, label: String) {
        UIPasteboard.general.setItems([["public.utf8-plain-text": text]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
        showToast("已复制\(label)")
    }

    func refresh(fresh: Bool = true) async {
        guard isDemo || !SharedStore.shared.serverURL.isEmpty else { return }
        let revision = connectionRevision
        isLoading = true
        errorMessage = nil
        defer { if revision == connectionRevision { isLoading = false } }
        do {
            let data = try await PoolAPI.shared.fetchSummary(fresh: fresh)
            guard revision == connectionRevision else { return }
            self.summary = data
            if let current = inspectedAccount,
               let updated = data.accounts.first(where: { $0.id == current.id }) {
                self.inspectedAccount = updated
            }
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            guard revision == connectionRevision else { return }
            self.errorMessage = error.localizedDescription
        }
    }

    func testModel(_ modelId: String) async {
        testingModels.insert(modelId)
        defer { testingModels.remove(modelId) }
        do {
            let res = try await PoolAPI.shared.testModel(modelId)
            modelTests[modelId] = res
            if res.ok {
                showToast("\(modelId) 可用 · \(res.latencyMs)ms")
            } else {
                showToast("\(modelId) 失败：\(res.error ?? "HTTP \(res.statusCode)")")
            }
        } catch {
            modelTests[modelId] = ModelTestResult(ok: false, model: modelId, statusCode: 0, latencyMs: 0, preview: "", error: error.localizedDescription)
        }
    }

    func runQuickHealthCheck(maxModels: Int = 4) async {
        guard let models = summary?.server?.models, !models.isEmpty else {
            showToast("暂无已暴露模型可检测")
            return
        }
        isHealthChecking = true
        defer { isHealthChecking = false }
        let sample = Array(models.filter { !$0.lowercased().contains("image") }.prefix(maxModels))
        let targets = sample.isEmpty ? Array(models.prefix(maxModels)) : sample
        await withTaskGroup(of: Void.self) { group in
            for m in targets {
                group.addTask {
                    await self.testModel(m)
                }
            }
        }
    }

    func fetchLogs(limit: Int = 250) async {
        isLoadingLogs = true
        defer { isLoadingLogs = false }
        do {
            logsPayload = try await PoolAPI.shared.fetchLogs(limit: limit)
        } catch {
            showToast("日志拉取失败：\(error.localizedDescription)")
        }
    }

    func clearLogs() async {
        do {
            _ = try await PoolAPI.shared.clearLogs()
            showToast("日志已清空")
            await fetchLogs()
        } catch {
            showToast("清空失败：\(error.localizedDescription)")
        }
    }

    func fetchYaml(includeRaw: Bool = false) async {
        isLoadingYaml = true
        defer { isLoadingYaml = false }
        do {
            let res = try await PoolAPI.shared.fetchConfigYaml(includeRaw: includeRaw)
            configYaml = res.yaml
            yamlEtag = res.etag ?? ""
            if let r = res.rawYaml { rawYaml = r }
        } catch {
            showToast("读取配置失败：\(error.localizedDescription)")
        }
    }

    func saveRawYaml(_ content: String) async -> Bool {
        guard !yamlEtag.isEmpty else {
            showToast("缺少配置 ETag，请先刷新")
            return false
        }
        isUpdatingConfig = true
        defer { isUpdatingConfig = false }
        do {
            let res = try await PoolAPI.shared.saveConfigYaml(content: content, etag: yamlEtag)
            if let s = res.summary { self.summary = s }
            showToast("config.yaml 已保存并热重载")
            await fetchYaml(includeRaw: true)
            return true
        } catch {
            showToast("保存失败：\(error.localizedDescription)")
            return false
        }
    }

    func updateConfig(path: String, value: Any, toast: String) async {
        isUpdatingConfig = true
        defer { isUpdatingConfig = false }
        do {
            let res = try await PoolAPI.shared.updateConfig(path: path, value: value)
            if let s = res.summary { self.summary = s }
            showToast(toast)
        } catch {
            showToast("更新失败：\(error.localizedDescription)")
        }
    }

    func saveProviders(family: String, groups: [UpstreamProviderGroup], toast: String) async -> Bool {
        isUpdatingConfig = true
        defer { isUpdatingConfig = false }
        do {
            let res = try await PoolAPI.shared.saveProviders(family: family, groups: groups)
            if let s = res.summary { self.summary = s }
            showToast(toast)
            return true
        } catch {
            showToast("保存渠道失败：\(error.localizedDescription)")
            return false
        }
    }

    func updateAccountFields(id: String, priority: Int, prefix: String, proxyUrl: String) async -> Bool {
        isUpdatingConfig = true
        defer { isUpdatingConfig = false }
        do {
            let res = try await PoolAPI.shared.updateAccountFields(id: id, priority: priority, prefix: prefix, proxyUrl: proxyUrl)
            if let s = res.summary {
                self.summary = s
                if let updated = s.accounts.first(where: { $0.id == id }) {
                    if self.inspectedAccount?.id == updated.id { self.inspectedAccount = updated }
                }
            }
            showToast("账号属性已保存")
            return true
        } catch {
            showToast("保存失败：\(error.localizedDescription)")
            return false
        }
    }

    func toggleAccount(_ account: SubAccount, disabled: Bool) async {
        errorMessage = nil
        do {
            let res = try await PoolAPI.shared.toggleAccount(id: account.id, disabled: disabled)
            if let s = res.summary {
                self.summary = s
                if let updated = s.accounts.first(where: { $0.id == account.id }) {
                    if self.inspectedAccount?.id == updated.id { self.inspectedAccount = updated }
                }
            }
            showToast(disabled ? "已停用 \(account.name)" : "已启用 \(account.name)")
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            showToast("操作失败：\(error.localizedDescription)")
        }
    }

    func deleteAccount(_ account: SubAccount) async {
        errorMessage = nil
        do {
            let res = try await PoolAPI.shared.deleteAccount(id: account.id)
            if let s = res.summary { self.summary = s }
            if inspectedAccount?.id == account.id { inspectedAccount = nil }
            showToast("已删除 \(account.name)")
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            showToast("删除失败：\(error.localizedDescription)")
        }
    }

    func refreshAccount(_ account: SubAccount) async {
        do {
            let res = try await PoolAPI.shared.refreshAccount(id: account.id)
            if let s = res.summary {
                self.summary = s
                if let updated = s.accounts.first(where: { $0.id == account.id }) {
                    if self.inspectedAccount?.id == updated.id { self.inspectedAccount = updated }
                }
            }
            showToast("已提交 \(account.name) 续期，请核对授权状态")
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            showToast("刷新失败：\(error.localizedDescription)")
        }
    }

    func resetCooldown(_ account: SubAccount) async {
        do {
            let res = try await PoolAPI.shared.resetAccountCooldown(id: account.id)
            if let s = res.summary { self.summary = s }
            showToast("已重置 \(account.name) 冷却")
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            showToast("重置冷却失败：\(error.localizedDescription)")
        }
    }

    func checkServerUpdate(fresh: Bool = true) async {
        isCheckingUpdate = true
        defer { isCheckingUpdate = false }
        do {
            let st = try await PoolAPI.shared.fetchUpdateStatus(fresh: fresh)
            updateStatus = st
            if fresh && !st.updating {
                if st.hasUpdate {
                    showToast("发现新版本 v\(st.latestVersion)")
                } else if !st.currentVersion.isEmpty {
                    showToast("当前 v\(st.currentVersion) 已是最新版本")
                }
            }
        } catch {
            showToast("检查更新失败：\(error.localizedDescription)")
        }
    }

    func startServerUpdate(force: Bool = false) async {
        do {
            let initial = try await PoolAPI.shared.triggerServerUpdate(force: force)
            updateStatus = initial
            // Poll progress until server finishes downloading, verifying, restarting, and health-checking
            for _ in 0..<60 {
                try? await Task.sleep(for: .milliseconds(1200))
                if let cur = try? await PoolAPI.shared.fetchUpdateStatus(fresh: false) {
                    updateStatus = cur
                    if !cur.updating {
                        if cur.stage == "done" {
                            showToast(cur.message.isEmpty ? "CLIProxyAPI 更新成功" : cur.message)
                            await refresh(fresh: true)
                        } else if let err = cur.lastError, !err.isEmpty {
                            showToast("更新失败：\(err)")
                        }
                        return
                    }
                }
            }
        } catch {
            showToast("启动更新失败：\(error.localizedDescription)")
        }
    }

    func fetchPluginStore() async {
        isLoadingPluginStore = true
        defer { isLoadingPluginStore = false }
        do {
            pluginStore = try await PoolAPI.shared.fetchPluginStore()
        } catch {
            showToast("加载插件商店失败：\(error.localizedDescription)")
        }
    }

    func installPlugin(_ item: PluginStoreItem) async {
        installingPlugins.insert(item.uniqueKey)
        defer { installingPlugins.remove(item.uniqueKey) }
        showToast("正在下载并安装 \(item.name)...")
        do {
            let res = try await PoolAPI.shared.installPlugin(id: item.id, sourceId: item.sourceId)
            if let s = res.summary { self.summary = s }
            if res.restarted == true {
                showToast("\(item.name) 已安装并重启生效")
            } else {
                showToast("\(item.name) 已安装，重启服务后生效")
            }
            await fetchPluginStore()
        } catch {
            showToast("安装失败：\(error.localizedDescription)")
        }
    }

    func togglePlugin(id: String, name: String, enabled: Bool) async {
        isUpdatingConfig = true
        defer { isUpdatingConfig = false }
        do {
            let res = try await PoolAPI.shared.togglePlugin(id: id, enabled: enabled)
            if let s = res.summary { self.summary = s }
            showToast("\(name) 已\(enabled ? "启用" : "停用")")
            await fetchPluginStore()
        } catch {
            showToast("操作失败：\(error.localizedDescription)")
        }
    }

    func deletePlugin(id: String, name: String) async {
        isUpdatingConfig = true
        defer { isUpdatingConfig = false }
        do {
            let res = try await PoolAPI.shared.deletePlugin(id: id)
            if let s = res.summary { self.summary = s }
            showToast("已卸载插件 \(name)")
            await fetchPluginStore()
        } catch {
            showToast("卸载失败：\(error.localizedDescription)")
        }
    }

    func restartServerService() async {
        isRestartingServer = true
        defer { isRestartingServer = false }
        do {
            let res = try await PoolAPI.shared.restartServer()
            if let s = res.summary { self.summary = s }
            showToast("CLIProxyAPI 服务已重启生效")
            await fetchPluginStore()
        } catch {
            showToast("重启失败：\(error.localizedDescription)")
        }
    }

    func showToast(_ msg: String) {
        toastMessage = msg
        Task {
            try? await Task.sleep(for: .seconds(2.8))
            if toastMessage == msg {
                toastMessage = nil
            }
        }
    }
}

/// Keep the same TabView and navigation stacks as the window moves between displays.
private struct AdaptiveRootView: View {
    @ObservedObject var vm: PoolViewModel

    var body: some View {
        PoolNavigation(vm: vm) { tab in
            switch tab {
            case .dashboard: QuotaView(vm: vm).id(vm.connectionRevision)
            case .usage: UsageView(vm: vm).id(vm.connectionRevision)
            case .accounts: AccountsView(vm: vm).id(vm.connectionRevision)
            case .proxy: ProxyWorkbenchView(vm: vm).id(vm.connectionRevision)
            case .console: SettingsView(vm: vm)
            }
        }
        .tint(PoolPalette.greenStart)
        .sheet(isPresented: $vm.showUpdateSheet) {
            ServerUpdateSheet(vm: vm)
        }
        .sheet(isPresented: $vm.showAddProviderSheet) {
            AddUpstreamProviderSheet(vm: vm)
        }
        .sheet(item: $vm.oauthTarget) { spec in
            OAuthFlowSheet(vm: vm, spec: spec)
        }
        .sheet(item: $vm.inspectedAccount) { acct in
            CredentialDetailSheet(vm: vm, account: acct)
        }
    }

}

@main
struct PoolMonitorApp: App {
    @StateObject private var vm = PoolViewModel()
    @Environment(\.scenePhase) private var scenePhase

    nonisolated private static let bgRefreshTaskId = (Bundle.main.bundleIdentifier ?? "com.example.poolmonitor") + ".refresh"

    var body: some Scene {
        WindowGroup {
            ZStack(alignment: .top) {
                AdaptiveRootView(vm: vm)
                    .safeAreaInset(edge: .top, spacing: 0) {
                        if vm.isDemo || vm.permissions?.mode == "demo" {
                            Button(vm.isDemo ? "离线示例 · 只读   查看连接设置" : "服务器演示 · 只读   查看连接设置") {
                                vm.consoleTab = 3
                                vm.selectedTab = .console
                            }
                                .font(.caption.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(.thinMaterial)
                        }
                    }

                if vm.toastMessage != nil {
                    PoolViewport(canSplit: false) { _, pane in
                        VStack(spacing: 8) {
                            if let toast = vm.toastMessage {
                                HStack(spacing: 6) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.caption.weight(.bold))
                                    Text(toast)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(2)
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(
                                    Capsule()
                                        .fill(Color(red: 0.08, green: 0.56, blue: 0.38))
                                        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                                )
                                .padding(.horizontal, 16)
                                .transition(.move(edge: .top).combined(with: .opacity))
                            }

                        }
                        .padding(.top, 12)
                        .frame(maxWidth: min(560, pane.frame.width))
                        .frame(width: pane.frame.width, height: pane.frame.height, alignment: .top)
                        .position(x: pane.frame.midX, y: pane.frame.midY)
                    }
                }
            }
            .preferredColorScheme(vm.appearance.colorScheme)
            .animation(.spring(duration: 0.25), value: vm.toastMessage)
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                await vm.refresh(fresh: true)
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    if Task.isCancelled { break }
                    await vm.refresh(fresh: true)
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background {
                    WidgetCenter.shared.reloadAllTimelines()
                    Self.scheduleBackgroundRefresh()
                }
            }
        }
        .backgroundTask(.appRefresh(Self.bgRefreshTaskId)) {
            Self.scheduleBackgroundRefresh()
            _ = try? await PoolAPI.shared.fetchSummary(fresh: true)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    nonisolated private static func scheduleBackgroundRefresh() {
        let req = BGAppRefreshTaskRequest(identifier: bgRefreshTaskId)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 5 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }
}
