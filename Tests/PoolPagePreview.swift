import AppKit
import SwiftUI

@main
struct PoolPagePreview {
    @MainActor static func main() throws {
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let examples: [(String, CGFloat, CGFloat, CGRect?, ColorScheme, DynamicTypeSize)] = [
            ("outer", 382, 644, nil, .light, .large),
            ("open", 867, 635, nil, .light, .large),
            ("open-dark", 867, 635, nil, .dark, .large),
            ("open-portrait", 669, 835, nil, .light, .large),
            ("menu-portrait", 669, 904, nil, .dark, .large),
            ("menu-reference", 670, 952, nil, .dark, .large),
            ("menu-landscape", 867, 635, nil, .light, .large),
            ("open-min", 540, 540, nil, .light, .large),
            ("open-large-type", 669, 635, nil, .dark, .accessibility1),
            ("menu-large-type", 669, 635, nil, .dark, .accessibility1),
            ("menu-min", 540, 540, nil, .light, .large),
            ("menu-short", 768, 325, nil, .light, .large),
            ("open-short", 768, 325, nil, .light, .large),
            ("book", 867, 635, CGRect(x: 455.5, y: -20, width: 40, height: 700), .dark, .large),
            ("laptop", 669, 835, CGRect(x: -15, y: 373.5, width: 730, height: 40), .dark, .large),
            ("split", 305, 438, nil, .light, .large),
            ("text", 344, 550, nil, .dark, .accessibility1)
        ]
        _ = NSApplication.shared
        let vm = PoolViewModel()
        for tab in AppTab.allCases {
            guard NSImage(systemSymbolName: tab.systemImage, accessibilityDescription: nil) != nil else {
                fatalError("Missing menu symbol: \(tab.systemImage)")
            }
        }
        for (name, width, height, fold, scheme, textSize) in examples {
            let content = PoolNavigation(vm: vm, menuPresented: name.hasPrefix("menu-")) { _ in
                QuotaView(vm: vm)
            }
                .frame(width: width, height: height)
                .environment(\.poolPreviewRegions, PoolRegions(division: fold))
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .environment(\.dynamicTypeSize, textSize)
                .environment(\.colorScheme, scheme)
            let rect = NSRect(x: 0, y: 0, width: width, height: height)
            let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            let host = NSHostingView(rootView: content)
            host.frame = rect
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.08))
            host.displayIfNeeded()
            let image = host.bitmapImageRepForCachingDisplay(in: rect)!
            host.cacheDisplay(in: rect, to: image)
            let png = image.representation(using: .png, properties: [:])!
            precondition(png.count > 8_000, "Empty capture: \(name)")
            try png.write(to: output.appendingPathComponent("\(name).png"))
            print("Rendered \(name) \(image.pixelsWide) × \(image.pixelsHigh)")
        }
    }
}
