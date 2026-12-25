import SwiftUI
import WidgetKit
import AppIntents

// MARK: - Appearance

struct WidgetInk: DynamicProperty {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var mode

    private var dark: Bool { scheme == .dark }
    private func adaptive(_ light: UInt32, _ darkValue: UInt32) -> Color {
        guard mode == .fullColor else { return .primary }
        let value = dark ? darkValue : light
        return Color(red: Double(value >> 16) / 255, green: Double((value >> 8) & 255) / 255,
                     blue: Double(value & 255) / 255)
    }

    var main: Color { adaptive(0x132032, 0xF4F7FF) }
    var sub: Color { mode == .fullColor ? adaptive(0x58697E, 0xABB6C9) : .primary.opacity(0.75) }
    var mint: Color { adaptive(0x008567, 0x5AE6BA) }
    var indigo: Color { adaptive(0x6359DE, 0xAC9DFF) }
    var rule: Color { main.opacity(dark ? 0.14 : 0.10) }
    var track: Color { main.opacity(dark ? 0.16 : 0.12) }
    var surface: Color { mode == .fullColor ? adaptive(0xF8FAFE, 0x101722) : .clear }

    func accent(_ percent: Int?, weekly: Bool) -> Color {
        guard let percent else { return sub }
        if percent <= 15 { return adaptive(0xC53643, 0xFF8083) }
        if percent <= 35 { return adaptive(0xB55C00, 0xFFB459) }
        return weekly ? indigo : mint
    }

    func fill(_ percent: Int?, weekly: Bool) -> LinearGradient {
        let end = accent(percent, weekly: weekly)
        let start = (percent ?? 0) <= 35 ? end : (weekly ? adaptive(0x457CED, 0x70ADFF)
                                                      : adaptive(0x00A9B0, 0x39BFD9))
        return LinearGradient(colors: [start, end], startPoint: .leading, endPoint: .trailing)
    }
}

struct WidgetAmbientBackground: View {
    var ink = WidgetInk()
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        if mode == .fullColor {
            ZStack {
                ink.surface
                RadialGradient(colors: [ink.mint.opacity(scheme == .dark ? 0.085 : 0.055), .clear],
                               center: .topLeading, startRadius: 0, endRadius: 175)
                RadialGradient(colors: [ink.indigo.opacity(scheme == .dark ? 0.09 : 0.055), .clear],
                               center: .topTrailing, startRadius: 0, endRadius: 196)
            }
        } else {
            Color.clear
        }
    }
}

/// Matches the three bars on the PoolMonitor app icon.
private struct PoolMark: View {
    var ink = WidgetInk()
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach([0.87, 0.62, 1.0], id: \.self) { scale in
                Capsule().frame(width: 15 * scale, height: 3)
            }
        }
        .foregroundStyle(ink.mint)
        .widgetAccentable()
        .accessibilityHidden(true)
    }
}

private struct RefreshControl: View {
    var ink = WidgetInk()
    let size: CGFloat

    var body: some View {
        Button(intent: RefreshPoolWidgetIntent()) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: size * 0.52, weight: .semibold))
                .foregroundStyle(ink.sub)
                .frame(width: size, height: size)
                .background(ink.main.opacity(0.065), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("刷新额度和活跃账号")
    }
}

// MARK: - Quota dials

private enum Period: CaseIterable {
    case session, weekly
    var isWeekly: Bool { self == .weekly }
    var label: String { isWeekly ? "每周" : "5 小时" }
    func window(_ summary: AppSummary) -> PoolWindow? { isWeekly ? summary.pool.weekly : summary.pool.session }

    func remaining(_ account: SubAccount) -> Int? {
        (isWeekly ? account.weekly : account.session)?.remainingPercent
    }
}

