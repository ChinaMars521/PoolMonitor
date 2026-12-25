import SwiftUI

// MARK: - Design Tokens (EasyCLIProxyAPI + CPAMC + Antigravity Emerald)

enum PoolPalette {
    // Signature Antigravity Emerald (Live pool & healthy traffic)
    static let greenStart = Color(red: 0.063, green: 0.725, blue: 0.506) // #10B981
    static let greenEnd = Color(red: 0.133, green: 0.773, blue: 0.369)   // #22C55E
    static let greenText = Color(red: 0.08, green: 0.65, blue: 0.42)

    // Semantic Dashboard Accents (from EasyCLIProxyAPI & CPAMC)
    static let blue = Color(red: 0.231, green: 0.510, blue: 0.965)       // #3B82F6 (Tokens / Charts)
    static let prussian = Color(red: 0.055, green: 0.247, blue: 0.400)   // #0E3F66 (CPAMC Primary)
    static let indigo = Color(red: 0.388, green: 0.400, blue: 0.945)     // #6366F1 (Models / Reasoning)
    static let amber = Color(red: 0.961, green: 0.620, blue: 0.043)      // #F59E0B (Cache / Warnings)
    static let rose = Color(red: 0.937, green: 0.267, blue: 0.267)       // #EF4444 (Errors / Failures)
    static let pink = Color(red: 0.925, green: 0.286, blue: 0.600)       // #EC4899 (Cache Write / Accent)

    static let chartColors: [Color] = [blue, greenStart, indigo, amber, pink, .teal]

    static let greenFillGradient = LinearGradient(
        colors: [greenStart.opacity(0.62), greenEnd.opacity(0.82)],
        startPoint: .leading,
        endPoint: .trailing
    )
    static let greenSolidGradient = LinearGradient(
        colors: [greenStart, greenEnd],
        startPoint: .leading,
        endPoint: .trailing
    )

    static func canvasBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.067, green: 0.071, blue: 0.086) // #111216 Obsidian Ink
            : Color(red: 0.961, green: 0.965, blue: 0.973) // #F5F6F8 Crisp Alabaster
    }

    static func cardBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.106, green: 0.114, blue: 0.137) // #1B1D23 Elevated Surface
            : Color.white
    }

    static func cardBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.085)
            : Color.black.opacity(0.075)
    }

    static func subtleSurface(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.055)
            : Color(red: 0.949, green: 0.955, blue: 0.965)
    }
}

// MARK: - Crisp Bento Card Modifier

struct CPACardModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var padding: CGFloat = 16
    var cornerRadius: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(PoolPalette.cardBackground(scheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(PoolPalette.cardBorder(scheme), lineWidth: 0.8)
            )
            .shadow(
                color: scheme == .dark ? .clear : Color.black.opacity(0.03),
                radius: 8, x: 0, y: 2
            )
    }
}

extension View {
    func cpaCard(padding: CGFloat = 16, cornerRadius: CGFloat = 16) -> some View {
        modifier(CPACardModifier(padding: padding, cornerRadius: cornerRadius))
    }
}

// MARK: - Provider Metadata & Brand Badges

struct OAuthProviderSpec: Identifiable {
    let id: String
    let name: String
    let subtitle: String
    let icon: String
    let tint: Color

    static let all: [OAuthProviderSpec] = [
        .init(id: "codex", name: "Codex OAuth", subtitle: "ChatGPT Plus / Pro / Team 订阅池", icon: "cpu.fill", tint: Color(red: 0.34, green: 0.45, blue: 0.98)),
        .init(id: "claude", name: "Claude OAuth", subtitle: "Anthropic Claude Pro / Max 订阅", icon: "sparkles", tint: Color(red: 0.85, green: 0.44, blue: 0.28)),
        .init(id: "antigravity", name: "Antigravity OAuth", subtitle: "Google Antigravity 订阅账号", icon: "triangle.fill", tint: Color(red: 0.24, green: 0.56, blue: 0.97)),
        .init(id: "kimi", name: "Kimi OAuth", subtitle: "Moonshot Kimi 订阅账号", icon: "k.square.fill", tint: Color(red: 0.12, green: 0.12, blue: 0.15)),
        .init(id: "xai", name: "xAI OAuth", subtitle: "Grok / xAI Build 订阅账号", icon: "bolt.circle.fill", tint: Color(red: 0.20, green: 0.22, blue: 0.27)),
        .init(id: "devin", name: "Devin OAuth", subtitle: "Cognition Devin 订阅账号", icon: "circle.grid.2x2.fill", tint: Color(red: 0.07, green: 0.66, blue: 0.54)),
        .init(id: "copilot", name: "GitHub Copilot", subtitle: "Copilot 订阅 OAuth 接入", icon: "chevron.left.forwardslash.chevron.right", tint: Color(red: 0.44, green: 0.32, blue: 0.88)),
        .init(id: "meta", name: "Meta OAuth", subtitle: "Muse / Meta AI 渠道授权", icon: "infinity", tint: Color(red: 0.08, green: 0.49, blue: 0.96)),
    ]

