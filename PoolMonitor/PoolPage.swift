import SwiftUI

#if canImport(UIKit) && !POOL_LAYOUT_PREVIEW
private final class PoolRegionView: UIView {
    var report: ((PoolRegions) -> Void)?
    private var latest: PoolRegions?
    private var queued = false

    private func updateRegions() {
        guard window != nil, !bounds.isEmpty else { return }
        let fold = PoolActiveDivision(self)
        let current = PoolRegions(division: fold.isNull ? nil : fold,
                                  occlusions: PoolActiveOcclusions(self).map(\.cgRectValue))
        guard latest != current else { return }
        latest = current
        guard !queued else { return }
        queued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.queued = false
            if let latest = self.latest, self.window != nil { self.report?(latest) }
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        latest = nil
        setNeedsUpdateConstraints()
    }

    override func updateConstraints() {
        // UIKit observes reads here even if the fold changes without a resize.
        updateRegions()
        super.updateConstraints()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateRegions()
    }
}

private struct PoolRegionReader: UIViewRepresentable {
    @Binding var regions: PoolRegions

    func makeUIView(context: Context) -> PoolRegionView {
        let view = PoolRegionView()
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        return view
    }

    func updateUIView(_ view: PoolRegionView, context: Context) {
        view.report = { if regions != $0 { regions = $0 } }
    }
}
#endif

/// Probe the whole viewport, never an inset scroll view that moves in response to the probe.
struct PoolGeometry<Content: View>: View {
    #if POOL_LAYOUT_PREVIEW
    @Environment(\.poolPreviewRegions) private var regions
    #else
    @State private var regions = PoolRegions()
    #endif
    @ViewBuilder var content: (CGSize, PoolRegions) -> Content

    var body: some View {
        GeometryReader { geometry in
            content(geometry.size, regions)
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
                #if canImport(UIKit) && !POOL_LAYOUT_PREVIEW
                .background {
                    if #available(iOS 27.1, *) { PoolRegionReader(regions: $regions) }
                }
                #endif
        }
    }
}

struct PoolViewport<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    var canSplit = true
    @ViewBuilder var content: (PoolPane?, PoolPane) -> Content

    var body: some View {
        PoolGeometry { size, regions in
            let layout = PoolLayout(in: CGRect(origin: .zero, size: size),
                                    regions: regions, canSplit: canSplit)
            let largeText = typeSize >= .xxLarge
            let overview = layout.overview.map { PoolPane(frame: $0, mode: layout.mode, largeText: largeText) }
            let detail = PoolPane(frame: layout.detail, mode: layout.mode, largeText: largeText)
            content(overview, detail)
        }
    }
}

extension View {
    func poolFrame(_ frame: CGRect) -> some View {
        // ScrollView clips its own contents. UIKit also hosts the large
        // navigation title above those bounds and needs that area visible.
        self.frame(width: frame.width, height: frame.height)
            .contentShape(Rectangle())
            .position(x: frame.midX, y: frame.midY)
    }
}

/// A single scroll view on flat screens. When folded, only the overview moves
/// out into a second scroll view. The detail keeps its identity and bindings.
struct PoolPage<Overview: View, Detail: View>: View {
    var spacing: CGFloat = 16
    var canSplit = true
    @ViewBuilder var overview: (PoolPane) -> Overview
    @ViewBuilder var detail: (PoolPane) -> Detail

    var body: some View {
        PoolViewport(canSplit: canSplit) { first, main in
            ZStack(alignment: .topLeading) {
                if let first {
                    scroll(in: first) { overview(first) }
                }
                scroll(in: main) {
                    if first == nil { overview(main) }
                    detail(main)
                }
            }
        }
    }

    private func scroll<Content: View>(in pane: PoolPane, @ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(spacing: spacing, content: content)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, pane.inset)
                .padding(.vertical, min(pane.inset, spacing))
        }
        .scrollDismissesKeyboard(.interactively)
        .poolFrame(pane.frame)
    }
}

/// A long set of sections gets a menu when individual segments would truncate.
struct PoolSectionPicker: View {
    let title: String
    @Binding var selection: Int
    let titles: [String]
    let pane: PoolPane

    var reservedWidth: CGFloat = 0

    private var fits: Bool {
        let longest = titles.map { text in
            text.reduce(CGFloat.zero) { $0 + ($1.isASCII ? 7.5 : 14) }
        }.max() ?? 0
        return !pane.largeText && pane.contentWidth - reservedWidth >= CGFloat(titles.count) * (longest + 15)
    }

    var body: some View {
        if fits {
            Picker(title, selection: $selection) {
                ForEach(titles.indices, id: \.self) { i in Text(titles[i]).tag(i) }
            }
            .pickerStyle(.segmented)
        } else {
            Menu {
                Picker(title, selection: $selection) {
                    ForEach(titles.indices, id: \.self) { i in Text(titles[i]).tag(i) }
                }
            } label: {
                HStack(spacing: 8) {
                    Text(titles.indices.contains(selection) ? titles[selection] : title)
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.bold))
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
            .accessibilityLabel(title)
            .accessibilityValue(titles.indices.contains(selection) ? titles[selection] : "")
        }
    }
}

extension PoolPane {
    func cardColumns(spacing: CGFloat = 14, allowPair: Bool = true) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top),
              count: isWide && allowPair ? 2 : 1)
    }
}

/// Keep the main editor on the same side of the hinge when switching modules.
struct PoolModulePicker: View {
    let title: String
    @Binding var selection: Int
    let titles: [String]
    let icons: [String]
    let pane: PoolPane

    var body: some View {
        if pane.isSplit {
            let pairs = pane.isStacked && pane.contentWidth >= (pane.largeText ? 530 : 360)
            LazyVGrid(columns: paneColumns(pairs), spacing: 10) {
                ForEach(titles.indices, id: \.self) { i in
                    let selected = selection == i
                    Button {
                        selection = i
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: icons[i])
                                .frame(width: 26)
                                .foregroundStyle(PoolPalette.greenText)
                            Text(titles[i])
                                .font(.body.weight(selected ? .semibold : .regular))
                                .multilineTextAlignment(.leading)
                                .foregroundStyle(.primary)
                            Spacer(minLength: 0)
                            Image(systemName: "checkmark")
                                .font(.subheadline.bold())
                                .foregroundStyle(PoolPalette.greenText)
                                .opacity(selected ? 1 : 0)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(minHeight: 56)
                        .background(selected ? PoolPalette.greenStart.opacity(0.15) : Color.primary.opacity(0.045),
                                    in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        } else {
            PoolSectionPicker(title: title, selection: $selection, titles: titles, pane: pane)
        }
    }

    private func paneColumns(_ pairs: Bool) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 10), count: pairs ? 2 : 1)
    }
}
