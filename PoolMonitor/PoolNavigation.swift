import SwiftUI

enum AppTab: Int, CaseIterable, Identifiable {
    case dashboard = 0
    case usage = 1
    case accounts = 2
    case proxy = 3
    case console = 4

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "总览"
        case .usage: return "用量"
        case .accounts: return "账号"
        case .proxy: return "路由"
        case .console: return "控制台"
        }
    }

    var sidebarTitle: String {
        switch self {
        case .dashboard: return "运行概览"
        case .usage: return "使用记录与费用"
        case .accounts: return "OAuth 与凭证"
        case .proxy: return "渠道、路由与测速"
        case .console: return "日志、配置与系统"
        }
    }

    func sidebarBadge(_ summary: AppSummary?) -> String? {
        guard let summary else { return nil }
        switch self {
        case .dashboard: return summary.pool.session.map { "\($0.remainingPercent)%" }
        case .accounts: return String(summary.accounts.count)
        case .proxy: return summary.server.map { String($0.models.count) }
        case .usage, .console: return nil
        }
    }

    var systemImage: String {
        switch self {
        case .dashboard: return "square.grid.2x2.fill"
        case .usage: return "chart.bar.xaxis"
        case .accounts: return "person.2.badge.key.fill"
        case .proxy: return "arrow.triangle.branch"
        case .console: return "terminal.fill"
        }
    }
}

extension EnvironmentValues {
    @Entry var poolMenuPresented: Binding<Bool>? = nil
}

#if os(iOS)
/// This lives inside each page's NavigationStack so UIKit can position the
/// button around the status area, camera, and the page's existing actions.
struct PoolMenuToolbar: ToolbarContent {
    @Environment(\.poolMenuPresented) private var menu

    var body: some ToolbarContent {
        if let menu {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    menu.wrappedValue = true
                } label: {
                    Label("打开侧栏", systemImage: "sidebar.left")
                }
                .tint(.primary)
                .accessibilityIdentifier("sidebar.open")
            }
        }
    }
}
#endif

/// Keep one tab host through resizing, rotation, and menu presentation.
/// A menu floats above the detail and never takes width away from it.
struct PoolNavigation<Content: View>: View {
    @ObservedObject var vm: PoolViewModel
    @State var menuPresented = false
    @ViewBuilder var page: (AppTab) -> Content
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var compactWidth: Bool { sizeClass == .compact }
    #else
    private var compactWidth: Bool { false }
    #endif

    var body: some View {
        PoolGeometry { size, regions in
            let menu = PoolMenuLayout(size: size, compact: compactWidth, regions: regions,
                                      largeText: typeSize >= .xxLarge)
            let visible = menu.usesSidebar && menuPresented
            tabs(usesSidebar: menu.usesSidebar)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .environment(\.poolMenuPresented, menu.usesSidebar ? $menuPresented : nil)
                .allowsHitTesting(!visible)
                .accessibilityHidden(visible)
                .overlay(alignment: .leading) {
                    ZStack(alignment: .leading) {
                        if visible {
                            Color.black.opacity(0.56)
                                .ignoresSafeArea()
                                .onTapGesture { menuPresented = false }
                                .accessibilityHidden(true)
                                .transition(.opacity)
                            PoolSidebar(vm: vm, presented: $menuPresented)
                                .frame(width: menu.width)
                                .transition(reduceMotion ? .opacity : .move(edge: .leading))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.23), value: visible)
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 18).onEnded { drag in
                        if menu.acceptsSwipe(from: drag.startLocation.x, translation: drag.translation, isOpen: visible) {
                            menuPresented = !visible
                        }
                    }, including: menu.usesSidebar ? .all : .subviews
                )
                .onChange(of: menu.usesSidebar) { _, enabled in
                    if !enabled { menuPresented = false }
                }
                .onChange(of: vm.selectedTab) { _, _ in menuPresented = false }
        }
    }

    @ViewBuilder
    private func tabs(usesSidebar: Bool) -> some View {
        #if os(macOS) && POOL_LAYOUT_PREVIEW
        page(vm.selectedTab)
        #else
        TabView(selection: $vm.selectedTab) {
            ForEach(AppTab.allCases) { tab in
                page(tab)
                    .toolbar(usesSidebar ? .hidden : .visible, for: .tabBar)
                    .tabItem { Label(tab.title, systemImage: tab.systemImage) }
                    .tag(tab)
            }
        }
        #endif
    }
}

