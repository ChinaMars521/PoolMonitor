import CoreGraphics

/// All coordinates are local to the content view inside the system navigation bars.
struct PoolRegions: Equatable {
    var division: CGRect?
    var occlusions: [CGRect] = []
}

struct PoolLayout: Equatable {
    enum Mode { case single, columns, stacked }
    let mode: Mode
    let overview: CGRect?
    let detail: CGRect

    init(in bounds: CGRect, regions: PoolRegions, canSplit: Bool = true) {
        var available = bounds
        for rect in regions.occlusions where !rect.isNull && !rect.isInfinite {
            let cover = rect.intersection(available)
            guard !cover.isEmpty else { continue }
            // The camera can meet either edge. Keep the largest unobscured rectangle.
            available = [CGRectEdge.minXEdge, .maxXEdge, .minYEdge, .maxYEdge].map { edge in
                let length: CGFloat
                switch edge {
                case .minXEdge: length = cover.minX - available.minX
                case .maxXEdge: length = available.maxX - cover.maxX
                case .minYEdge: length = cover.minY - available.minY
                case .maxYEdge: length = available.maxY - cover.maxY
                }
                return available.divided(atDistance: length, from: edge).slice
            }.max(by: { $0.width * $0.height < $1.width * $1.height }) ?? available
        }

        guard let fold = regions.division, !fold.isNull, !fold.isInfinite,
              !fold.intersection(available).isEmpty else {
            mode = .single
            overview = nil
            detail = available
            return
        }

        // UIKit includes the fold's interaction margins. It can extend outside this window.
        let band = fold.intersection(available)
        let stacked = fold.width > fold.height
        let first = available.divided(
            atDistance: stacked ? band.minY - available.minY : band.minX - available.minX,
            from: stacked ? .minYEdge : .minXEdge
        ).slice
        let second = available.divided(
            atDistance: stacked ? available.maxY - band.maxY : available.maxX - band.maxX,
            from: stacked ? .maxYEdge : .maxXEdge
        ).slice
        guard canSplit, min(first.width, second.width) >= 280,
              min(first.height, second.height) >= 168 else {
            mode = .single
            overview = nil
            detail = first.width * first.height > second.width * second.height ? first : second
            return
        }
        mode = stacked ? .stacked : .columns
        overview = first
        detail = second
    }
}

struct PoolPane {
    let frame: CGRect
    let mode: PoolLayout.Mode
    let largeText: Bool
    var isSplit: Bool { mode != .single }
    var isStacked: Bool { mode == .stacked }
    var inset: CGFloat { frame.width < 340 ? 10 : (frame.width < 640 ? 14 : 20) }
    var contentWidth: CGFloat { max(0, frame.width - inset * 2) }
    var isNarrow: Bool { contentWidth < 320 || largeText }
    // Two cards plus a 14pt gap still leave 302pt for each inner-display card.
    var isWide: Bool { contentWidth >= (largeText ? 820 : 618) }

    var usageMetricColumns: Int {
        let cellWidth: CGFloat = largeText ? 155 : 94
        return [6, 3, 2].first { CGFloat($0) * (cellWidth + 10) - 10 <= contentWidth } ?? 1
    }
}

/// An overlay only. The dashboard keeps the full window width in both states.
struct PoolMenuLayout: Equatable {
    let width: CGFloat
    var usesSidebar: Bool { width > 0 }

    init(size: CGSize, compact: Bool, regions: PoolRegions, largeText: Bool) {
        let bounds = CGRect(origin: .zero, size: size)
        let divided = regions.division.map {
            !$0.isInfinite && !$0.isNull && !$0.intersection(bounds).isEmpty
        } ?? false
        guard !compact, !divided, size.width >= 540 else {
            width = 0
            return
        }
        // A 320pt sidebar in portrait. Keep a reachable area outside the menu.
        let target = largeText ? 400 : min(360, max(320, (size.width * 0.478).rounded()))
        width = min(target, size.width - 64)
    }

    func acceptsSwipe(from x: CGFloat, translation: CGSize, isOpen: Bool) -> Bool {
        guard usesSidebar, abs(translation.width) > 1.5 * abs(translation.height) else { return false }
        return isOpen ? translation.width < -44 : (x <= 24 && translation.width > 44)
    }
}
