import AppKit
import SwiftUI

private struct MenuProbe: View {
    @ObservedObject var vm: PoolViewModel
    @Environment(\.poolMenuPresented) var menu
    var body: some View {
        Button { vm.showUpdateSheet = true } label: {
            Color.gray.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(.plain)
        .onAppear { vm.testMenu = menu }
        .onChange(of: menu != nil) { _, _ in vm.testMenu = menu }
    }
}

@main
struct PoolMenuTests {
    @MainActor static func main() {
        _ = NSApplication.shared
        let vm = PoolViewModel()
        let content = PoolNavigation(vm: vm) { _ in MenuProbe(vm: vm) }
            .frame(width: vm.size.width, height: vm.size.height)
            .environment(\.locale, Locale(identifier: "zh_CN"))
            .environment(\.colorScheme, .dark)
        let rect = NSRect(origin: .zero, size: vm.size)
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        let host = NSHostingView(rootView: content)
        host.frame = rect
        window.contentView = host
        window.alphaValue = 0
        window.orderBack(nil)
        _ = window.makeFirstResponder(host)
        defer { window.orderOut(nil) }

        func settle(_ time: Double = 0.29) {
            host.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date(timeIntervalSinceNow: time))
            host.displayIfNeeded()
        }
        // Deliver input only to this process's invisible test window.
        func click(_ x: CGFloat, _ y: CGFloat) {
            for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
                let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: rect.height - y),
                                               modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                               clickCount: 1, pressure: 1)!
                window.sendEvent(event)
                settle(0.02)
            }
            settle()
        }
        func open() {
            precondition(vm.testMenu?.wrappedValue == false)
            vm.testMenu?.wrappedValue = true
            settle()
        }
        settle()
        let titles = ["运行概览", "使用记录与费用", "OAuth 与凭证", "渠道、路由与测速", "日志、配置与系统"]
        precondition(AppTab.allCases.map(\.sidebarTitle) == titles)
        let badges = AppTab.allCases.map { $0.sidebarBadge(vm.summary) }
        precondition(badges == ["76%", nil, "4", "21", nil])
        precondition(AppTab.allCases.allSatisfy { $0.sidebarBadge(nil) == nil })
        for index in [1, 4, 2, 3, 0, 0] {
            open()
            click(115, CGFloat(202 + 52 * index))
            precondition(vm.selectedTab.rawValue == index && vm.testMenu?.wrappedValue == false, "Row \(index) failed")
        }
        open()
        click(276, 32)
        precondition(vm.testMenu?.wrappedValue == false && !vm.showUpdateSheet, "Close button")
        open()
        click(509, 382)
        precondition(vm.testMenu?.wrappedValue == false && !vm.showUpdateSheet, "Backdrop")
        click(509, 382)
        precondition(vm.showUpdateSheet, "Page after closing")
        print("Passed menu row taps, reselection, close button, backdrop and background hit testing.")
    }
}