private struct PoolSidebar: View {
    @ObservedObject var vm: PoolViewModel
    @Binding var presented: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        PoolViewport(canSplit: false) { _, pane in
            VStack(spacing: 0) {
                titleBar
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        serverHeader
                        section("工作台")
                        ForEach(AppTab.allCases) { tab in
                            menuRow(tab)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .poolFrame(pane.frame)
        }
        .buttonStyle(.plain)
        .background {
            if reduceTransparency {
                PoolPalette.cardBackground(scheme).ignoresSafeArea()
            } else {
                let surface = scheme == .dark ? Color(red: 0.24, green: 0.26, blue: 0.27)
                                              : Color(red: 0.96, green: 0.97, blue: 0.98)
                Rectangle().fill(.regularMaterial)
                    .overlay(surface.opacity(0.88))
                    .ignoresSafeArea()
            }
        }
        .overlay(alignment: .trailing) {
            Rectangle().fill(Color.primary.opacity(0.09)).frame(width: 0.5).ignoresSafeArea()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("PoolMonitor 主菜单")
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { presented = false }
    }

    private var titleBar: some View {
        ZStack(alignment: .trailing) {
            Text("PoolMonitor")
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 52)
                .accessibilityAddTraits(.isHeader)
            Button { presented = false } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 20, weight: .medium))
                    .frame(width: 48, height: 48)
                    .background(Color.primary.opacity(0.10), in: Circle())
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.12)))
                    .contentShape(Circle())
            }
            .accessibilityLabel("收起侧栏")
            .accessibilityIdentifier("sidebar.close")
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }

    private var serverHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(PoolPalette.greenSolidGradient, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("CLIProxyAPI")
                    .font(.subheadline.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                HStack(spacing: 5) {
                    Circle().fill(vm.summary == nil || vm.errorMessage != nil ? PoolPalette.amber : PoolPalette.greenStart)
                        .frame(width: 6, height: 6)
                    Text(connectionLabel)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .padding(.horizontal, 16)
        .padding(.top, 16)
    }

    private var connectionLabel: String {
        if vm.errorMessage != nil { return "连接异常" }
        if let server = vm.summary?.server, !server.version.isEmpty { return "v\(server.version)" }
        if vm.summary != nil { return "已连接" }
        return vm.isLoading ? "连接中" : "未连接"
    }

    private func section(_ title: String) -> some View {
        Text(title)
            .font(.body.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.leading, 16)
            .padding(.top, 35)
            .padding(.bottom, 11)
            .accessibilityAddTraits(.isHeader)
    }

    private func menuRow(_ tab: AppTab) -> some View {
        let badge = tab.sidebarBadge(vm.summary)
        let selected = vm.selectedTab == tab
        return Button {
            presented = false
            if !selected { vm.selectedTab = tab }
        } label: {
            HStack(spacing: 10) {
                icon(tab.systemImage)
                Text(tab.sidebarTitle)
                    .font(.body)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let badge {
                    Text(badge)
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                        .fixedSize()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background(selected ? Color.primary.opacity(0.11) : .clear, in: RoundedRectangle(cornerRadius: 26))
            .contentShape(Rectangle())
        }
        .accessibilityLabel(tab.sidebarTitle)
        .accessibilityValue(badge ?? "")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("sidebar.tab.\(tab.rawValue)")
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 20, weight: .medium))
            .frame(width: 24)
            .foregroundStyle(scheme == .dark ? PoolPalette.greenStart : PoolPalette.greenText)
            .accessibilityHidden(true)
    }
}
