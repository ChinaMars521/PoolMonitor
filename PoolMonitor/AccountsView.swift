import SwiftUI
import Charts
import UIKit

struct AccountsView: View {
    @ObservedObject var vm: PoolViewModel
    @Environment(\.colorScheme) private var scheme

    @State private var subTab = 0 // 0: 凭证文件, 1: OAuth 登录
    @State private var filterIndex = 0
    @State private var providerFilter: String = "all"
    @State private var sortMode: Int = 0 // 0: 默认状态, 1: 5h额度高→低, 2: 周额度高→低, 3: 即将到期
    @State private var isCompactMode: Bool = (UserDefaults.standard.object(forKey: "poolmonitor.accounts.compactMode") as? Bool) ?? true
    @State private var showDisabledSection = false
    @State private var searchText = ""
    @State private var deleteTarget: SubAccount?

    private var allAccounts: [SubAccount] { vm.summary?.accounts ?? [] }

    private var availableProviders: [String] {
        var seen: Set<String> = []
        var out: [String] = []
        for a in allAccounts {
            let p = a.provider.lowercased()
            if seen.insert(p).inserted { out.append(p) }
        }
        return out
    }

    private var filteredAccounts: [SubAccount] {
        let base = allAccounts.filter { acct in
            if providerFilter != "all" && acct.provider.lowercased() != providerFilter {
                return false
            }
            switch filterIndex {
            case 1: if !(acct.healthy && !acct.disabled) { return false }
            case 2: if acct.healthy && !acct.disabled { return false }
            default: break
            }
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if q.isEmpty { return true }
            return acct.name.lowercased().contains(q)
                || acct.email.lowercased().contains(q)
                || acct.provider.lowercased().contains(q)
        }
        return base.sorted { a, b in
            switch sortMode {
            case 1:
                let sa = a.session?.remainingPercent ?? -1
                let sb = b.session?.remainingPercent ?? -1
                if sa != sb { return sa > sb }
                return (a.weekly?.remainingPercent ?? -1) > (b.weekly?.remainingPercent ?? -1)
            case 2:
                let wa = a.weekly?.remainingPercent ?? -1
                let wb = b.weekly?.remainingPercent ?? -1
                if wa != wb { return wa > wb }
                return (a.session?.remainingPercent ?? -1) > (b.session?.remainingPercent ?? -1)
            case 3:
                let ea = a.subscriptionUntil ?? .greatestFiniteMagnitude
                let eb = b.subscriptionUntil ?? .greatestFiniteMagnitude
                if ea != eb { return ea < eb }
                return a.name < b.name
            default:
                let rank: (SubAccount) -> Int = { acct in
                    if acct.healthy && !acct.disabled { return 0 }
                    if !acct.disabled { return 1 }
                    return 2
                }
                if rank(a) != rank(b) { return rank(a) < rank(b) }
                let sa = a.session?.remainingPercent ?? 0
                let sb = b.session?.remainingPercent ?? 0
                if sa != sb { return sa > sb }
                return (a.weekly?.remainingPercent ?? 0) > (b.weekly?.remainingPercent ?? 0)
            }
        }
    }

