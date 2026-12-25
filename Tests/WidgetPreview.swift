// macOS rendering check for the actual SwiftUI views. No requests or private configuration.
import AppKit
import SwiftUI
import WidgetKit


@main
struct WidgetPreview {
    private static let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

    enum Scenario: String, CaseIterable {
        case normal, dark, stress, idle, low, empty, one, two, wide
    }

    static func example(_ scenario: Scenario) throws -> AppSummary {
        let original = PoolTimelineProvider.sampleSummary
        let raw = try JSONEncoder().encode(original)
        var root = try JSONSerialization.jsonObject(with: raw) as! [String: Any]
        var pool = root["pool"] as! [String: Any]
        var accounts = root["accounts"] as! [[String: Any]]
        switch scenario {
        case .stress:
            let template = accounts[0]
            accounts = (0..<103).map { index in
                var item = template
                item["id"] = "example-\(index)"
                item["name"] = "long-sample-account.\(index)@example.com"
                item["email"] = item["name"]
                item["plan"] = index.isMultiple(of: 2) ? "pro_200" : "plus"
                item["recentRequests"] = [["time": "15:00-15:10", "success": 103 - index, "failed": 0]]
                return item
            }
            for key in ["session", "weekly"] {
                var window = pool[key] as! [String: Any]
                window["remainingPercent"] = 100
                window["available"] = 103
                window["total"] = 134
                window["nextResetAt"] = original.updatedAt + (key == "session" ? 17_940 : 574_800)
                pool[key] = window
            }
        case .empty:
            accounts.removeAll()
            pool.removeValue(forKey: "session")
            pool.removeValue(forKey: "weekly")
        case .two:
            accounts = [accounts[1], accounts[3]]
        case .one:
            accounts = [accounts[1]]
            accounts[0].removeValue(forKey: "weekly")
            pool.removeValue(forKey: "weekly")
        case .low:
            for key in ["session", "weekly"] {
                var window = pool[key] as! [String: Any]
                window["remainingPercent"] = key == "session" ? 8 : 27
                window["nextResetAt"] = original.updatedAt + (key == "session" ? 780 : 88_000)
                pool[key] = window
            }
            for index in accounts.indices {
                accounts[index]["session"] = ["remainingPercent": [0, 4, 16, 12][index], "usedPercent": 0]
                accounts[index]["weekly"] = ["remainingPercent": [37, 0, 51, 20][index], "usedPercent": 0]
            }
        default:
            break
        }
        pool["healthyCount"] = accounts.count
        pool["totalCount"] = scenario == .stress ? 134 : accounts.count
        root["pool"] = pool
        root["accounts"] = accounts
        return try JSONDecoder().decode(AppSummary.self, from: JSONSerialization.data(withJSONObject: root))
    }