/// One vector path per layer, even for a full dial. The bottom gap holds the label.
private struct TickArc: Shape {
    let divisions: Int
    let filled: Int

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let diameter = min(rect.width, rect.height)
        let outer = diameter * 0.475
        let inner = diameter * 0.400
        for index in 0..<filled {
            let angle = (137 + 266 * Double(index) / Double(divisions - 1)) * .pi / 180
            let x = cos(angle), y = sin(angle)
            path.move(to: CGPoint(x: rect.midX + x * inner, y: rect.midY + y * inner))
            path.addLine(to: CGPoint(x: rect.midX + x * outer, y: rect.midY + y * outer))
        }
        return path
    }
}

private func percentText(_ value: Int?) -> String {
    value.map { "\(max(0, min(100, $0)))%" } ?? "—"
}

private struct QuotaDial: View {
    var ink = WidgetInk()
    let period: Period
    let value: Int?
    let size: CGFloat

    var body: some View {
        let total = size < 65 ? 34 : 42
        let percent = max(0, min(100, value ?? 0))
        let ticks = percent == 0 ? 0 : (percent == 100 ? total :
            max(1, min(total - 1, Int((Double(total * percent) / 100).rounded()))))
        let style = StrokeStyle(lineWidth: size * (total == 34 ? 0.034 : 0.028), lineCap: .round)
        ZStack {
            TickArc(divisions: total, filled: total)
                .stroke(ink.track, style: style)
            TickArc(divisions: total, filled: ticks)
                .stroke(ink.fill(value, weekly: period.isWeekly), style: style)
                .widgetAccentable()

            HStack(alignment: .firstTextBaseline, spacing: 0.5) {
                Text(value == nil ? "—" : "\(percent)")
                    .font(.system(size: size * (percent == 100 ? 0.265 : 0.33), weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .tracking(-0.6)
                if value != nil {
                    Text("%")
                        .font(.system(size: size * 0.155, weight: .semibold, design: .rounded))
                }
            }
            .foregroundStyle(value == 0 ? ink.accent(value, weekly: period.isWeekly) : ink.main)
            .lineLimit(1)
            .fixedSize()
            .offset(y: -size * 0.025)
            Text(size < 55 ? (period.isWeekly ? "7d" : "5h") : period.label)
                .font(.system(size: max(8, min(11.5, size * 0.146)), weight: .semibold))
                .foregroundStyle(ink.sub)
                .lineLimit(1)
                .fixedSize()
                .offset(y: size * 0.326)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(period.label)总池剩余 \(percentText(value))")
    }
}

private struct QuotaGroup: View {
    var ink = WidgetInk()
    let summary: AppSummary
    let period: Period
    let date: Date
    let size: CGFloat
    let horizontal: Bool

    private var window: PoolWindow? { period.window(summary) }

    private var reset: String {
        guard let window else { return "暂无数据" }
        guard let ts = window.nextResetAt else { return "未消耗" }
        let seconds = max(0, Int(ceil(ts - date.timeIntervalSince1970)))
        let minutes = (seconds + 59) / 60
        if minutes == 0 { return "即将重置" }
        if minutes >= 1440 {
            let days = minutes / 1440, hours = minutes / 60 % 24
            return hours == 0 ? "\(days) 天" : "\(days)天\(hours)时"
        }
        if minutes >= 60 {
            let hours = minutes / 60, rest = minutes % 60
            return rest == 0 ? "\(hours) 小时" : "\(hours)时\(rest)分"
        }
        return "\(minutes) 分钟"
    }

    private var dial: some View {
        QuotaDial(period: period, value: window?.remainingPercent, size: size)
    }

    var body: some View {
        Group {
            if horizontal {
                HStack(spacing: size < 68 ? 6 : 9) {
                    dial
                    VStack(alignment: .leading, spacing: 4) {
                        Text(window?.nextResetAt == nil ? "重置时间" : "距离重置")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(ink.sub)
                        Text(reset)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(ink.main)
                            .minimumScaleFactor(0.77)
                    }
                }
            } else {
                VStack(spacing: 2) {
                    dial
                    HStack(spacing: 3) {
                        if window?.nextResetAt != nil, size >= 58 {
                            Image(systemName: "clock")
                                .font(.system(size: 8, weight: .medium))
                                .accessibilityLabel("距离重置")
                        }
                        Text(reset)
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .minimumScaleFactor(0.82)
                    }
                    .frame(width: size)
                    .foregroundStyle(ink.sub)
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Accounts

private struct AccountMonogram: View {
    var ink = WidgetInk()
    let row: WidgetAccountActivity.Row
    let size: CGFloat

    var body: some View {
        let accent = row.isRecent ? ink.mint : ink.sub
        Text(String(row.displayName.prefix(1)).uppercased())
            .font(.system(size: size * 0.46, weight: .semibold, design: .rounded))
            .foregroundStyle(accent)
            .frame(width: size, height: size)
            .background(accent.opacity(row.isRecent ? 0.15 : 0.10), in: Circle())
            .overlay(alignment: .bottomTrailing) {
                if row.isRecent {
                    Circle().fill(ink.mint)
                        .frame(width: size * 0.29, height: size * 0.29)
                        .overlay(Circle().stroke(ink.surface, lineWidth: 1.4))
                        .widgetAccentable()
                }
            }
            .privacySensitive()
            .accessibilityHidden(true)
    }
}

private struct AccountName: View {
    var ink = WidgetInk()
    let row: WidgetAccountActivity.Row
    let fontSize: CGFloat

    var body: some View {
        Text(row.displayName)
            .font(.system(size: fontSize, weight: row.isRecent ? .semibold : .medium))
            .foregroundStyle(ink.main)
            .lineLimit(1)
            .minimumScaleFactor(0.92)
            .truncationMode(.middle)
            .privacySensitive()
    }
}

private struct AccountMeter: View {
    var ink = WidgetInk()
    let period: Period
    let remaining: Int?

    var body: some View {
        let fraction = CGFloat(min(100, max(0, remaining ?? 0))) / 100
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(ink.track)
                if fraction > 0 {
                    Capsule().fill(ink.accent(remaining, weekly: period.isWeekly))
                        .frame(width: max(2, geometry.size.width * fraction))
                        .widgetAccentable()
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct AccountQuota: View {
    var ink = WidgetInk()
    let period: Period
    let remaining: Int?
    let width: CGFloat

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(percentText(remaining))
                .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(remaining == 0 ? ink.accent(remaining, weekly: period.isWeekly) : ink.main)
                .fixedSize()
            AccountMeter(period: period, remaining: remaining)
                .frame(width: width, height: 3)
        }
        .frame(width: width, alignment: .trailing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(period.label)剩余 \(percentText(remaining))")
    }
}

private func planTitle(_ raw: String) -> String {
    let plan = raw.lowercased()
    switch plan {
    case "pro_100", "pro100": return "Pro 100"
    case "pro_200", "pro200": return "Pro 200"
    default: return plan.capitalized
    }
}

// MARK: - Home screen

struct PoolHomeWidget: View {
    var ink = WidgetInk()
    let summary: AppSummary
    let date: Date
    let family: WidgetFamily

    var body: some View {
        let activity = WidgetAccountActivity(summary: summary, at: date)
        GeometryReader { proxy in
            let size = proxy.size
            Group {
                // WidgetKit can resize the same family when the display changes.
                // Keep the dials and most recent account even in a shallow frame.
                if family == .systemSmall || size.width < 216 {
                    small(activity, size: size)
                } else if family == .systemLarge, size.height >= 212 {
                    large(activity, size: size)
                } else {
                    medium(activity, size: size)
                }
            }
            .frame(width: size.width, height: size.height)
            .foregroundStyle(ink.main)
            .lineLimit(1)
        }
    }

    private var online: String {
        "\(summary.pool.healthyCount)/\(max(summary.pool.healthyCount, summary.pool.totalCount))"
    }

    private var today: String { PoolFormat.tokens(summary.tokens.today.total) }

    private var updateTime: some View {
        Text(Date(timeIntervalSince1970: summary.updatedAt), format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute())
            .font(.system(size: 11.5, weight: .medium, design: .rounded).monospacedDigit())
            .foregroundStyle(ink.sub)
            .accessibilityLabel("上次更新 \(PoolFormat.updatedTime(summary.updatedAt))")
    }

    private func header(compact: Bool = false, condensed: Bool = false) -> some View {
        HStack(spacing: compact || condensed ? 5 : 7) {
            PoolMark()
            Text("Codex")
                .font(.system(size: compact || condensed ? 14 : 16, weight: .semibold, design: .rounded))
                .fixedSize()
            if !compact {
                ViewThatFits(in: .horizontal) {
                    Text("\(online) 可用").fixedSize()
                    Text(online)
                }
                    .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                    .foregroundStyle(ink.sub)
                    .minimumScaleFactor(0.84)
                    .layoutPriority(1)
            }
            Spacer(minLength: 3)
            if !compact && !condensed {
                if family == .systemMedium {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 5) {
                            Text("今日 \(today)")
                            Text("·")
                            updateTime
                        }
                        .fixedSize()
                        Text("今日 \(today)").fixedSize()
                        Text(today).minimumScaleFactor(0.82)
                            .accessibilityLabel("今日 \(today) Token")
                    }
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(ink.sub)
                } else {
                    updateTime
                }
            }
            RefreshControl(size: compact || condensed ? 21 : 25)
        }
    }

    private func small(_ activity: WidgetAccountActivity, size: CGSize) -> some View {
        let margin = min(16, size.width * 0.085)
        let vertical = min(14, size.height * 0.08)
        let showTotals = size.height >= 125 && size.width >= 126
        let dial = max(0, min((size.width - 2 * margin - 4) / 2,
                              size.height - 2 * vertical - (showTotals ? 58 : 41)))
        return VStack(alignment: .leading, spacing: 0) {
            header(compact: true)
            Spacer(minLength: 1)
            HStack(spacing: 0) {
                QuotaDial(period: .session, value: summary.pool.session?.remainingPercent, size: dial)
                Spacer(minLength: 2)
                QuotaDial(period: .weekly, value: summary.pool.weekly?.remainingPercent, size: dial)
            }
            Spacer(minLength: 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    if let row = activity.firstActive {
                        Image(systemName: "waveform")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ink.mint)
                            .widgetAccentable()
                            .accessibilityLabel("近 10 分钟活跃")
                        AccountName(row: row, fontSize: 12)
                        if activity.activeCount > 1 {
                            Text("+\(activity.activeCount - 1)")
                                .foregroundStyle(ink.sub)
                                .fixedSize()
                        }
                    } else {
                        Text(activity.rows.isEmpty ? "暂无可用账号" : "暂无活跃账号")
                            .foregroundStyle(ink.sub)
                    }
                }
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .accessibilityElement(children: .combine)
                if showTotals {
                    HStack(spacing: 4) {
                        ViewThatFits(in: .horizontal) {
                            Text("\(online) 可用").fixedSize()
                            Text(online)
                        }
                        .accessibilityLabel("\(summary.pool.healthyCount) 个账号可用")
                        Spacer(minLength: 0)
                        ViewThatFits(in: .horizontal) {
                            Text("今日 \(today)").fixedSize()
                            Text(today)
                        }
                        .accessibilityLabel("今日 \(today) Token")
                    }
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .minimumScaleFactor(0.84)
                    .foregroundStyle(ink.sub)
                }
            }
        }
        .padding(.horizontal, margin)
        .padding(.vertical, vertical)
    }

    private func medium(_ activity: WidgetAccountActivity, size: CGSize) -> some View {
        let narrow = size.width < 320
        let short = size.height < 150
        let condensed = size.width < 276 || size.height < 116
        let margin: CGFloat = condensed ? 11 : (narrow ? 14 : 17)
        let spacing: CGFloat = condensed ? 7 : (narrow ? 10 : 15)
        let dial = max(0, min(size.width * 0.212, size.height * 0.467, 92))
        let accountWidth = size.width - 2 * (margin + spacing + dial) - (narrow ? 7 : 10)
        let showQuota = accountWidth >= 190 && !short
        return VStack(alignment: .leading, spacing: 0) {
            header(condensed: condensed)
            Spacer(minLength: 4)
            HStack(spacing: spacing) {
                HStack(spacing: narrow ? 6 : 9) {
                    ForEach(Period.allCases, id: \.self) { period in
                        if size.height >= 114 && dial >= 48 {
                            QuotaGroup(summary: summary, period: period, date: date, size: dial, horizontal: false)
                        } else {
                            QuotaDial(period: period, value: period.window(summary)?.remainingPercent, size: dial)
                        }
                    }
                }
                Rectangle().fill(ink.rule).frame(width: 0.7, height: dial)
                VStack(alignment: .leading, spacing: condensed ? 3 : (short ? 5 : 8)) {
                    if activity.rows.isEmpty {
                        Image(systemName: "person.2")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(ink.sub)
                        Text("暂无可用账号")
                            .font(.system(size: 11))
                            .foregroundStyle(ink.sub)
                    } else {
                        HStack(spacing: 4) {
                            Text(activity.activeCount > 0 ? "近期活跃" : "可用账号")
                            Text("\(activity.activeCount > 0 ? activity.activeCount : activity.rows.count) 个")
                                .monospacedDigit()
                                .foregroundStyle(ink.main)
                            if showQuota {
                                Spacer(minLength: 0)
                                ForEach(Period.allCases, id: \.self) { period in
                                    Text(period.label).frame(width: 36, alignment: .trailing)
                                }
                            }
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(ink.sub)
                        .minimumScaleFactor(0.8)
                        let limit = activity.activeCount == 1 ? 1 : 2
                        ForEach(activity.rows.prefix(limit)) { row in
                            HStack(spacing: showQuota ? 4 : 6) {
                                AccountMonogram(row: row, size: condensed ? 18 : (short ? 20 : 23))
                                AccountName(row: row, fontSize: short ? 12 : 13)
                                if showQuota {
                                    Spacer(minLength: 0)
                                    ForEach(Period.allCases, id: \.self) { period in
                                        AccountQuota(period: period, remaining: period.remaining(row.account), width: 36)
                                    }
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                        if limit == 1, let row = activity.firstActive, !showQuota {
                            Text("\(planTitle(row.account.plan)) · 5h \(percentText(row.account.session?.remainingPercent))")
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .foregroundStyle(ink.sub)
                                .minimumScaleFactor(0.8)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 1)
        }
        .padding(.horizontal, margin)
        .padding(.top, short ? 10 : 13)
        .padding(.bottom, short ? 6 : 9)
    }

    private func large(_ activity: WidgetAccountActivity, size: CGSize) -> some View {
        let narrow = size.width < 320
        let short = size.height < 340
        let condensed = size.width < 276 || size.height < 245
        let margin: CGFloat = condensed ? 12 : (narrow ? 15 : 18)
        let width = size.width - margin * 2
        let sideBySide = width >= 400 && size.width > size.height * 1.45
        let resetBelow = width < 224
        let showFooter = size.height >= 272 || sideBySide
        let dial = min(width * 0.246, size.height * 0.216, 90)
        return VStack(alignment: .leading, spacing: 0) {
            header(condensed: condensed)
            Spacer(minLength: 2)
            if sideBySide {
                let leftWidth = min(width * 0.35, 180)
                let diameter = min(leftWidth - 70, (size.height - 108) / 2, 96)
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Period.allCases, id: \.self) { period in
                            QuotaGroup(summary: summary, period: period, date: date, size: diameter, horizontal: true)
                        }
                    }
                    .frame(width: leftWidth)
                    Rectangle().fill(ink.rule).frame(width: 0.75, height: diameter * 2)
                    accountDetails(activity, width: width - leftWidth - 29, height: size.height - 86)
                }
            } else {
                HStack(spacing: narrow ? 6 : 12) {
                    ForEach(Period.allCases, id: \.self) { period in
                        QuotaGroup(summary: summary, period: period, date: date, size: dial, horizontal: !resetBelow)
                            .frame(maxWidth: .infinity, alignment: resetBelow ? .center : .leading)
                    }
                }
                Spacer(minLength: 4)
                Rectangle().fill(ink.rule).frame(height: 0.75)
                // Budget for the header, outer margins, dividers and (optional) totals
                // before allocating rows. The latest accounts always stay at the top.
                let overhead: CGFloat = (condensed ? 54 : (short ? 60 : 66)) + (showFooter ? 25 : 0)
                accountDetails(activity, width: width, height: size.height - dial - overhead - (resetBelow ? 16 : 0))
            }
            Spacer(minLength: 2)
            if showFooter {
                Rectangle().fill(ink.rule).frame(height: 0.75)
                HStack(spacing: 4) {
                    footerMetric("今日", value: today)
                    Spacer(minLength: 2)
                    if width >= 230 {
                        footerMetric("累计", value: PoolFormat.tokens(summary.tokens.allTime.total))
                        Spacer(minLength: 2)
                    }
                    footerMetric("节省", value: PoolFormat.usd(summary.tokens.allTime.savedCostUsd))
                }
                .padding(.top, short ? 7 : 10)
            }
        }
        .padding(.horizontal, margin)
        .padding(.top, short ? 11 : 14)
        .padding(.bottom, short ? 13 : 17)
    }

    private func accountDetails(_ activity: WidgetAccountActivity, width: CGFloat, height: CGFloat) -> some View {
        let narrow = width < 288
        let short = height < 170
        let gap: CGFloat = narrow ? 6 : 9
        let metricWidth = max(36, min(width * 0.16, 65))
        let count = min(activity.visibleRows.count, max(1, Int((height - 24) / 26)))
        let rowHeight = max(25, min(44, (height - (short ? 25 : 30)) / CGFloat(max(1, count))))
        return VStack(alignment: .leading, spacing: 0) {
            if activity.rows.isEmpty {
                VStack(spacing: 7) {
                    Image(systemName: "person.2")
                        .font(.system(size: 23, weight: .medium))
                    Text("暂无可用账号").font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(ink.sub)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if activity.rows.count <= 2 && height >= CGFloat(activity.rows.count) * 62 {
                let rowSpace = height / CGFloat(activity.rows.count)
                ForEach(activity.rows) { row in
                    featuredRow(row, compact: rowSpace < 95 || narrow)
                        .frame(height: min(rowSpace, activity.rows.count == 1 ? 130 : 110))
                }
            } else {
                accountHead(activity, width: metricWidth, gap: gap)
                    .padding(.vertical, short ? 5 : 8)
                ForEach(activity.visibleRows.prefix(count)) { row in
                    accountRow(row, width: metricWidth, gap: gap, short: short, narrow: narrow, showPlan: width >= 245)
                        .frame(height: rowHeight)
                }
            }
        }
    }

    private func featuredRow(_ row: WidgetAccountActivity.Row, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 5 : 10) {
            HStack(spacing: 7) {
                AccountMonogram(row: row, size: compact ? 24 : 30)
                AccountName(row: row, fontSize: compact ? 13 : 15)
                Text(planTitle(row.account.plan))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(ink.sub)
                Spacer(minLength: 0)
                if row.isRecent {
                    Label("近期活跃", systemImage: "waveform")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(ink.mint)
                        .fixedSize()
                        .widgetAccentable()
                }
            }
            HStack(spacing: 16) {
                ForEach(Period.allCases, id: \.self) { period in
                    let remaining = period.remaining(row.account)
                    VStack(spacing: 4) {
                        HStack {
                            Text(period.label).foregroundStyle(ink.sub)
                            Spacer(minLength: 0)
                            Text(percentText(remaining)).fontWeight(.semibold).monospacedDigit()
                        }
                        .font(.system(size: compact ? 11 : 13, weight: .medium, design: .rounded))
                        AccountMeter(period: period, remaining: remaining)
                            .frame(height: compact ? 4 : 5)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func accountHead(_ activity: WidgetAccountActivity, width: CGFloat, gap: CGFloat) -> some View {
        HStack(spacing: gap) {
            if activity.activeCount > 0 {
                HStack(spacing: 5) {
                    Image(systemName: "waveform").foregroundStyle(ink.mint).widgetAccentable()
                    ViewThatFits(in: .horizontal) {
                        Text("近 10 分钟活跃 \(activity.activeCount) 个").fixedSize()
                        Text("近期活跃 \(activity.activeCount) 个").minimumScaleFactor(0.84)
                    }
                    .accessibilityLabel("近 10 分钟活跃 \(activity.activeCount) 个")
                }
            } else {
                Text("可用账号")
            }
            Spacer(minLength: 0)
            ForEach(Period.allCases, id: \.self) { period in
                Text(period.label).frame(width: width, alignment: .trailing)
            }
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(ink.sub)
    }

    private func accountRow(_ row: WidgetAccountActivity.Row, width: CGFloat, gap: CGFloat,
                            short: Bool, narrow: Bool, showPlan: Bool) -> some View {
        HStack(spacing: gap) {
            AccountMonogram(row: row, size: short ? 24 : 27)
            AccountName(row: row, fontSize: narrow ? 12 : 13.5)
                .frame(maxWidth: .infinity, alignment: .leading)
            if showPlan {
                Text(planTitle(row.account.plan))
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(ink.sub)
                    .minimumScaleFactor(0.76)
                    .frame(width: narrow ? 33 : 42, alignment: .leading)
            }
            ForEach(Period.allCases, id: \.self) { period in
                AccountQuota(period: period, remaining: period.remaining(row.account), width: width)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(row.isRecent ? "近 10 分钟有成功请求" : "可用")
    }

    private func footerMetric(_ name: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(name).font(.system(size: 10.5, weight: .medium)).foregroundStyle(ink.sub)
            Text(value).font(.system(size: 11.5, weight: .semibold, design: .rounded))
        }
        .minimumScaleFactor(0.79)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Lock screen (no account names)

struct LockScreenRectWidget: View {
    let summary: AppSummary

    var body: some View {
        GeometryReader { proxy in
            let size = max(0, min(66, (proxy.size.width - 6) / 2, proxy.size.height))
            HStack(spacing: 6) {
                ForEach(Period.allCases, id: \.self) { period in
                    QuotaDial(period: period, value: period.window(summary)?.remainingPercent, size: size)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct LockScreenCircularWidget: View {
    let summary: AppSummary

    var body: some View {
        let useWeek = summary.pool.session == nil && summary.pool.weekly != nil
        GeometryReader { proxy in
            QuotaDial(period: useWeek ? .weekly : .session,
                      value: (summary.pool.session ?? summary.pool.weekly)?.remainingPercent,
                      size: min(proxy.size.width, proxy.size.height))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct LockScreenInlineWidget: View {
    let summary: AppSummary

    var body: some View {
        Label("5h \(percentText(summary.pool.session?.remainingPercent)) · 周 \(percentText(summary.pool.weekly?.remainingPercent)) · \(PoolFormat.tokens(summary.tokens.today.total))",
              systemImage: "chart.bar.fill")
            .monospacedDigit()
    }
}

struct PoolWidgetEmptyView: View {
    var ink = WidgetInk()
    let message: String
    let accessory: Bool

    var body: some View {
        if accessory {
            Label("待刷新", systemImage: "arrow.clockwise").font(.caption)
        } else {
            VStack(spacing: 8) {
                PoolMark()
                Text(message)
                    .font(.caption.weight(.medium))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(ink.sub)
                    .lineLimit(2)
                RefreshControl(size: 28)
            }
            .padding(12)
        }
    }
}