    static func spec(for provider: String) -> OAuthProviderSpec {
        let key = provider.lowercased()
        if key == "anthropic" { return all[1] }
        return all.first(where: { $0.id == key })
            ?? OAuthProviderSpec(id: key, name: provider.uppercased(), subtitle: "OAuth 凭证", icon: "person.badge.key.fill", tint: PoolPalette.blue)
    }
}

struct ProviderIconBadge: View {
    let provider: String
    var size: CGFloat = 34

    var body: some View {
        let spec = OAuthProviderSpec.spec(for: provider)
        Image(systemName: spec.icon)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(spec.tint)
            .frame(width: size, height: size)
            .background(spec.tint.opacity(0.13), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }
}

// MARK: - Segmented Health Meter (EasyCLIProxyAPI Dashboard Style)

struct SegmentedStatusBar: View {
    struct Segment: Identifiable {
        let id = UUID()
        let fraction: Double
        let color: Color
    }

    let segments: [Segment]
    var height: CGFloat = 5

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                HStack(spacing: 2) {
                    ForEach(segments.filter { $0.fraction > 0 }) { seg in
                        Capsule()
                            .fill(seg.color)
                            .frame(width: max(height, geo.size.width * CGFloat(min(1, max(0, seg.fraction)))))
                    }
                }
            }
        }
        .frame(height: height)
    }
}

// MARK: - Antigravity-Style Emerald Green Control Bar

struct GreenControlBar: View {
    let remainingPercent: Int
    let paceRemainingPercent: Int?
    let leftText: String
    let rightPill: String
    var height: CGFloat = 38
    var showChevron: Bool = false
    var isExpanded: Bool = false

    private var clampedProgress: CGFloat {
        CGFloat(max(0, min(100, remainingPercent))) / 100.0
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: height * 0.26, style: .continuous)
                    .fill(Color.primary.opacity(0.065))
                    .overlay(
                        RoundedRectangle(cornerRadius: height * 0.26, style: .continuous)
                            .stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
                    )

                if clampedProgress > 0 {
                    RoundedRectangle(cornerRadius: height * 0.26, style: .continuous)
                        .fill(PoolPalette.greenFillGradient)
                        .frame(width: max(8, w * clampedProgress))
                }

                if let pace = paceRemainingPercent, pace > 2, pace < 98 {
                    let x = w * CGFloat(pace) / 100.0
                    Capsule()
                        .fill(Color.primary.opacity(0.45))
                        .frame(width: 2, height: max(10, height - 14))
                        .position(x: x, y: height / 2)
                }

                HStack(spacing: 6) {
                    if !leftText.isEmpty {
                        Text(leftText)
                            .font(.system(size: height >= 32 ? 12 : 11, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if !rightPill.isEmpty {
                        Text(rightPill)
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    if showChevron {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }
                }
                .padding(.horizontal, 10)
            }
        }
        .frame(height: height)
    }
}

/// Mini 20-bucket sparkline showing recent per-account traffic health (CLIProxyAPI v8).
struct MiniTrafficSparkline: View {
    let buckets: [RecentTrafficBucket]
    var height: CGFloat = 18

    var body: some View {
        let slice = Array(buckets.suffix(20))
        let maxVal = max(1, slice.map { $0.success + $0.failed }.max() ?? 1)
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(slice) { b in
                let total = b.success + b.failed
                let ratio = total == 0 ? 0.14 : max(0.24, Double(total) / Double(maxVal))
                let color: Color = total == 0
                    ? Color.primary.opacity(0.10)
                    : (b.failed > b.success ? PoolPalette.rose : PoolPalette.greenStart)
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(color)
                    .frame(maxWidth: .infinity)
                    .frame(height: max(2.5, height * CGFloat(ratio)))
            }
        }
        .frame(height: height)
    }
}

/// Compact bar used in widgets and model/account breakdown rows.
struct CompactGreenBar: View {
    let percent: Int
    var height: CGFloat = 7
    var tint: Color? = nil

    private var clamped: CGFloat {
        CGFloat(max(0, min(100, percent))) / 100.0
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.09))
                if clamped > 0 {
                    if let tint {
                        Capsule()
                            .fill(tint)
                            .frame(width: max(height, geo.size.width * clamped))
                    } else {
                        Capsule()
                            .fill(PoolPalette.greenSolidGradient)
                            .frame(width: max(height, geo.size.width * clamped))
                    }
                }
            }
        }
        .frame(height: height)
    }
}
