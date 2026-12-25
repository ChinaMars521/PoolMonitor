import UIKit
import SwiftUI

/// A real tab host, two real read-only screens, and three inert navigation stacks.
/// Scoped to a test bundle with no production settings or network tasks.
private struct TestScreen: View {
    @ObservedObject var vm: PoolViewModel
    let tab: AppTab
    @Environment(\.poolMenuPresented) private var menu
    @State private var token = UUID()

    var body: some View {
        Group {
            switch tab {
            case .dashboard: QuotaView(vm: vm)
            case .usage: UsageView(vm: vm)
            default:
                NavigationStack {
                    Text(tab.sidebarTitle)
                        .navigationTitle(tab.sidebarTitle)
                        .toolbar { PoolMenuToolbar() }
                }
            }
        }
        .onAppear { record() }
        .onChange(of: menu != nil) { _, _ in record() }
    }

    private func record() {
        if let previous = vm.tabState[tab] {
            precondition(previous == token, "Page state lost on \(tab)")
        }
        vm.tabState[tab] = token
        if vm.selectedTab == tab { vm.testMenu = menu }
    }
}

private struct OfflineRoot: View {
    @ObservedObject var vm: PoolViewModel
    var body: some View {
        PoolNavigation(vm: vm) { tab in TestScreen(vm: vm, tab: tab) }
            .tint(PoolPalette.greenStart)
            .frame(width: vm.size.width, height: vm.size.height)
            .environment(\.locale, Locale(identifier: "zh_CN"))
            .environment(\.horizontalSizeClass, vm.compact ? .compact : .regular)
            .environment(\.poolPreviewRegions, vm.regions)
            .environment(\.colorScheme, vm.scheme)
            .environment(\.dynamicTypeSize, vm.textSize)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

@main
final class PoolNavigationTests: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    private let vm = PoolViewModel()

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        setbuf(stdout, nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { Task { await self.run() } }
        return true
    }

    private func run() async {
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let root = UIHostingController(rootView: OfflineRoot(vm: vm))
        let frame = CGRect(x: 0, y: 0, width: 1000, height: 1050)
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first!
        let testWindow = UIWindow(windowScene: scene)
        testWindow.frame = frame
        testWindow.alpha = 0
        window = testWindow
        testWindow.rootViewController = root
        root.view.frame = frame
        root.overrideUserInterfaceStyle = .dark
        testWindow.isHidden = false

        func settle(_ ticks: Int = 5) async {
            for _ in 0..<ticks {
                testWindow.layoutIfNeeded()
                try? await Task.sleep(for: .milliseconds(65))
            }
        }
        func capture(_ name: String) {
            let im = UIGraphicsImageRenderer(size: vm.size).image { _ in
                _ = root.view.drawHierarchy(in: root.view.bounds, afterScreenUpdates: true)
            }
            let png = im.pngData()!
            precondition(png.count > 60_000, "Empty preview \(name)")
            try! png.write(to: output.appendingPathComponent(name + ".png"))
        }
        func views(_ v: UIView) -> [UIView] {
            [v] + v.subviews.flatMap(views)
        }
        await settle()
        let tabs = root.children.compactMap { $0 as? UITabBarController }.first!
        var checks = 0
        func check(_ expected: AppTab, sidebar: Bool, open: Bool = false) {
            precondition(root.children.contains { $0 === tabs }, "Recreated tab controller")
            precondition(vm.selectedTab == expected && tabs.selectedIndex == expected.rawValue)
            precondition(tabs.viewControllers?.count == AppTab.allCases.count)
            precondition(abs(tabs.view.bounds.width - vm.size.width) < 1, "Menu resized the detail")
            if #available(iOS 18.0, *) {
                precondition(tabs.isTabBarHidden == sidebar, "Wrong tab bar visibility on \(expected)")
            }
            let elements = views(tabs.selectedViewController!.view)
            let count = elements.filter { $0.accessibilityIdentifier == "sidebar.open" }.count
            precondition(count == (sidebar ? 1 : 0), "Found \(count) menu buttons on \(expected)")
            precondition((vm.testMenu != nil) == sidebar && (vm.testMenu?.wrappedValue ?? false) == open)
            if (expected == .usage || expected == .dashboard) && vm.regions.division == nil {
                let title = expected == .usage ? "使用记录" : "运行概览"
                let labels = elements.compactMap { $0 as? UILabel }.filter { $0.text == title }
                // A large title lives outside the scroll view's SwiftUI content frame.
                // Verify that there is a visible, unclipped title in the UIKit hierarchy.
                let visible = labels.contains { label in
                    var current: UIView? = label
                    while let item = current, item !== testWindow {
                        if item.isHidden || item.alpha < 0.01 { return false }
                        if item.clipsToBounds && !item.bounds.intersects(label.convert(label.bounds, to: item)) {
                            return false
                        }
                        current = item.superview
                    }
                    return true
                }
                precondition(visible, "Missing navigation title on \(expected)")
            }
            checks += 1
        }

        let portrait = vm.size
        let landscape = CGSize(width: 867, height: 635)
        let outer = CGSize(width: 382, height: 644)
        check(.dashboard, sidebar: true)
        capture("dashboard")
        vm.testMenu!.wrappedValue = true
        await settle()
        check(.dashboard, sidebar: true, open: true)
        capture("menu")
        vm.selectedTab = .usage
        await settle()
        check(.usage, sidebar: true)
        capture("usage")
        vm.testMenu!.wrappedValue = true
        await settle()
        capture("usage-menu")
        vm.size = outer
        vm.compact = true
        await settle()
        check(.usage, sidebar: false)
        capture("outer")
        vm.compact = false
        vm.size = landscape
        await settle()
        check(.usage, sidebar: true)
        capture("landscape")
        vm.testMenu!.wrappedValue = true
        await settle()
        vm.regions = PoolRegions(division: CGRect(x: 405, y: -25, width: 40, height: 750))
        await settle()
        check(.usage, sidebar: false)
        capture("book")
        vm.size = portrait
        vm.regions = PoolRegions(division: CGRect(x: -10, y: 365, width: 710, height: 40))
        await settle()
        check(.usage, sidebar: false)
        capture("laptop")
        vm.regions = PoolRegions()
        await settle()
        check(.usage, sidebar: true)
        vm.textSize = .accessibility2
        vm.scheme = .light
        vm.testMenu!.wrappedValue = true
        await settle()
        check(.usage, sidebar: true, open: true)
        capture("menu-large")
        vm.testMenu!.wrappedValue = false
        await settle()
        capture("usage-large")
        vm.textSize = .large
        await settle()
        vm.testMenu!.wrappedValue = true
        await settle()
        capture("menu-light")
        vm.testMenu!.wrappedValue = false
        vm.scheme = .dark
        await settle()

        // Exercise a real nested picker and search field across rapid fold changes.
        func currentViews() -> [UIView] { views(tabs.selectedViewController!.view) }
        func picker() -> UISegmentedControl? {
            currentViews().compactMap { $0 as? UISegmentedControl }.first { $0.numberOfSegments == 3 }
        }
        func searchField() -> UITextField? { currentViews().compactMap { $0 as? UITextField }.first }
        guard let segments = picker() else { fatalError("Usage selector missing") }
        segments.selectedSegmentIndex = 2
        segments.sendActions(for: .valueChanged)
        await settle()
        guard let field = searchField() else { fatalError("Request search missing") }
        field.text = "harbor"
        field.sendActions(for: .editingChanged)
        NotificationCenter.default.post(name: UITextField.textDidChangeNotification, object: field)
        await settle()
        capture("search")
        for cycle in 0..<18 {
            let mode = cycle % 3
            vm.size = [outer, landscape, portrait][mode]
            vm.compact = mode == 0
            vm.regions = mode == 1
                ? PoolRegions(division: CGRect(x: 414, y: -5, width: 40, height: 740))
                : PoolRegions()
            await settle(1)
        }
        await settle()
        check(.usage, sidebar: true)
        precondition(picker()?.selectedSegmentIndex == 2 && searchField()?.text == "harbor", "Search lost after resize")
        capture("search-retained")
        for tab in [AppTab.accounts, .proxy, .console, .dashboard, .usage] {
            vm.selectedTab = tab
            await settle()
            check(tab, sidebar: true)
            vm.testMenu!.wrappedValue = true
            await settle()
            check(tab, sidebar: true, open: true)
            vm.compact = true
            vm.size = outer
            await settle()
            check(tab, sidebar: false)
            vm.size = CGSize(width: 644, height: 382)
            await settle()
            check(tab, sidebar: false)
            vm.compact = false
            vm.size = portrait
            await settle()
            check(tab, sidebar: true)
        }
        precondition(vm.tabState.count == 5)
        precondition(picker()?.selectedSegmentIndex == 2 && searchField()?.text == "harbor", "Search lost after selecting another tab")
        print("Passed \(checks) UIKit navigation checks, 5 retained tab states, 18 rapid resizes, retained search and 13 offline snapshots.")
        testWindow.isHidden = true
        exit(0)
    }
}
