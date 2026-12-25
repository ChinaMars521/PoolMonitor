import CoreGraphics

/// Synthetic local content rectangles. These are test inputs, not device identifiers.
@main
struct PoolLayoutTests {
    static func main() {
        var cases = 0

        @discardableResult
        func check(_ bounds: CGRect, fold: CGRect? = nil, covers: [CGRect] = [],
                   canSplit: Bool = true) -> PoolLayout {
            let regions = PoolRegions(division: fold, occlusions: covers)
            let layout = PoolLayout(in: bounds, regions: regions, canSplit: canSplit)
            let frames = [layout.overview, layout.detail].compactMap { $0 }
            let blocked = (covers + [fold].compactMap { $0 }).filter { !$0.isNull && !$0.isInfinite }
            func diagnostic() -> String { "bounds \(bounds), regions \(regions), result \(layout)" }

            precondition((layout.mode == .single) == (layout.overview == nil), diagnostic())
            precondition(canSplit || layout.mode == .single, diagnostic())
            for frame in frames {
                precondition(!frame.isEmpty && bounds.contains(frame), diagnostic())
                precondition(blocked.allSatisfy { frame.intersection($0).isEmpty }, diagnostic())
                for large in [false, true] {
                    let pane = PoolPane(frame: frame, mode: layout.mode, largeText: large)
                    precondition(pane.isSplit == (frames.count == 2), diagnostic())
                    precondition(pane.isStacked == (layout.mode == .stacked), diagnostic())
                    precondition((0...frame.width).contains(pane.contentWidth), diagnostic())
                }
            }
            if let first = layout.overview, let fold {
                let second = layout.detail
                precondition(first.intersection(second).isEmpty, diagnostic())
                if fold.height > fold.width {
                    precondition(layout.mode == .columns && first.maxX == fold.minX && second.minX == fold.maxX,
                                 diagnostic())
                } else {
                    precondition(layout.mode == .stacked && first.maxY == fold.minY && second.minY == fold.maxY,
                                 diagnostic())
                }
            }
            cases += 1
            return layout
        }

        func pane(_ bounds: CGRect, large: Bool = false) -> PoolPane {
            let layout = check(bounds)
            precondition(layout.mode == .single && layout.detail == bounds)
            return PoolPane(frame: layout.detail, mode: layout.mode, largeText: large)
        }

        let outer = CGRect(x: 0, y: 0, width: 382, height: 644)
        let open = CGRect(x: 0, y: 0, width: 867, height: 635)
        let rotated = CGRect(x: 0, y: 0, width: 669, height: 835)
        let narrow = CGRect(x: 0, y: 0, width: 305, height: 438)
        precondition(!pane(outer).isWide && pane(open).isWide && pane(narrow).isNarrow)
        precondition(pane(rotated).isWide && pane(rotated).usageMetricColumns == 6)
        precondition(!pane(rotated, large: true).isWide)
        precondition(pane(rotated, large: true).usageMetricColumns == 3)
        precondition(pane(outer).usageMetricColumns == 3)
        precondition(pane(narrow).usageMetricColumns == 2)
        let resized = CGRect(x: 0, y: 0, width: 740, height: 600)
        precondition(pane(resized).isWide && !pane(resized, large: true).isWide)

        let book = CGRect(x: 455.5, y: -25, width: 40, height: 700)
        let laptop = CGRect(x: -32, y: 373.5, width: 747, height: 40)
        let columns = check(open, fold: book)
        precondition(columns.mode == .columns && columns.overview?.width == 455.5 && columns.detail.width == 371.5)
        let stacked = check(rotated, fold: laptop)
        precondition(stacked.mode == .stacked && stacked.overview?.height == 373.5 && stacked.detail.height == 421.5)
        precondition(check(open, fold: book, canSplit: false).detail == columns.overview)
        precondition(check(rotated, fold: laptop, canSplit: false).detail == stacked.detail)
        // A keyboard or floating window may leave too little space for a second scroll view.
        let keyboard = CGRect(x: 0, y: 0, width: 669, height: 515)
        precondition(check(keyboard, fold: laptop).detail == stacked.overview)
        let partial = CGRect(x: -25, y: -10, width: 40, height: 660)
        precondition(check(narrow, fold: partial).detail == CGRect(x: 15, y: 0, width: 290, height: 438))
        for inactive in [CGRect.null, .infinite, .zero, book] {
            precondition(check(outer, fold: inactive).detail == outer)
        }

        let top = CGRect(x: 160, y: -10, width: 55, height: 34)
        let right = CGRect(x: 855, y: 25, width: 42, height: 36)
        precondition(check(outer, covers: [top]).detail.minY == 24)
        precondition(check(open, fold: book, covers: [top, right]).detail.maxX == 855)

        // Check overlay selection and geometry separately from the unchanged page bounds.
        var menuCases = 0
        func menu(_ bounds: CGRect, compact: Bool = false, fold: CGRect? = nil,
                  large: Bool = false) -> PoolMenuLayout {
            menuCases += 1
            return PoolMenuLayout(size: bounds.size, compact: compact,
                                  regions: PoolRegions(division: fold), largeText: large)
        }
        precondition(!menu(outer, compact: true).usesSidebar)
        precondition(!menu(CGRect(x: 0, y: 0, width: 644, height: 382), compact: true).usesSidebar)
        precondition(!menu(narrow).usesSidebar)
        precondition(menu(rotated).width == 320 && menu(open).width == 360)
        precondition(menu(rotated, large: true).width == 400)
        precondition(!menu(rotated, fold: laptop).usesSidebar && !menu(open, fold: book).usesSidebar)
        precondition(!menu(keyboard, fold: laptop).usesSidebar && menu(keyboard).usesSidebar)
        for invalid in [CGRect.null, .infinite, .zero, CGRect(x: 908, y: -5, width: 30, height: 860)] {
            precondition(menu(open, fold: invalid) == menu(open))
        }
        for width in stride(from: CGFloat(280), through: 1400, by: 0.5) {
            let bounds = CGRect(x: 0, y: 0, width: width, height: 650)
            for large in [false, true] {
                let layout = menu(bounds, large: large)
                precondition(!menu(bounds, compact: true, large: large).usesSidebar)
                precondition(layout.usesSidebar == (width >= 540))
                let page = PoolPane(frame: bounds, mode: .single, largeText: large)
                precondition([1, 2, 3, 6].contains(page.usageMetricColumns))
                if layout.usesSidebar {
                    precondition(layout.width >= 320 && layout.width <= width - 64)
                    if width >= 660 && !large {
                        precondition(page.isWide && page.usageMetricColumns == 6)
                    }
                }
            }
        }
        let expanded = menu(rotated)
        let rightward = CGSize(width: 60, height: 9)
        let leftward = CGSize(width: -70, height: 15)
        precondition(expanded.acceptsSwipe(from: 0, translation: rightward, isOpen: false))
        precondition(!expanded.acceptsSwipe(from: 28, translation: rightward, isOpen: false))
        precondition(expanded.acceptsSwipe(from: 244, translation: leftward, isOpen: true))
        precondition(!expanded.acceptsSwipe(from: 0, translation: leftward, isOpen: false))
        precondition(!expanded.acceptsSwipe(from: 10, translation: rightward, isOpen: true))
        precondition(!expanded.acceptsSwipe(from: 5, translation: CGSize(width: 52, height: 88), isOpen: false))
        precondition(!expanded.acceptsSwipe(from: 5, translation: CGSize(width: 20, height: 3), isOpen: false))
        precondition(!menu(outer).acceptsSwipe(from: 0, translation: rightward, isOpen: false))
        print("Passed \(menuCases) navigation layouts and 8 swipe checks.")

        // Exercise off-center folds and both edges during continuous resizing.
        for width: CGFloat in [280, 305, 344, 382, 599, 600, 669, 740, 867, 1024] {
            for height: CGFloat in [156, 168, 240, 375, 376, 438, 635, 835] {
                let window = CGRect(x: 18, y: 29, width: width, height: height)
                for offset in stride(from: CGFloat(-40), through: width, by: 13.5) {
                    let fold = CGRect(x: window.minX + offset, y: -25, width: 40, height: height + 90)
                    let result = check(window, fold: fold)
                    let fits = offset >= 280 && width - offset - 40 >= 280 && height >= 168
                    precondition(result.mode == (fits ? .columns : .single))
                }
                for offset in stride(from: CGFloat(-40), through: height, by: 13.5) {
                    let fold = CGRect(x: -60, y: window.minY + offset, width: width + 130, height: 40)
                    let result = check(window, fold: fold)
                    let fits = offset >= 168 && height - offset - 40 >= 168 && width >= 280
                    precondition(result.mode == (fits ? .stacked : .single))
                }
            }
        }
        print("Passed \(cases) viewport layouts with standard and large text.")
    }
}