    var body: some View {
        NavigationStack {
            PoolPage(spacing: 12) { pane in
                PoolSectionPicker(
                    title: "账号视图", selection: $subTab,
                    titles: ["凭证池 (\(allAccounts.count))", "OAuth 与绑定"],
                    pane: pane
                )
                if subTab == 0 {
                    if let m = vm.permissions {
                        HStack {
                            Label(m.accountActions ? "可启停与续期" : "只读", systemImage: m.accountActions ? "checkmark.shield" : "lock.shield")
                            Spacer()
                            Text(m.recovery ? "服务端续期已开启" : "服务端续期未开启")
                        }
                        .font(.caption).foregroundStyle(.secondary)
                    }
                    accountFilters
                }
            } detail: { pane in
                if subTab == 0 {
                    accountResults(pane)
                } else {
                    if vm.canAuthorize {
                        oauthProvidersView(pane)
                    } else {
                        ContentUnavailableView("当前连接未开放授权", systemImage: "lock.shield",
                            description: Text("离线示例只供查看。配套服务器需由管理员启用官方 OAuth 授权。"))
                    }
                }
            }
            .background(PoolPalette.canvasBackground(scheme))
            .navigationTitle("账号与凭证")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                PoolMenuToolbar()
            }
            .refreshable {
                await vm.refresh(fresh: true)
            }
            .confirmationDialog(
                "确认删除凭证？",
                isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
                titleVisibility: .visible
            ) {
                if let target = deleteTarget {
                    Button("删除 \(target.name)", role: .destructive) {
                        Task { await vm.deleteAccount(target) }
                        deleteTarget = nil
                    }
                }
                Button("取消", role: .cancel) { deleteTarget = nil }
            } message: {
                Text("将从服务器移除该账号的 OAuth 凭据文件。")
            }
        }
    }

    @ViewBuilder
    private var accountFilters: some View {
        VStack(spacing: 8) {
            // Search + Sort + Density Toggle Toolbar
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.caption).foregroundStyle(.secondary)
                    TextField("搜索 \(allAccounts.count) 个账号...", text: $searchText)
                        .font(.caption)
                        .textInputAutocapitalization(.never)
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill").font(.caption).foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("清除搜索")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(PoolPalette.cardBackground(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(PoolPalette.cardBorder(scheme), lineWidth: 0.75))

                // Sort Menu
                Menu {
                    Button { sortMode = 0 } label: { Label("默认（状态+额度）", systemImage: sortMode == 0 ? "checkmark" : "arrow.up.arrow.down") }
                    Button { sortMode = 1 } label: { Label("5h 额度高 → 低", systemImage: sortMode == 1 ? "checkmark" : "bolt") }
                    Button { sortMode = 2 } label: { Label("周额度高 → 低", systemImage: sortMode == 2 ? "checkmark" : "calendar") }
                    Button { sortMode = 3 } label: { Label("即将到期优先", systemImage: sortMode == 3 ? "checkmark" : "clock") }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(sortMode == 0 ? .secondary : PoolPalette.greenText)
                        .frame(width: 34, height: 34)
                        .background(PoolPalette.cardBackground(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(PoolPalette.cardBorder(scheme), lineWidth: 0.75))
                }
                .accessibilityLabel("账号排序")

                // Compact List vs Card View Toggle
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        isCompactMode.toggle()
                        UserDefaults.standard.set(isCompactMode, forKey: "poolmonitor.accounts.compactMode")
                    }
                } label: {
                    Image(systemName: isCompactMode ? "list.bullet" : "rectangle.grid.1x2")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(PoolPalette.greenText)
                        .frame(width: 34, height: 34)
                        .background(PoolPalette.greenStart.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(PoolPalette.greenStart.opacity(0.28), lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isCompactMode ? "切换为卡片" : "切换为列表")
            }

            // Status & Provider Filter Chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    let healthyCnt = allAccounts.filter { $0.healthy && !$0.disabled }.count
                    let issueCnt = allAccounts.count - healthyCnt
                    filterPill(0, "全部 \(allAccounts.count)")
                    filterPill(1, "健康 \(healthyCnt)")
                    filterPill(2, "异常/停用 \(issueCnt)")

                    if availableProviders.count > 1 {
                        Divider().frame(height: 14).padding(.horizontal, 2)
                        providerChip("all", "全平台")
                        ForEach(availableProviders, id: \.self) { prov in
                            providerChip(prov, OAuthProviderSpec.spec(for: prov).name.replacingOccurrences(of: " OAuth", with: ""))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func accountResults(_ pane: PoolPane) -> some View {
        let filteredAccounts = self.filteredAccounts
        if filteredAccounts.isEmpty {
            ContentUnavailableView(
                allAccounts.isEmpty ? "暂无账号" : "没有匹配的凭证",
                systemImage: "person.badge.plus",
                description: Text(allAccounts.isEmpty
                    ? (vm.canAuthorize ? "请在「OAuth 与绑定」中选择服务商进行授权" : "请检查上游账号和服务端权限")
                    : "试试调整搜索词或筛选条件")
            )
            .padding(.top, 28)
        } else if filterIndex == 0 && searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // Smart 3-Section Grouping: Healthy Active -> Degraded Attention -> Collapsible Disabled
            let healthyList = filteredAccounts.filter { $0.healthy && !$0.disabled }
            let degradedList = filteredAccounts.filter { !$0.healthy && !$0.disabled }
            let disabledList = filteredAccounts.filter { $0.disabled }

            if !healthyList.isEmpty {
                accountGroupSection(
                    title: "健康运行中",
                    count: healthyList.count,
                    accent: PoolPalette.greenStart,
                    accounts: healthyList, pane: pane
                )
            }

            if !degradedList.isEmpty {
                accountGroupSection(
                    title: "异常待恢复",
                    count: degradedList.count,
                    accent: PoolPalette.amber,
                    accounts: degradedList, pane: pane,
                    trailingButton: nil
                )
            }

            if !disabledList.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) { showDisabledSection.toggle() }
                    } label: {
                        HStack(spacing: 6) {
                            Circle().fill(Color.gray.opacity(0.6)).frame(width: 7, height: 7)
                            Text("已停用账号 (\(disabledList.count))")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(showDisabledSection ? "收起" : "展开查看")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Image(systemName: showDisabledSection ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(PoolPalette.cardBackground(scheme), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(PoolPalette.cardBorder(scheme), lineWidth: 0.7))
                    }
                    .buttonStyle(.plain)

                    if showDisabledSection || healthyList.isEmpty {
                        renderAccountsCollection(disabledList, pane: pane)
                    }
                }
            }
        } else {
            renderAccountsCollection(filteredAccounts, pane: pane)
        }
    }

    @ViewBuilder
    private func accountGroupSection(
        title: String,
        count: Int,
        accent: Color,
        accounts: [SubAccount],
        pane: PoolPane,
        trailingButton: (String, () -> Void)? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Circle().fill(accent).frame(width: 7, height: 7)
                Text("\(title) (\(count))")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                if let (label, action) = trailingButton {
                    Button(action: action) {
                        Text(label)
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(PoolPalette.amber)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(PoolPalette.amber.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)

            renderAccountsCollection(accounts, pane: pane)
        }
    }

    @ViewBuilder
    private func renderAccountsCollection(_ accounts: [SubAccount], pane: PoolPane) -> some View {
        // Evaluate the resulting column width, including the inter-column gap.
        let rowWidth = pane.isWide ? (pane.contentWidth - 10) / 2 : pane.contentWidth
        if isCompactMode {
            if pane.isWide {
                let cols = [GridItem(.flexible(), spacing: 10, alignment: .top), GridItem(.flexible(), spacing: 10, alignment: .top)]
                LazyVGrid(columns: cols, spacing: 8) {
                    ForEach(accounts) { acct in
                        CompactAccountRow(
                            canChange: vm.canChangeAccount, fullProxy: vm.permissions == nil && !vm.isDemo,
                            account: acct,
                            standaloneCard: true,
                            compactWidth: rowWidth < 330 || pane.largeText,
                            onInspect: { vm.inspectedAccount = acct },
                            onToggle: { isOn in Task { await vm.toggleAccount(acct, disabled: !isOn) } },
                            onRefresh: { Task { await vm.refreshAccount(acct) } },
                            onResetCooldown: { Task { await vm.resetCooldown(acct) } },
                            onDelete: { deleteTarget = acct }
                        )
                    }
                }
            } else {
                // Sleek unified Apple Settings-style grouped Bento card with crisp hairline dividers
                VStack(spacing: 0) {
                    ForEach(Array(accounts.enumerated()), id: \.element.id) { idx, acct in
                        CompactAccountRow(
                            canChange: vm.canChangeAccount, fullProxy: vm.permissions == nil && !vm.isDemo,
                            account: acct,
                            standaloneCard: false,
                            compactWidth: rowWidth < 330 || pane.largeText,
                            onInspect: { vm.inspectedAccount = acct },
                            onToggle: { isOn in Task { await vm.toggleAccount(acct, disabled: !isOn) } },
                            onRefresh: { Task { await vm.refreshAccount(acct) } },
                            onResetCooldown: { Task { await vm.resetCooldown(acct) } },
                            onDelete: { deleteTarget = acct }
                        )
                        if idx < accounts.count - 1 {
                            Divider().padding(.leading, 48)
                        }
                    }
                }
                .background(PoolPalette.cardBackground(scheme), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(PoolPalette.cardBorder(scheme), lineWidth: 0.75))
            }
        } else {
            let cols = pane.isWide
                ? [GridItem(.flexible(), spacing: 12, alignment: .top), GridItem(.flexible(), spacing: 12, alignment: .top)]
                : [GridItem(.flexible())]
            LazyVGrid(columns: cols, spacing: 10) {
                ForEach(accounts) { acct in
                    CredentialCard(
                        canChange: vm.canChangeAccount, fullProxy: vm.permissions == nil && !vm.isDemo,
                        account: acct,
                        stackMetadata: rowWidth < 435 || pane.largeText,
                        onInspect: { vm.inspectedAccount = acct },
                        onToggle: { isOn in Task { await vm.toggleAccount(acct, disabled: !isOn) } },
                        onRefresh: { Task { await vm.refreshAccount(acct) } },
                        onResetCooldown: { Task { await vm.resetCooldown(acct) } },
                        onDelete: { deleteTarget = acct }
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func providerChip(_ id: String, _ title: String) -> some View {
        let selected = providerFilter == id
        Button {
            withAnimation(.easeInOut(duration: 0.15)) { providerFilter = id }
        } label: {
            Text(title)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(selected ? PoolPalette.blue : PoolPalette.cardBackground(scheme)))
                .overlay(Capsule().strokeBorder(selected ? Color.clear : PoolPalette.cardBorder(scheme), lineWidth: 0.75))
                .foregroundStyle(selected ? .white : .secondary)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func filterPill(_ idx: Int, _ title: String) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) { filterIndex = idx }
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(filterIndex == idx ? PoolPalette.greenStart : PoolPalette.cardBackground(scheme)))
                .overlay(Capsule().strokeBorder(filterIndex == idx ? Color.clear : PoolPalette.cardBorder(scheme), lineWidth: 0.8))
                .foregroundStyle(filterIndex == idx ? .white : .secondary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tab 1: Multi-Provider OAuth Cards

    @ViewBuilder
    private func oauthProvidersView(_ pane: PoolPane) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle.fill").foregroundStyle(PoolPalette.blue).font(.subheadline)
            VStack(alignment: .leading, spacing: 2) {
                Text("通过服务商的官方页面授权").font(.caption.weight(.semibold))
                Text("只为本人或获授权的账号操作。可用平台与回调流程取决于管理服务的版本。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .background(PoolPalette.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(PoolPalette.blue.opacity(0.22), lineWidth: 0.8))

        let cols = pane.isWide
            ? [GridItem(.flexible(), spacing: 14, alignment: .top), GridItem(.flexible(), spacing: 14, alignment: .top)]
            : [GridItem(.flexible())]

        LazyVGrid(columns: cols, spacing: 14) {
            ForEach(OAuthProviderSpec.all) { spec in
                let matched = allAccounts.filter { acct in
                    let p = acct.provider.lowercased()
                    return p == spec.id || (spec.id == "claude" && p == "anthropic")
                }
                OAuthProviderCard(spec: spec, accounts: matched) {
                    vm.oauthTarget = spec
                }
            }
        }
    }
}

// MARK: - Sleek High-Density Account Row (Designed for 10~100+ Accounts)

private struct CompactAccountRow: View {
    let canChange: Bool
    let fullProxy: Bool
    @Environment(\.colorScheme) private var scheme
    let account: SubAccount
    let standaloneCard: Bool
    let compactWidth: Bool
    let onInspect: () -> Void
    let onToggle: (Bool) -> Void
    let onRefresh: () -> Void
    let onResetCooldown: () -> Void
    let onDelete: () -> Void

    private var statusColor: Color {
        if account.disabled { return .gray }
        return account.healthy ? PoolPalette.greenStart : PoolPalette.rose
    }

    private var h5Percent: Int? {
        account.session?.remainingPercent ?? account.quotaGroups?.first?.windows.first?.remainingPercent
    }

    private var weeklyPercent: Int? {
        if let w = account.weekly?.remainingPercent { return w }
        if let ws = account.quotaGroups?.first?.windows, ws.count > 1 { return ws[1].remainingPercent }
        return nil
    }

    private var rowContent: some View {
        let spacing: CGFloat = compactWidth ? 7 : 10
        let identity = compactWidth
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
            : AnyLayout(HStackLayout(spacing: 5))
        let controls = compactWidth
            ? AnyLayout(VStackLayout(spacing: 3))
            : AnyLayout(HStackLayout(spacing: 10))
        return HStack(spacing: spacing) {
            // Left: Provider Icon + Live Corner Health Dot
            Button(action: onInspect) {
                HStack(spacing: spacing) {
                    ZStack(alignment: .bottomTrailing) {
                        ProviderIconBadge(provider: account.provider, size: 32)
                            .opacity(account.disabled ? 0.5 : 1.0)
                        Circle()
                            .fill(statusColor)
                            .frame(width: 9, height: 9)
                            .overlay(Circle().stroke(PoolPalette.cardBackground(scheme), lineWidth: 1.5))
                            .offset(x: 2, y: 2)
                    }

                    // Center: Identity + Dual Ultra-Clean Micro Quota Bars
                    VStack(alignment: .leading, spacing: 4) {
                        identity {
                            Text(account.name)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(account.disabled ? .secondary : .primary)
                                .lineLimit(1)
                                .truncationMode(.middle)

                            HStack(spacing: 5) {
                                Text(account.plan.uppercased())
                                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 1)
                                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 4))

                                if let sub = PoolFormat.subscriptionRemaining(until: account.subscriptionUntil) {
                                    Text(sub.short)
                                        .font(.system(size: 9, weight: .semibold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(sub.tint)
                                        .lineLimit(1)
                                }
                            }
                            .lineLimit(1)
                        }

                        if let h5 = h5Percent {
                            HStack(spacing: 8) {
                                HStack(spacing: 4) {
                                    Text("5h")
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(.secondary)
                                    CompactGreenBar(percent: h5, height: 5, tint: h5 <= 15 ? PoolPalette.rose : (h5 <= 35 ? PoolPalette.amber : nil))
                                        .frame(maxWidth: 58)
                                    Text("\(h5)%")
                                        .font(.system(size: 10, weight: .bold, design: .rounded).monospacedDigit())
                                        .foregroundStyle(h5 <= 15 ? PoolPalette.rose : PoolPalette.greenText)
                                        .fixedSize(horizontal: true, vertical: false)
                                }

                                if let wk = weeklyPercent {
                                    HStack(spacing: 4) {
                                        Text("周")
                                            .font(.system(size: 9.5, weight: .medium))
                                            .foregroundStyle(.secondary)
                                        CompactGreenBar(percent: wk, height: 5, tint: Color(red: 0.08, green: 0.68, blue: 0.80))
                                            .frame(maxWidth: 58)
                                        Text("\(wk)%")
                                            .font(.system(size: 10, weight: .bold, design: .rounded).monospacedDigit())
                                            .foregroundStyle(.secondary)
                                            .fixedSize(horizontal: true, vertical: false)
                                    }
                                }
                            }
                        } else if let err = account.error, !account.disabled {
                            Text(err)
                                .font(.system(size: 10))
                                .foregroundStyle(PoolPalette.rose)
                                .lineLimit(1)
                        } else {
                            Text(account.email)
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            controls {
                Toggle("启用账号", isOn: Binding(get: { !account.disabled }, set: { onToggle($0) }))
                    .disabled(!canChange)
                    .labelsHidden()
                    .tint(PoolPalette.greenStart)
                    .scaleEffect(0.76)
                    .frame(width: 38)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, compactWidth ? 9 : 12)
        .padding(.vertical, 9)
        .contextMenu {
            Button(action: onInspect) {
                Label("详情、模型与参数", systemImage: "info.circle")
            }
            Button(action: onRefresh) {
                Label("刷新令牌", systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(!canChange || account.canRefresh == false)
            Button(action: onResetCooldown) {
                Label("清除冷却", systemImage: "snowflake")
            }
            .disabled(!fullProxy)
            Divider()
            Button(role: .destructive, action: onDelete) {
                Label("删除凭证", systemImage: "trash")
            }
            .disabled(!fullProxy)
        }
    }

    var body: some View {
        if standaloneCard {
            rowContent
                .background(PoolPalette.cardBackground(scheme), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(PoolPalette.cardBorder(scheme), lineWidth: 0.75))
        } else {
            rowContent
        }
    }
}

// MARK: - Rich Credential Bento Card (Multi-Group Quota + Traffic Sparkline + Tap to Inspect)

private struct CredentialCard: View {
    let canChange: Bool
    let fullProxy: Bool
    @Environment(\.colorScheme) private var scheme
    let account: SubAccount
    let stackMetadata: Bool
    let onInspect: () -> Void
    let onToggle: (Bool) -> Void
    let onRefresh: () -> Void
    let onResetCooldown: () -> Void
    let onDelete: () -> Void

    private var statusColor: Color {
        if account.disabled { return .gray }
        return account.healthy ? PoolPalette.greenStart : PoolPalette.rose
    }

    private var statusText: String {
        if account.disabled { return "已停用" }
        return account.healthy ? "健康" : "失效"
    }

    var body: some View {
        let metadata = stackMetadata
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
            : AnyLayout(HStackLayout(spacing: 5))
        let controls = stackMetadata
            ? AnyLayout(VStackLayout(spacing: 6))
            : AnyLayout(HStackLayout(spacing: 10))
        VStack(alignment: .leading, spacing: 11) {
            // Top Row (tappable to open inspector)
            HStack(spacing: 10) {
                Button(action: onInspect) {
                    HStack(spacing: 10) {
                        ProviderIconBadge(provider: account.provider, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            metadata {
                                Text(account.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                HStack(spacing: 5) {
                                    Text(account.plan.uppercased())
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 4))
                                    if let prio = account.priority, prio != 0 {
                                        Text("P\(prio)")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(PoolPalette.indigo)
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 1.5)
                                            .background(PoolPalette.indigo.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                                    }
                                }
                                .lineLimit(1)
                            }
                            metadata {
                                Text(account.email)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                if let sub = PoolFormat.subscriptionRemaining(until: account.subscriptionUntil) {
                                    HStack(spacing: 3) {
                                        Image(systemName: "calendar.badge.clock")
                                            .font(.system(size: 9))
                                        Text("\(sub.short)\(PoolFormat.subscriptionDate(until: account.subscriptionUntil).map { " · \($0)" } ?? "")")
                                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                    }
                                    .foregroundStyle(sub.tint)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(sub.tint.opacity(0.12), in: Capsule())
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                }
                            }
                        }
                    }
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)

                controls {
                    Text(statusText)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(statusColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(statusColor.opacity(0.14), in: Capsule())

                    Toggle("启用账号", isOn: Binding(get: { !account.disabled }, set: { onToggle($0) }))
                        .disabled(!canChange)
                        .labelsHidden()
                        .tint(PoolPalette.greenStart)
                }
            }

            // Multi-group quota preview (Codex / Antigravity / Claude)
            if let groups = account.quotaGroups, !groups.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(groups) { g in
                        if groups.count > 1 {
                            Text(g.groupName)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        HStack(spacing: 10) {
                            ForEach(g.windows.prefix(2)) { w in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(w.label).font(.caption2).foregroundStyle(.secondary)
                                        Spacer()
                                        Text("\(w.remainingPercent)%")
                                            .font(.caption2.weight(.bold).monospacedDigit())
                                            .foregroundStyle(w.remainingPercent > 0 ? PoolPalette.greenText : .secondary)
                                    }
                                    CompactGreenBar(percent: w.remainingPercent, height: 5)
                                }
                            }
                        }
                    }
                }
            } else if let err = account.error, !account.disabled {
                Text("状态异常：\(err)")
                    .font(.caption2)
                    .foregroundStyle(PoolPalette.rose)
            }

            // Telemetry Strip: Renewal State + Success/Fail + 20-bucket Sparkline
            if let recent = account.recentRequests, !recent.isEmpty {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(PoolFormat.renewalLabel(account.renewalState))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle((account.renewalVerified ?? false) ? PoolPalette.greenText : .secondary)
                        Text("成功 \(account.successCount ?? 0) · 失败 \(account.failedCount ?? 0)")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 8)
                    MiniTrafficSparkline(buckets: recent, height: 18)
                        .frame(maxWidth: 130)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .onTapGesture(perform: onInspect)
            }

            Divider()

            HStack(spacing: 8) {
                Button(action: onInspect) {
                    Label("详情与模型", systemImage: "info.circle")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(PoolPalette.blue)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(PoolPalette.blue.opacity(0.11), in: Capsule())
                }
                .buttonStyle(.plain)

                Button(action: onRefresh) {
                    Label("刷新", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(PoolPalette.subtleSurface(scheme), in: Capsule())
                }
                .disabled(!canChange || account.canRefresh == false)
                .buttonStyle(.plain)

                Button(action: onResetCooldown) {
                    Label("清冷却", systemImage: "snowflake")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(PoolPalette.subtleSurface(scheme), in: Capsule())
                }
                .disabled(!fullProxy)
                .buttonStyle(.plain)

                Spacer()

                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(PoolPalette.rose)
                        .padding(6)
                        .background(PoolPalette.rose.opacity(0.10), in: Circle())
                }
                .disabled(!fullProxy)
                .buttonStyle(.plain)
            }
        }
        .cpaCard(padding: 14, cornerRadius: 15)
    }
}

// MARK: - Deep Credential Detail Inspector Sheet

struct CredentialDetailSheet: View {
    @ObservedObject var vm: PoolViewModel
    let account: SubAccount
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var reauthorize: OAuthProviderSpec?
    @State private var detail: AccountDetailPayload?
    @State private var loadingDetail = true
    @State private var editPriority: Int = 0
    @State private var editPrefix: String = ""
    @State private var editProxy: String = ""
    @State private var savingFields = false

    private var liveAccount: SubAccount {
        vm.summary?.accounts.first(where: { $0.id == account.id }) ?? account
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    // Header Identity Card
                    HStack(spacing: 12) {
                        ProviderIconBadge(provider: liveAccount.provider, size: 46)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(liveAccount.name).font(.headline)
                            Text(liveAccount.email).font(.caption).foregroundStyle(.secondary)
                            HStack(spacing: 6) {
                                pillBadge(liveAccount.disabled ? "已停用" : (liveAccount.healthy ? "健康" : "异常"),
                                          color: liveAccount.disabled ? .gray : (liveAccount.healthy ? PoolPalette.greenStart : PoolPalette.rose))
                                pillBadge(liveAccount.plan.uppercased(), color: PoolPalette.blue)
                                pillBadge(PoolFormat.renewalLabel(liveAccount.renewalState), color: PoolPalette.indigo)
                            }
                        }
                        Spacer()
                    }
                    .cpaCard()

                    // Subscription Remaining Card (when available)
                    if let sub = PoolFormat.subscriptionRemaining(until: liveAccount.subscriptionUntil) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label("订阅有效期", systemImage: "calendar.badge.clock")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(sub.detail)
                                    .font(.caption.weight(.bold).monospacedDigit())
                                    .foregroundStyle(sub.tint)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(sub.tint.opacity(0.13), in: Capsule())
                            }
                            if let pct = PoolFormat.subscriptionProgress(start: liveAccount.subscriptionStart, until: liveAccount.subscriptionUntil) {
                                CompactGreenBar(percent: pct, height: 6, tint: sub.tint)
                            }
                            HStack {
                                if let sDate = PoolFormat.subscriptionDate(until: liveAccount.subscriptionStart, includeTime: false) {
                                    Text("开始 \(sDate)").font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let eDate = PoolFormat.subscriptionDate(until: liveAccount.subscriptionUntil, includeTime: true) {
                                    Text("到期 \(eDate)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .cpaCard()
                    }

                    // Live Quota Groups (probed fresh even if paused!)
                    let groups = (detail?.quotaGroups.isEmpty == false ? detail?.quotaGroups : liveAccount.quotaGroups) ?? []
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("实时额度详情", systemImage: "gauge.with.dots.needle.67percent")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            if loadingDetail { ProgressView().scaleEffect(0.8) }
                        }

                        if groups.isEmpty {
                            Text(detail?.quotaError ?? (loadingDetail ? "正在探测该账号实时额度..." : "该平台暂未返回实时额度窗口"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(groups) { g in
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(g.groupName).font(.caption.weight(.bold))
                                    if !g.description.isEmpty {
                                        Text(g.description).font(.caption2).foregroundStyle(.secondary)
                                    }
                                    ForEach(g.windows) { w in
                                        VStack(alignment: .leading, spacing: 5) {
                                            HStack {
                                                Text(w.label).font(.caption.weight(.medium))
                                                if let pace = PoolFormat.paceBadge(remaining: w.remainingPercent, paceRemaining: w.paceRemainingPercent) {
                                                    Text(pace.text)
                                                        .font(.system(size: 9.5, weight: .semibold))
                                                        .foregroundStyle(pace.tint)
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(pace.tint.opacity(0.12), in: Capsule())
                                                }
                                                Spacer()
                                                if let clk = PoolFormat.resetClock(resetAt: w.resetAt) {
                                                    Text(clk).font(.caption2.monospacedDigit()).foregroundStyle(.tertiary)
                                                }
                                                Text("\(w.remainingPercent)%")
                                                    .font(.caption.weight(.bold).monospacedDigit())
                                                    .foregroundStyle(PoolPalette.greenText)
                                            }
                                            GreenControlBar(
                                                remainingPercent: w.remainingPercent,
                                                paceRemainingPercent: w.paceRemainingPercent,
                                                leftText: "已用 \(w.usedPercent)%",
                                                rightPill: PoolFormat.resetCountdown(resetAt: w.resetAt),
                                                height: 28
                                            )
                                        }
                                    }
                                }
                                .padding(11)
                                .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            }
                        }
                    }
                    .cpaCard()

                    // Recent 20-bucket Activity Histogram
                    if let buckets = liveAccount.recentRequests, !buckets.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("近 3 小时调度活跃度", systemImage: "chart.bar.fill")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text("成功 \(liveAccount.successCount ?? 0) · 失败 \(liveAccount.failedCount ?? 0)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Chart(buckets) { b in
                                BarMark(x: .value("时段", b.time), y: .value("成功", b.success))
                                    .foregroundStyle(PoolPalette.greenStart)
                                    .cornerRadius(2)
                                if b.failed > 0 {
                                    BarMark(x: .value("时段", b.time), y: .value("失败", b.failed))
                                        .foregroundStyle(PoolPalette.rose)
                                        .cornerRadius(2)
                                }
                            }
                            .chartXAxis(.hidden)
                            .frame(height: 95)
                        }
                        .cpaCard()
                    }

                    // Supported Models for THIS Account
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("该账号可调度模型", systemImage: "cpu")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("\(detail?.models.count ?? 0) 个")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        if loadingDetail {
                            ProgressView("正在拉取模型列表...").font(.caption)
                        } else if let models = detail?.models, !models.isEmpty {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], spacing: 8) {
                                ForEach(models, id: \.self) { m in
                                    Button {
                                        vm.copy(m, label: "模型 \(m)")
                                    } label: {
                                        Text(m)
                                            .font(.system(size: 11, design: .monospaced))
                                            .lineLimit(1)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 6)
                                            .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 8))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        } else {
                            Text(liveAccount.disabled ? "账号当前已停用，启用后即可调度模型" : "暂无返回模型列表")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .cpaCard()

                    if vm.permissions == nil && !vm.isDemo {
                        // Editable Attributes (Priority / Prefix / Proxy)
                        VStack(alignment: .leading, spacing: 12) {
                            Label("调度参数设置", systemImage: "slider.horizontal.3")
                                .font(.subheadline.weight(.semibold))

                            Stepper("路由优先级：\(editPriority)", value: $editPriority, in: -100...100)
                                .font(.subheadline)

                            VStack(alignment: .leading, spacing: 4) {
                                Text("模型前缀 (Prefix)").font(.caption2).foregroundStyle(.secondary)
                                TextField("可选，如 team-a/", text: $editPrefix)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .font(.system(.footnote, design: .monospaced))
                                    .padding(9)
                                    .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 9))
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("专属出站代理 (Proxy URL)").font(.caption2).foregroundStyle(.secondary)
                                TextField("可选，如 socks5://127.0.0.1:7890", text: $editProxy)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .font(.system(.footnote, design: .monospaced))
                                    .padding(9)
                                    .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 9))
                            }

                            Button {
                                Task {
                                    savingFields = true
                                    _ = await vm.updateAccountFields(
                                        id: liveAccount.id,
                                        priority: editPriority,
                                        prefix: editPrefix.trimmingCharacters(in: .whitespacesAndNewlines),
                                        proxyUrl: editProxy.trimmingCharacters(in: .whitespacesAndNewlines)
                                    )
                                    savingFields = false
                                }
                            } label: {
                                HStack {
                                    if savingFields { ProgressView().tint(.white) }
                                    Text("保存调度参数").font(.subheadline.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(PoolPalette.greenSolidGradient, in: RoundedRectangle(cornerRadius: 10))
                                .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                            .disabled(savingFields)
                        }
                        .cpaCard()
                    }

                    // Full Technical Metadata
                    VStack(alignment: .leading, spacing: 8) {
                        Label("凭证元数据", systemImage: "doc.text.magnifyingglass")
                            .font(.subheadline.weight(.semibold))
                        metaRow(vm.permissions == nil ? "文件名" : "账号标识", liveAccount.id)
                        if let idx = liveAccount.authIndex, !idx.isEmpty { metaRow("Auth Index", idx) }
                        if let pid = liveAccount.projectId, !pid.isEmpty { metaRow("Project ID", pid) }
                        metaRow("令牌到期", PoolFormat.isoShort(liveAccount.accessTokenExpiresAt))
                        metaRow("上次刷新", PoolFormat.isoShort(liveAccount.lastRefresh))
                        metaRow("创建时间", PoolFormat.isoShort(liveAccount.createdAt))
                        if let cds = liveAccount.cooldowns, !cds.isEmpty {
                            Divider()
                            Text("活跃冷却 (\(cds.count))").font(.caption.weight(.semibold)).foregroundStyle(PoolPalette.amber)
                            ForEach(cds) { cd in
                                metaRow(cd.model, "\(cd.until) \(cd.reason)")
                            }
                        }
                    }
                    .cpaCard()

                    if vm.canAuthorize, liveAccount.canAuthorize != false,
                       let provider = OAuthProviderSpec.all.first(where: { $0.id == liveAccount.provider.lowercased() }) {
                        Button {
                            reauthorize = provider
                        } label: {
                            Label("通过官网重新授权", systemImage: "safari")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        Text(vm.permissions == nil
                            ? "请在官方页面选择同一账号。是否覆盖已有记录由当前代理决定。"
                            : "请登录同一账号。服务端将校验所选授权目标。")
                            .font(.caption).foregroundStyle(.secondary)
                    }

                    // Action Buttons Row
                    HStack(spacing: 10) {
                        Button {
                            Task { await vm.toggleAccount(liveAccount, disabled: !liveAccount.disabled) }
                        } label: {
                            Label(liveAccount.disabled ? "启用账号" : "停用账号", systemImage: liveAccount.disabled ? "play.fill" : "pause.fill")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .disabled(!vm.canChangeAccount)

                        Button {
                            Task { await vm.refreshAccount(liveAccount) }
                        } label: {
                            Label("刷新令牌", systemImage: "arrow.triangle.2.circlepath")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .disabled(!vm.canChangeAccount || liveAccount.canRefresh == false)

                        Button {
                            Task { await vm.resetCooldown(liveAccount) }
                        } label: {
                            Label("重置冷却", systemImage: "snowflake")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .disabled(vm.permissions != nil || vm.isDemo)
                    }
                }
                .padding(16)
            }
            .background(PoolPalette.canvasBackground(scheme))
            .sheet(item: $reauthorize) { provider in
                OAuthFlowSheet(vm: vm, spec: provider, targetID: vm.permissions == nil ? nil : liveAccount.id)
            }
            .navigationTitle("账号详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Label("完成", systemImage: "checkmark") }
                }
            }
            .task {
                editPriority = liveAccount.priority ?? 0
                editPrefix = liveAccount.prefix ?? ""
                editProxy = liveAccount.proxyUrl ?? ""
                loadingDetail = true
                detail = try? await PoolAPI.shared.fetchAccountDetail(id: liveAccount.id)
                loadingDetail = false
            }
        }
    }

    @ViewBuilder
    private func pillBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(color.opacity(0.13), in: Capsule())
    }

    @ViewBuilder
    private func metaRow(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top) {
            Text(k).font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(v)
                .font(.caption.monospaced())
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}

// MARK: - EasyCLIProxyAPI Style OAuth Provider Card

private struct OAuthProviderCard: View {
    @Environment(\.colorScheme) private var scheme
    let spec: OAuthProviderSpec
    let accounts: [SubAccount]
    let onAdd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ProviderIconBadge(provider: spec.id, size: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(spec.name).font(.subheadline.weight(.bold))
                    if accounts.isEmpty {
                        Text(spec.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    } else {
                        Label("已有 \(accounts.count) 个账号", systemImage: "person.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(PoolPalette.greenText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2.5)
                            .background(PoolPalette.greenStart.opacity(0.12), in: Capsule())
                    }
                }
                Spacer()
            }

            if !accounts.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(accounts.prefix(4)) { acct in
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(acct.disabled ? .gray : (acct.healthy ? PoolPalette.greenStart : PoolPalette.rose))
                                    .frame(width: 5, height: 5)
                                Text(acct.email).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(PoolPalette.subtleSurface(scheme), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                    }
                }
            }

            Button(action: onAdd) {
                HStack(spacing: 6) {
                    Image(systemName: "plus").font(.caption.weight(.bold))
                    Text("添加账号").font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(scheme == .dark ? Color.white : Color(red: 0.11, green: 0.12, blue: 0.14)))
                .foregroundStyle(scheme == .dark ? .black : .white)
            }
            .buttonStyle(.plain)
        }
        .cpaCard(padding: 15, cornerRadius: 16)
    }
}

// MARK: - OAuth authorization

struct OAuthFlowSheet: View {
    @ObservedObject var vm: PoolViewModel
    let spec: OAuthProviderSpec
    var targetID: String? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var authURL: String?
    @State private var userCode: String?
    @State private var busy = false
    @State private var localError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        ProviderIconBadge(provider: spec.id, size: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(spec.name).font(.headline)
                            Text(spec.subtitle).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

                if let err = localError {
                    Section { Text(err).font(.footnote).foregroundStyle(PoolPalette.rose) }
                }

                Section("1. 获取并打开授权链接") {
                    Button { Task { await requestURL() } } label: {
                        HStack {
                            Image(systemName: "safari.fill").foregroundStyle(PoolPalette.greenStart)
                            Text("打开 Safari 登录授权").font(.body.weight(.medium))
                            Spacer()
                            if busy { ProgressView() }
                        }
                    }
                    .disabled(busy)

                    if let code = userCode, !code.isEmpty {
                        HStack {
                            Text("设备验证码").foregroundStyle(.secondary)
                            Spacer()
                            Text(code).font(.system(.headline, design: .monospaced)).foregroundStyle(PoolPalette.blue)
                            Button { vm.copy(code, label: "设备验证码") } label: { Image(systemName: "doc.on.doc") }
                        }
                    }
                    if let urlStr = authURL {
                        Button("复制授权链接") { vm.copy(urlStr, label: "授权链接") }.font(.caption)
                    }
                }

                Section {
                    SecureField("粘贴官方授权回调地址", text: $vm.draftOAuthCallbackURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    HStack {
                        Button("从剪贴板粘贴") {
                            if let s = UIPasteboard.general.string { vm.draftOAuthCallbackURL = s }
                        }
                        Spacer()
                        Button("提交绑定") { Task { await submitCallback() } }
                            .buttonStyle(.borderedProminent)
                            .tint(PoolPalette.greenStart)
                            .disabled(busy || vm.draftOAuthCallbackURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } header: {
                    Text("2. 粘贴回调地址完成绑定")
                } footer: {
                    Text("在 Safari 登录后浏览器跳转到 localhost 页面（显示无法打开属正常），复制完整地址栏链接粘回此处即可。")
                }
            }
            .onDisappear { vm.draftOAuthCallbackURL = "" }
            .navigationTitle("绑定 \(spec.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Label("关闭", systemImage: "xmark") }
                }
            }
        }
    }

    private func requestURL() async {
        localError = nil; busy = true; defer { busy = false }
        do {
            let res = try await PoolAPI.shared.startOAuth(provider: spec.id, target: targetID)
            userCode = res.user_code
            if let urlStr = res.url, let u = URL(string: urlStr), u.scheme?.lowercased() == "https", u.host != nil, u.user == nil, u.password == nil {
                authURL = urlStr
                openURL(u)
            } else {
                localError = res.error ?? "未获取到授权链接"
            }
        } catch { localError = error.localizedDescription }
    }

    private func submitCallback() async {
        localError = nil; busy = true; defer { busy = false }
        do {
            let res = try await PoolAPI.shared.submitOAuthCallback(
                provider: spec.id,
                redirectURL: vm.draftOAuthCallbackURL.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            if let s = res.summary { vm.summary = s }
            vm.draftOAuthCallbackURL = ""
            vm.showToast(targetID == nil ? "\(spec.name) 账号已添加" : "已完成重新授权")
            dismiss()
        } catch { localError = error.localizedDescription }
    }
}