    @MainActor
    static func checkInsets<Content: View>(_ view: Content, name: String, w: CGFloat, h: CGFloat) {
        // Render the foreground alone with room beyond its bounds. Checking the
        // final masked PNG would hide the very overflow we're testing for.
        let probe = view.frame(width: w, height: h).padding(8)
            .environment(\.locale, Locale(identifier: "zh_CN"))
        let renderer = ImageRenderer(content: probe)
        guard let image = renderer.cgImage else { fatalError("No foreground for \(name)") }
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { data in
            let context = CGContext(data: data.baseAddress, width: width, height: height,
                                    bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        let margin = 8 + 4
        var foundContent = false
        for index in 0..<(width * height) where pixels[4 * index + 3] > 16 {
            foundContent = true
            let x = index % width, y = index / width
            precondition(x >= margin && x < width - margin && y >= margin && y < height - margin,
                         "Foreground overflow for \(name) at (\(x), \(y))")
        }
        precondition(foundContent, "No visible content for \(name)")
    }

    @MainActor
    static func save<Content: View>(_ view: Content, name: String, w: CGFloat, h: CGFloat,
                                    scheme: ColorScheme, accessory: Bool = false) throws {
        if !accessory { checkInsets(view, name: name, w: w, h: h) }
        let content = ZStack {
            if !accessory { WidgetAmbientBackground() }
            view
        }
        .frame(width: w, height: h)
        .clipShape(RoundedRectangle(cornerRadius: accessory ? 0 : 22, style: .continuous))
        .environment(\.colorScheme, scheme)
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .grayscale(accessory ? 1 : 0)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 3
        guard let image = renderer.cgImage else { fatalError("Rendering failed for \(name)") }
        precondition(image.width == Int(3 * w) && image.height == Int(3 * h))
        let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
        try png.write(to: output.appendingPathComponent(name + ".png"))
    }

    @MainActor
    static func checkResizeBoundaries() throws {
        let data = try example(.stress)
        let date = Date(timeIntervalSince1970: data.updatedAt + 1)
        // Exercise both sides of breakpoints, including non-square transitions.
        let samples: [(WidgetFamily, [Int], [Int])] = [
            (.systemSmall, [112, 116, 124, 126, 130, 141, 155, 169, 174, 185, 205],
             [106, 116, 124, 125, 134, 167, 210]),
            (.systemMedium, [220, 235, 260, 275, 276, 292, 319, 320, 350, 390, 415, 521],
             [102, 113, 114, 115, 116, 130, 141, 149, 150, 172, 188, 196]),
            (.systemLarge, [216, 224, 252, 276, 292, 319, 320, 350, 390, 415, 436, 521],
             [198, 211, 212, 220, 244, 245, 268, 271, 272, 288, 299, 311, 315, 339, 340, 361, 388, 412])
        ]
        var count = 0
        for (family, widths, heights) in samples {
            let widget = PoolHomeWidget(summary: data, date: date, family: family)
            for w in widths {
                for h in heights {
                    checkInsets(widget, name: "\(family) \(w)×\(h)", w: CGFloat(w), h: CGFloat(h))
                    count += 1
                }
            }
        }
        print("Passed \(count) foreground inset checks with 103 synthetic accounts")
    }

    @MainActor
    static func main() throws {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try checkResizeBoundaries()
        for test in Scenario.allCases {
            let model = try example(test)
            let date = Date(timeIntervalSince1970: model.updatedAt + (test == .idle ? 700 : 1))
            let scheme: ColorScheme = [.normal, .stress, .one, .wide].contains(test) ? .light : .dark
            let size: (CGFloat, CGFloat, CGFloat)
            switch test {
            case .stress, .idle, .low, .two: size = (292, 141, 311)
            case .wide: size = (382, 180, 400)
            default: size = (338, 158, 354)
            }
            let (w, h, largeHeight) = size
            for (family, width, height, key) in [
                (WidgetFamily.systemSmall, h, h, "small"),
                (.systemMedium, w, h, "medium"), (.systemLarge, w, largeHeight, "large")
            ] {
                let view = PoolHomeWidget(summary: model, date: date, family: family)
                try save(view, name: "\(key)-\(test.rawValue)", w: width, h: height, scheme: scheme)
            }
        }
        // Synthetic resize probes, independent of any device's point sizes. Vary
        // the two axes separately so wide, shallow containers are covered too.
        let sizes: [(WidgetFamily, CGFloat, CGFloat, String)] = [
            (.systemSmall, 116, 116, "small-narrow"),
            (.systemSmall, 144, 108, "small-shallow"),
            (.systemSmall, 208, 196, "small-roomy"),
            (.systemMedium, 248, 116, "medium-narrow"),
            (.systemMedium, 306, 102, "medium-shallow"),
            (.systemMedium, 470, 160, "medium-roomy"),
            (.systemLarge, 248, 242, "large-narrow"),
            (.systemLarge, 338, 225, "large-shallow"),
            (.systemLarge, 520, 292, "large-roomy")
        ]
        let resizeScenarios: [Scenario] = [.stress, .dark, .two, .one, .empty]
        for scenario in resizeScenarios {
            let data = try example(scenario)
            let date = Date(timeIntervalSince1970: data.updatedAt + 1)
            for (family, w, h, name) in sizes {
                let view = PoolHomeWidget(summary: data, date: date, family: family)
                try save(view, name: "\(name)-\(scenario.rawValue)", w: w, h: h,
                         scheme: [.dark, .two].contains(scenario) ? .dark : .light)
            }
        }
        let model = try example(.dark)
        try save(LockScreenRectWidget(summary: model), name: "rectangular", w: 150, h: 64, scheme: .dark, accessory: true)
        try save(LockScreenCircularWidget(summary: model), name: "circular", w: 48, h: 48, scheme: .dark, accessory: true)
        try save(PoolWidgetEmptyView(message: "暂时无法连接服务器", accessory: false),
                 name: "error", w: 141, h: 141, scheme: .dark)
        print("Rendered \(Scenario.allCases.count * 3 + sizes.count * resizeScenarios.count) home, 2 accessory and 1 error states in \(output.path)")
    }
}
