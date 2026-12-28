import SwiftUI

enum AppRoute: Hashable {
    case claudeActive(
        sessionId: String,
        cwd: String,
        title: String,
        managed: Bool,
        externalStatus: String?,
        isBackground: Bool,
        initialPrompt: String?
    )
    case claudeHistory(sessionId: String, cwd: String?, title: String)
    case terminal(sessionId: String, title: String)
}

private enum SessionAlert: Identifiable {
    case error(String)

    var id: String {
        switch self {
        case .error(let message): return "error-\(message)"
        }
    }
}

private enum SessionFilter: String, CaseIterable, Identifiable {
    case all
    case active
    case idle
    case history

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "全部"
        case .active: return "活跃"
        case .idle: return "空闲"
        case .history: return "历史"
        }
    }
}

struct SessionListView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var attention: AttentionCenter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var selectedTab: MainTab
    @State private var path: [AppRoute] = []
    @State private var searchText = ""
    @State private var showSearch = false
    @FocusState private var searchFocused: Bool
    @State private var filter: SessionFilter = .all
    @State private var showAllIdle = false
    @State private var showAllHistory = false
    @State private var showAllAttention = false
    @State private var showNewClaude = false
    @State private var showMachineSheet = false
    @State private var alert: SessionAlert?
    @State private var openingSessionId: String?
    @State private var guidanceSession: ClaudeActiveSession?
    @State private var showOlderHistory = false
    @State private var olderHistorySessions: [ClaudeHistorySession] = []
    @State private var olderHistoryCursor: Double?
    @State private var olderHistoryCursorSessionId: String?
    @State private var olderHistoryHasMore = false
    @State private var olderHistoryLoading = false
    @State private var olderHistoryError: String?
    @State private var olderHistoryTask: Task<Void, Never>?
    @State private var olderHistoryGeneration = 0
    @StateObject private var historySearch = ClaudeHistorySearchController()

    private let defaultIdleLimit = 3
    private let defaultHistoryLimit = 3

    private var allProcessSessions: [ClaudeActiveSession] {
        model.sessionList?.claudeActive ?? []
    }

    private var workingSessions: [ClaudeActiveSession] {
        allProcessSessions
            .filter(\.isWorking)
            .sorted { lhs, rhs in
                if lhs.isWaiting != rhs.isWaiting { return lhs.isWaiting }
                let lhsActivity = lhs.activityTimestamp
                let rhsActivity = rhs.activityTimestamp
                if lhsActivity != rhsActivity { return lhsActivity > rhsActivity }
                return lhs.sessionId < rhs.sessionId
            }
    }

    private var idleSessions: [ClaudeActiveSession] {
        allProcessSessions.filter { !$0.isWorking }.sortedByRecentActivity()
    }

    private var attentionItems: [AttentionItem] {
        attention.orderedItems
    }

    private var showAttentionCard: Bool {
        filter == .all && trimmedQuery.isEmpty && !attentionItems.isEmpty
    }

    private var activeSessionIds: Set<String> {
        Set(allProcessSessions.map(\.sessionId))
    }

    private var historyMeta: ClaudeHistoryMeta? {
        model.sessionList?.claudeHistoryMeta
    }

    private var historyWindowDays: Int {
        historyMeta?.windowDays ?? ClaudeHistoryWindow.defaultDays
    }

    private var rawHistorySessions: [ClaudeHistorySession] {
        (model.sessionList?.claudeHistory ?? [])
            .filter { !activeSessionIds.contains($0.sessionId) }
            .sorted { $0.lastModified > $1.lastModified }
    }

    private var localHistorySplit: (
        recent: [ClaudeHistorySession],
        older: [ClaudeHistorySession]
    ) {
        ClaudeHistoryWindow.split(rawHistorySessions, windowDays: historyWindowDays)
    }

    private var recentHistorySessions: [ClaudeHistorySession] {
        historyMeta == nil ? localHistorySplit.recent : rawHistorySessions
    }

    private var displayedOlderSessions: [ClaudeHistorySession] {
        historyMeta == nil ? localHistorySplit.older : olderHistorySessions
    }

    private var historyHasOlder: Bool {
        if let meta = historyMeta { return meta.hasOlder || meta.olderCount ?? 0 > 0 }
        return !localHistorySplit.older.isEmpty
    }

    private var historyOlderCount: Int {
        if let meta = historyMeta {
            if let count = meta.olderCount { return count }
            return olderHistorySessions.count
        }
        return localHistorySplit.older.count
    }

    private var isHistorySearchActive: Bool {
        !searchQueryRaw.isEmpty
    }

    private var searchQueryRaw: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func matchesHistoryQuery(_ session: ClaudeHistorySession, _ query: String) -> Bool {
        session.title.lowercased().contains(query) || (session.cwd ?? "").lowercased().contains(query)
    }

    private var isHistorySearchOffline: Bool {
        model.state != .connected
    }

    private var isHistorySearchUnavailable: Bool {
        historySearch.isDegraded || isHistorySearchOffline
    }

    private func historyAnimation(_ animation: Animation) -> Animation {
        reduceMotion ? .easeOut(duration: 0.15) : animation
    }

    /// Search results across all history (server search) or local fallback/degraded 7-day match.
    private var displayedHistorySearchResults: [ClaudeHistorySession] {
        if historyMeta == nil {
            return rawHistorySessions.filter { matchesHistoryQuery($0, trimmedQuery) }
        }
        if isHistorySearchUnavailable {
            return recentHistorySessions.filter { matchesHistoryQuery($0, trimmedQuery) }
        }
        return historySearch.results
            .filter { !activeSessionIds.contains($0.sessionId) }
            .sorted { $0.lastModified > $1.lastModified }
    }

    private var historySearchCount: Int {
        if historyMeta == nil || isHistorySearchUnavailable {
            return displayedHistorySearchResults.count
        }
        if historySearch.isSettled(for: searchQueryRaw) {
            return historySearch.totalMatched ?? displayedHistorySearchResults.count
        }
        return displayedHistorySearchResults.count
    }

    private var historyOlderSegmentTitle: String {
        historyWindowDays > 0 ? "\(historyWindowDays) 天以前" : "更早会话"
    }

    private var historyBackToWindowLabel: String {
        historyWindowDays > 0 ? "回到最近 \(historyWindowDays) 天" : "收起更早会话"
    }

    private var historySectionAccessibilityLabel: String {
        if isHistorySearchActive {
            return "历史会话，全部历史匹配，共 \(displayedHistoryCount) 个"
        }
        let base = historyWindowDays > 0
            ? "历史会话，最近 \(historyWindowDays) 天，共 \(displayedHistoryCount) 个"
            : "历史会话，共 \(displayedHistoryCount) 个"
        guard canCollapseHistory else { return base }
        return base + (showAllHistory ? "，已展开，轻点收起" : "，已收起，轻点展开")
    }

    private var displayedHistoryCount: Int {
        if isHistorySearchActive {
            return historySearchCount
        }
        return recentHistorySessions.count
    }

    private var workingCountForFilter: Int {
        guard !trimmedQuery.isEmpty else { return workingSessions.count }
        return workingSessions.filter {
            $0.title.lowercased().contains(trimmedQuery) || $0.cwd.lowercased().contains(trimmedQuery)
        }.count
    }

    private var idleCountForFilter: Int {
        guard !trimmedQuery.isEmpty else { return idleSessions.count }
        return idleSessions.filter {
            $0.title.lowercased().contains(trimmedQuery) || $0.cwd.lowercased().contains(trimmedQuery)
        }.count
    }

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredWorkingSessions: [ClaudeActiveSession] {
        guard filter == .all || filter == .active else { return [] }
        guard !trimmedQuery.isEmpty else { return workingSessions }
        return workingSessions.filter {
            $0.title.lowercased().contains(trimmedQuery) || $0.cwd.lowercased().contains(trimmedQuery)
        }
    }

    private var filteredIdleSessions: [ClaudeActiveSession] {
        guard filter == .all || filter == .idle else { return [] }
        guard !trimmedQuery.isEmpty else { return idleSessions }
        return idleSessions.filter {
            $0.title.lowercased().contains(trimmedQuery) || $0.cwd.lowercased().contains(trimmedQuery)
        }
    }

    private var visibleIdleSessions: [ClaudeActiveSession] {
        if filter == .idle || !trimmedQuery.isEmpty || showAllIdle {
            return filteredIdleSessions
        }
        return Array(filteredIdleSessions.prefix(defaultIdleLimit))
    }

    private var shouldShowIdleExpandToggle: Bool {
        filter == .all && trimmedQuery.isEmpty && filteredIdleSessions.count > defaultIdleLimit
    }

    private var filteredHistorySessions: [ClaudeHistorySession] {
        guard filter == .all || filter == .history else { return [] }
        if isHistorySearchActive {
            return displayedHistorySearchResults
        }
        return visibleRecentHistorySessions
    }

    /// With the "全部" filter and no search, a long 7-day window collapses behind its section
    /// header; small windows (≤ 3 rows), the history filter and search show the full list directly.
    private var canCollapseHistory: Bool {
        filter == .all && trimmedQuery.isEmpty && recentHistorySessions.count > defaultHistoryLimit
    }

    private var isHistoryExpanded: Bool {
        !canCollapseHistory || showAllHistory
    }

    private var visibleRecentHistorySessions: [ClaudeHistorySession] {
        isHistoryExpanded ? recentHistorySessions : []
    }

    private var historySectionTitle: String {
        if isHistorySearchActive { return "历史会话 · 全部匹配" }
        if historyWindowDays > 0 { return "历史会话 · 最近 \(historyWindowDays) 天" }
        return "历史会话"
    }

    private var showActiveSection: Bool {
        filter == .all || filter == .active
    }

    private var showIdleSection: Bool {
        filter == .idle || (filter == .all && !filteredIdleSessions.isEmpty)
    }

    private var showHistorySection: Bool {
        filter == .all || filter == .history
    }

    private func filterCount(_ item: SessionFilter) -> Int {
        switch item {
        case .all: return workingCountForFilter + idleCountForFilter + historySearchCountForFilter
        case .active: return workingCountForFilter
        case .idle: return idleCountForFilter
        case .history: return historySearchCountForFilter
        }
    }

    private var historySearchCountForFilter: Int {
        isHistorySearchActive ? historySearchCount : recentHistorySessions.count
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                headerRow
                    .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 6, trailing: 20))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Theme.canvas)

                if showSearch {
                    inlineSearchRow
                        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: isHistorySearchActive ? 4 : 10, trailing: 20))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Theme.canvas)
                    if isHistorySearchActive {
                        searchScopeBannerRow
                            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 8, trailing: 20))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Theme.canvas)
                    }
                }

                filterPillsRow
                    .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 10, trailing: 0))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Theme.canvas)

                if model.state != .connected {
                    connectionBannerRow
                        .listRowInsets(EdgeInsets(top: 2, leading: 20, bottom: 10, trailing: 20))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Theme.canvas)
                }

                if showAttentionCard {
                    AttentionCardView(
                        items: attentionItems,
                        expanded: $showAllAttention,
                        isOffline: model.state != .connected,
                        busySessionId: openingSessionId,
                        onMarkAllRead: {
                            attention.markAllRead()
                        },
                        onRowTap: { item in
                            openAttentionChat(sessionId: item.sessionId)
                        },
                        onActionTap: { item in
                            performAttentionAction(item)
                        }
                    )
                    .listRowInsets(EdgeInsets(top: 2, leading: 20, bottom: 10, trailing: 20))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Theme.canvas)
                }

                if showActiveSection {
                    Section {
                        if filteredWorkingSessions.isEmpty {
                            emptyRow("当前没有运行中的 Claude 会话")
                                .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Theme.canvas)
                        } else {
                            ForEach(Array(filteredWorkingSessions.enumerated()), id: \.element.id) { index, session in
                                processSessionListRow(session, isLast: index == filteredWorkingSessions.count - 1)
                            }
                        }
                    } header: {
                        sectionHeader("活跃 Claude 会话", count: filteredWorkingSessions.count)
                    }
                }

                if showIdleSection {
                    Section {
                        if visibleIdleSessions.isEmpty {
                            emptyRow("没有空闲会话")
                                .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Theme.canvas)
                        } else {
                            ForEach(Array(visibleIdleSessions.enumerated()), id: \.element.id) { index, session in
                                let isLast = !shouldShowIdleExpandToggle && index == visibleIdleSessions.count - 1
                                processSessionListRow(session, isLast: isLast)
                            }
                            if shouldShowIdleExpandToggle {
                                Button {
                                    withAnimation(historyAnimation(.snappy(duration: 0.22))) {
                                        showAllIdle.toggle()
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Text(showAllIdle ? "收起空闲会话" : "展开全部空闲会话（共 \(filteredIdleSessions.count) 个）")
                                            .font(Theme.subhead(13, weight: .medium))
                                            .foregroundStyle(Theme.inkSecondary)
                                        Image(systemName: showAllIdle ? "chevron.up" : "chevron.down")
                                            .font(.system(size: 10.5, weight: .semibold))
                                            .foregroundStyle(Theme.inkTertiary)
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("toggleAllIdleSessionsButton")
                                .listRowInsets(EdgeInsets(top: 11, leading: 39, bottom: 11, trailing: 20))
                                .listRowBackground(Theme.canvas)
                                .listRowSeparator(.hidden)
                            }
                        }
                    } header: {
                        sectionHeader("空闲会话", count: filteredIdleSessions.count)
                    }
                }

                if showHistorySection {
                    Section {
                        if isHistorySearchActive {
                            historySearchRows
                        } else {
                            historyWindowRows
                        }
                    } header: {
                        historySectionHeader
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.canvas)
            .refreshable { await model.refreshSessions() }
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                FloatingTabBar(
                    selection: $selectedTab,
                    actionIcon: "plus",
                    actionLabel: "新建 Claude 会话",
                    actionIdentifier: "addSessionButton",
                    sessionBadge: attention.badge,
                    onAction: { showNewClaude = true }
                )
            }
            .navigationDestination(for: AppRoute.self) { route in
                switch route {
                case .claudeActive(let sessionId, let cwd, let title, let managed, let externalStatus, let isBackground, let initialPrompt):
                    ClaudeChatView(
                        sessionId: sessionId,
                        cwd: cwd,
                        title: title,
                        openOnAppear: !managed,
                        initialPrompt: initialPrompt,
                        externalStatus: managed ? nil : externalStatus,
                        isExternalBackground: isBackground,
                        onOpenTerminal: { termId, termTitle in
                            path.append(.terminal(sessionId: termId, title: termTitle))
                        }
                    )
                case .claudeHistory(let sessionId, let cwd, let title):
                    ClaudeChatView(
                        sessionId: sessionId,
                        cwd: cwd,
                        title: title,
                        openOnAppear: true,
                        onOpenTerminal: { termId, termTitle in
                            path.append(.terminal(sessionId: termId, title: termTitle))
                        }
                    )
                case .terminal(let sessionId, let title):
                    TerminalView(sessionId: sessionId, title: title)
                        .environmentObject(model)
                }
            }
            .sheet(isPresented: $showNewClaude) {
                NewClaudeSessionView { sessionId, cwd, prompt in
                    showNewClaude = false
                    let title = URL(fileURLWithPath: cwd).lastPathComponent
                    path.append(.claudeActive(
                        sessionId: sessionId,
                        cwd: cwd,
                        title: title.isEmpty ? "Claude" : title,
                        managed: true,
                        externalStatus: nil,
                        isBackground: false,
                        initialPrompt: prompt
                    ))
                }
                .environmentObject(model)
            }
            .sheet(isPresented: $showMachineSheet) {
                MachineSwitcherSheet()
                    .environmentObject(model)
                    .presentationDetents([.medium])
            }
            .sheet(item: $guidanceSession) { session in
                BackgroundConvertSheet(session: session) { termId, termTitle in
                    if attention.item(for: session.sessionId)?.reason.isWaiting == true {
                        attention.clear(sessionId: session.sessionId)
                        attention.suppressWaiting(sessionId: session.sessionId)
                        attention.showToast("已去接管，已从需要关注移除")
                    }
                    path.append(.terminal(sessionId: termId, title: termTitle))
                }
                .environmentObject(model)
            }
            .alert(item: $alert) { item in
                switch item {
                case .error(let message):
                    return Alert(
                        title: Text("无法打开终端"),
                        message: Text(message),
                        dismissButton: .default(Text("好"))
                    )
                }
            }
            .task {
                await model.refreshSessions()
            }
            .onChange(of: searchText) { _, _ in
                scheduleHistorySearch()
            }
            .onChange(of: isHistoryExpanded) { _, expanded in
                if !expanded {
                    collapseOlderHistory()
                }
            }
            .onChange(of: model.state) { _, _ in
                rescheduleHistorySearchIfNeeded(force: true)
            }
            .onChange(of: model.sessionList?.claudeHistoryMeta) { _, _ in
                rescheduleHistorySearchIfNeeded()
            }
            .onChange(of: filter) { _, newFilter in
                if newFilter != .all { showAllAttention = false }
            }
            .onChange(of: trimmedQuery) { _, newQuery in
                if !newQuery.isEmpty { showAllAttention = false }
            }
            .onChange(of: path.isEmpty) { _, _ in
                syncSessionListRootVisibility()
            }
            .onChange(of: showNewClaude) { _, _ in
                syncSessionListRootVisibility()
            }
            .onChange(of: showMachineSheet) { _, _ in
                syncSessionListRootVisibility()
            }
            .onChange(of: guidanceSession?.sessionId) { _, _ in
                syncSessionListRootVisibility()
            }
            .onChange(of: attention.navigationRequest) { _, request in
                guard request != nil else { return }
                consumeAttentionNavigationIfNeeded()
            }
            .onAppear {
                syncSessionListRootVisibility()
                consumeAttentionNavigationIfNeeded()
                rescheduleHistorySearchIfNeeded()
            }
            .onDisappear {
                attention.setSessionListRootVisible(false)
                historySearch.cancel()
                olderHistoryGeneration += 1
                olderHistoryTask?.cancel()
                olderHistoryTask = nil
                olderHistoryLoading = false
            }
        }
    }

    // MARK: - Header & Controls

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                BrandWordmarkView(size: 26)
                Button {
                    showMachineSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(hostStatusColor)
                            .frame(width: 6, height: 6)
                        Text(model.activeMachine?.displayName ?? "本机电脑")
                            .font(Theme.caption(12.5, weight: .regular))
                            .foregroundStyle(Theme.inkSecondary)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Theme.inkTertiary)
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("machineSwitcherButton")
                .accessibilityLabel("切换电脑")
            }

            Spacer(minLength: 8)

            Button {
                withAnimation(historyAnimation(.snappy(duration: 0.22))) {
                    showSearch.toggle()
                    if showSearch {
                        searchFocused = true
                    } else {
                        searchText = ""
                        searchFocused = false
                    }
                }
            } label: {
                Image(systemName: showSearch ? "xmark" : "magnifyingglass")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 36, height: 36)
                    .background(showSearch ? Theme.surfaceSecondary : Theme.canvas, in: Circle())
                    .overlay(
                        Circle()
                            .strokeBorder(Theme.border, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("sessionSearchButton")
            .accessibilityLabel(showSearch ? "关闭搜索" : "搜索会话")
        }
    }

    private var inlineSearchRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.inkTertiary)
            TextField("搜索会话或目录…", text: $searchText)
                .font(Theme.prose(14.5))
                .foregroundStyle(Theme.ink)
                .focused($searchFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("sessionSearchField")
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.inkTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var filterPillsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(SessionFilter.allCases) { item in
                    let isSelected = filter == item
                    let count = filterCount(item)
                    Button {
                        withAnimation(historyAnimation(.snappy(duration: 0.2))) {
                            filter = item
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(item.label)
                                .font(Theme.label(12.5, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? Theme.ink : Theme.inkSecondary)
                            Text("\(count)")
                                .font(Theme.caption(11.5, weight: .regular))
                                .monospacedDigit()
                                .foregroundStyle(isSelected ? Theme.inkSecondary : Theme.inkTertiary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6.5)
                        .background(isSelected ? Theme.surfaceSecondary : Color.clear, in: Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(isSelected ? Color.clear : Theme.border, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("sessionFilter-\(item.rawValue)")
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private var connectionBannerRow: some View {
        HStack(spacing: 10) {
            if case .failed = model.state {
                Image(systemName: "wifi.exclamationmark")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.warn)
            } else {
                ProgressView()
                    .controlSize(.small)
            }
            Text(model.state.label)
                .font(Theme.subhead(13))
                .foregroundStyle(Theme.inkSecondary)
            Spacer(minLength: 8)
            if let machine = model.activeMachine {
                Button("重连") {
                    model.connect(machine)
                }
                .buttonStyle(MonolithSecondaryButtonStyle(compact: true, pill: true))
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }



    private var isSessionListRootVisible: Bool {
        path.isEmpty && !showNewClaude && !showMachineSheet && guidanceSession == nil
    }

    private func syncSessionListRootVisibility() {
        attention.setSessionListRootVisible(isSessionListRootVisible)
    }

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack {
            Text(title)
                .font(Theme.caption(12, weight: .medium))
                .foregroundStyle(Theme.inkTertiary)
            Spacer()
            if count > 0 {
                Text("\(count)")
                    .font(Theme.caption(12, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkTertiary)
            }
        }
        .textCase(nil)
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 4)
        .listRowInsets(EdgeInsets())
        .background(Theme.canvas)
    }

    private var historySectionHeader: some View {
        Group {
            if canCollapseHistory {
                Button {
                    toggleHistoryExpanded()
                } label: {
                    historyHeaderContent(showsChevron: true, isExpanded: showAllHistory, titleIdentifier: nil)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(HistoryHeaderButtonStyle())
                .accessibilityIdentifier("sessionHistoryWindowHeader")
                .accessibilityLabel(historySectionAccessibilityLabel)
                .sensoryFeedback(.selection, trigger: showAllHistory)
            } else {
                historyHeaderContent(
                    showsChevron: false,
                    isExpanded: true,
                    titleIdentifier: "sessionHistoryWindowHeader"
                )
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
        }
        .textCase(nil)
        .background(Theme.canvas)
        .listRowInsets(EdgeInsets())
    }

    private func historyHeaderContent(
        showsChevron: Bool,
        isExpanded: Bool,
        titleIdentifier: String?
    ) -> some View {
        HStack(spacing: 6) {
            if let titleIdentifier {
                Text(historySectionTitle)
                    .font(Theme.caption(12, weight: .medium))
                    .foregroundStyle(Theme.inkTertiary)
                    .accessibilityIdentifier(titleIdentifier)
                    .accessibilityLabel(historySectionAccessibilityLabel)
            } else {
                Text(historySectionTitle)
                    .font(Theme.caption(12, weight: .medium))
                    .foregroundStyle(Theme.inkTertiary)
            }
            if showsChevron {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.inkTertiary)
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: isExpanded)
                    .fixedSize()
            }
            Spacer(minLength: 8)
            if displayedHistoryCount > 0 {
                Text("\(displayedHistoryCount)")
                    .font(Theme.caption(12, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkTertiary)
                    .fixedSize()
            }
        }
        .padding(.horizontal, 20)
    }

    private func toggleHistoryExpanded() {
        if showAllHistory {
            collapseOlderHistory()
            withAnimation(historyAnimation(.snappy(duration: 0.22))) {
                showAllHistory = false
            }
        } else {
            // Expanding always starts from the recent window only; older rows need a fresh tap.
            collapseOlderHistory()
            withAnimation(historyAnimation(.snappy(duration: 0.22))) {
                showAllHistory = true
            }
        }
    }

    private func processSessionListRow(_ session: ClaudeActiveSession, isLast: Bool) -> some View {
        Button {
            path.append(.claudeActive(
                sessionId: session.sessionId,
                cwd: session.cwd,
                title: session.title,
                managed: session.managed,
                externalStatus: session.managed ? nil : session.status,
                isBackground: session.isBackground,
                initialPrompt: nil
            ))
        } label: {
            activeRow(session)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("activeClaudeRow-\(session.sessionId)")
        .accessibilityLabel(activeRowAccessibilityLabel(session))
        .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
        .listRowBackground(Theme.canvas)
        .listRowSeparator(isLast ? .hidden : .visible)
        .listRowSeparatorTint(Theme.border)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 19 }
    }

    private func activeRow(_ session: ClaudeActiveSession) -> some View {
        let attentionItem = attention.item(for: session.sessionId)
        return HStack(spacing: 12) {
            Circle()
                .fill(statusColor(session))
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 3) {
                Text(session.title)
                    .font(Theme.rowTitle(15.5))
                    .tracking(-0.2)
                    .lineLimit(1)
                    .foregroundStyle(Theme.ink)
                if let badge = session.kindBadgeLabel {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            SessionKindBadge(label: badge, kind: session.kind)
                            activeStatusMeta(session, attentionItem: attentionItem)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            SessionKindBadge(label: badge, kind: session.kind)
                            activeStatusMeta(session, attentionItem: attentionItem)
                        }
                    }
                } else {
                    activeStatusMeta(session, attentionItem: attentionItem)
                }
            }
            Spacer(minLength: 4)
            if let attentionItem {
                attentionRowTail(attentionItem)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.inkTertiary)
        }
    }

    @ViewBuilder
    private func attentionRowTail(_ item: AttentionItem) -> some View {
        if let badgeText = item.reason.rowBadgeText {
            Text(badgeText)
                .font(Theme.geist(10, weight: .semibold, relativeTo: .caption2))
                .foregroundStyle(Theme.warn)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Theme.warnSoft, in: Capsule())
                .fixedSize()
                .accessibilityHidden(true)
        } else if item.reason.statusOverrideText != nil {
            Circle()
                .fill(item.reason.isFailed ? Theme.danger : Theme.ink)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
        }
    }

    private func activeStatusMeta(_ session: ClaudeActiveSession, attentionItem: AttentionItem?) -> some View {
        HStack(spacing: 5) {
            Text(sessionStatusLabel(session, attentionItem: attentionItem))
                .font(Theme.caption(12, weight: statusEmphasisWeight(session, attentionItem: attentionItem)))
                .foregroundStyle(statusTextColor(session, attentionItem: attentionItem))
            Text("·")
                .font(Theme.caption(12))
                .foregroundStyle(Theme.inkTertiary)
            Text(shortDirName(session.cwd))
                .font(Theme.geistMono(11.5))
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(1)
        }
    }

    private func activeRowAccessibilityLabel(_ session: ClaudeActiveSession) -> String {
        let item = attention.item(for: session.sessionId)
        var parts: [String] = [session.title]
        if let item, let override = item.reason.statusOverrideText {
            parts.append(override)
        } else {
            parts.append(sessionStatusLabel(session))
        }
        let dir = shortDirName(session.cwd)
        if !dir.isEmpty { parts.append(dir) }
        if let badge = session.kindBadgeLabel { parts.append(badge) }
        if let item {
            if item.isP0 {
                parts.append("需要确认")
                if let badge = item.reason.rowBadgeText { parts.append(badge) }
            } else if let suffix = item.reason.unreadAccessibilitySuffix {
                parts.append(suffix)
            }
        }
        return parts.joined(separator: "，")
    }

    private var searchScopeBannerRow: some View {
        HStack(spacing: 8) {
            if historySearch.isLoading && !isHistorySearchUnavailable {
                ProgressView()
                    .controlSize(.small)
            }
            Text(historySearchBannerText)
                .font(Theme.caption(11.5))
                .foregroundStyle(isHistorySearchUnavailable ? Theme.warn : Theme.inkSecondary)
                .accessibilityIdentifier("sessionSearchScopeBanner")
            Spacer(minLength: 6)
            if isHistorySearchUnavailable && !isHistorySearchOffline {
                Button("重试") {
                    retryHistorySearch()
                }
                .font(Theme.caption(11.5, weight: .medium))
                .foregroundStyle(Theme.ink)
                .buttonStyle(.plain)
                .accessibilityIdentifier("retryHistorySearchButton")
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
    }

    private var historySearchBannerText: String {
        if historySearch.isLoading && !isHistorySearchUnavailable {
            return "正在搜索全部历史会话…"
        }
        if isHistorySearchOffline {
            if historyWindowDays > 0 {
                return "当前离线，仅展示最近 \(historyWindowDays) 天本地结果，重连后自动搜索全部历史"
            }
            return "当前离线，仅展示已加载本地结果，重连后自动搜索全部历史"
        }
        if historySearch.isDegraded {
            if historyWindowDays > 0 {
                return "暂无法搜索 \(historyWindowDays) 天前历史，当前仅展示最近 \(historyWindowDays) 天结果"
            }
            return "暂无法搜索更早历史，当前仅展示已加载结果"
        }
        if historyMeta == nil || model.state != .connected {
            return "已搜索当前可用历史 · 共 \(displayedHistorySearchResults.count) 条"
        }
        let count = historySearch.isSettled(for: searchQueryRaw)
            ? (historySearch.totalMatched ?? displayedHistorySearchResults.count)
            : displayedHistorySearchResults.count
        if historyWindowDays > 0 {
            return "已搜索全部历史（含 \(historyWindowDays) 天前）· 共 \(count) 条"
        }
        return "已搜索全部历史 · 共 \(count) 条"
    }

    @ViewBuilder
    private var historySearchRows: some View {
        if historySearch.isLoading && displayedHistorySearchResults.isEmpty && !isHistorySearchUnavailable {
            emptyRow("正在搜索全部历史会话…")
                .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
                .listRowSeparator(.hidden)
                .listRowBackground(Theme.canvas)
        } else if filteredHistorySessions.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text("未找到与「\(searchQueryRaw)」匹配的会话")
                    .font(Theme.subhead(13.5))
                    .foregroundStyle(Theme.inkSecondary)
                Text(isHistorySearchOffline ? "当前离线，仅展示已加载结果" : "已搜索运行中与全部历史会话")
                    .font(Theme.caption(12))
                    .foregroundStyle(Theme.inkTertiary)
                Button("清空搜索") {
                    searchText = ""
                }
                .font(Theme.subhead(13, weight: .medium))
                .foregroundStyle(Theme.ink)
                .buttonStyle(.plain)
                .frame(minHeight: 44)
            }
            .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
            .listRowSeparator(.hidden)
            .listRowBackground(Theme.canvas)
        } else {
            ForEach(Array(filteredHistorySessions.enumerated()), id: \.element.id) { index, session in
                let showSearchFooter = historyMeta != nil && !isHistorySearchUnavailable
                historyListRow(
                    session,
                    identifier: "historyClaudeRow-\(index)",
                    isLast: !showSearchFooter && index == filteredHistorySessions.count - 1
                )
            }
        }
        if historyMeta != nil && model.state == .connected && !historySearch.isDegraded {
            if let error = historySearch.loadMoreError, !filteredHistorySessions.isEmpty {
                searchLoadMoreErrorRow(error)
            } else if historySearch.hasMore && !filteredHistorySessions.isEmpty {
                if historySearch.isLoadingMore {
                    searchLoadingMoreRow
                } else {
                    searchLoadMoreButton
                }
            }
        }
    }

    private func searchLoadMoreErrorRow(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(Theme.warn)
            Text(message)
                .font(Theme.subhead(13, weight: .medium))
                .foregroundStyle(Theme.inkSecondary)
            Spacer(minLength: 6)
            Button("重试") {
                historySearch.loadMore()
            }
            .buttonStyle(MonolithSecondaryButtonStyle(compact: true, pill: true))
            .accessibilityIdentifier("retryLoadMoreSearchButton")
        }
        .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 10, trailing: 20))
        .listRowSeparator(.hidden)
        .listRowBackground(Theme.canvas)
    }

    private var searchLoadingMoreRow: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("正在加载更多搜索结果…")
                .font(Theme.subhead(13, weight: .medium))
                .foregroundStyle(Theme.inkSecondary)
            Spacer()
        }
        .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 10, trailing: 20))
        .listRowSeparator(.hidden)
        .listRowBackground(Theme.canvas)
    }

    private var searchLoadMoreButton: some View {
        Button {
            historySearch.loadMore()
        } label: {
            HStack(spacing: 6) {
                Text("加载更多搜索结果")
                    .font(Theme.subhead(13, weight: .medium))
                    .foregroundStyle(Theme.inkSecondary)
                Spacer()
            }
            .contentShape(Rectangle())
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("loadMoreHistorySearchButton")
        .accessibilityLabel("继续加载更多搜索匹配的历史会话")
        .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 10, trailing: 20))
        .listRowSeparator(.hidden)
        .listRowBackground(Theme.canvas)
    }

    @ViewBuilder
    private var historyWindowRows: some View {
        if model.isRefreshing && recentHistorySessions.isEmpty {
            emptyRow("加载中…")
                .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
                .listRowSeparator(.hidden)
                .listRowBackground(Theme.canvas)
        } else if recentHistorySessions.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(historyHasOlder ? (historyWindowDays > 0 ? "最近 \(historyWindowDays) 天没有历史会话" : "没有历史会话") : "还没有历史会话")
                    .font(Theme.subhead(13.5))
                    .foregroundStyle(Theme.inkSecondary)
                Text(historyHasOlder ? "更早的会话仍保存在电脑上，不会被删除。" : "新建或结束对话后，历史记录会保留在这里。")
                    .font(Theme.caption(12))
                    .foregroundStyle(Theme.inkTertiary)
            }
            .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 8, trailing: 20))
            .listRowSeparator(.hidden)
            .listRowBackground(Theme.canvas)
        } else {
            ForEach(Array(visibleRecentHistorySessions.enumerated()), id: \.element.id) { index, session in
                let isLast = !showOlderHistory
                    && !historyHasOlder
                    && index == visibleRecentHistorySessions.count - 1
                historyListRow(
                    session,
                    identifier: "historyClaudeRow-\(index)",
                    isLast: isLast
                )
            }
        }

        if !showOlderHistory {
            if isHistoryExpanded && historyHasOlder {
                if olderHistoryLoading {
                    loadingOlderRow
                } else if let error = olderHistoryError {
                    olderHistoryErrorRow(error, reset: true)
                } else {
                    loadOlderHistoryRow
                }
            }
        } else if isHistoryExpanded {
            olderHistorySectionRows
        }
    }

    private var loadOlderHistoryRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                loadOlderHistory(reset: true)
            } label: {
                HStack(spacing: 6) {
                    Text(historyOlderCount > 0 ? "查看更早会话（共 \(historyOlderCount) 个）" : "查看更早会话")
                        .font(Theme.subhead(13, weight: .medium))
                        .foregroundStyle(Theme.inkSecondary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.inkTertiary)
                    Spacer()
                }
                .contentShape(Rectangle())
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("loadOlderHistoryButton")
            .accessibilityLabel(historyWindowDays > 0 ? "展开 \(historyWindowDays) 天以前的更早历史会话" : "展开更早历史会话")
            Text("仅按时间筛选展示，不会删除电脑上的历史记录。")
                .font(Theme.caption(11.5))
                .foregroundStyle(Theme.inkTertiary)
        }
        .listRowInsets(EdgeInsets(top: 4, leading: 39, bottom: 10, trailing: 20))
        .listRowSeparator(.hidden)
        .listRowBackground(Theme.canvas)
    }

    private var loadingOlderRow: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("正在加载更早会话…")
                .font(Theme.subhead(13, weight: .medium))
                .foregroundStyle(Theme.inkSecondary)
            Spacer()
        }
        .listRowInsets(EdgeInsets(top: 6, leading: 39, bottom: 10, trailing: 20))
        .listRowSeparator(.hidden)
        .listRowBackground(Theme.canvas)
    }

    private func olderHistoryErrorRow(_ message: String, reset: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(Theme.warn)
            Text(message)
                .font(Theme.subhead(13, weight: .medium))
                .foregroundStyle(Theme.inkSecondary)
            Spacer(minLength: 6)
            Button("重试") {
                loadOlderHistory(reset: reset)
            }
            .buttonStyle(MonolithSecondaryButtonStyle(compact: true, pill: true))
            .accessibilityIdentifier("retryOlderHistoryButton")
        }
        .listRowInsets(EdgeInsets(top: 6, leading: 39, bottom: 10, trailing: 20))
        .listRowSeparator(.hidden)
        .listRowBackground(Theme.canvas)
    }

    @ViewBuilder
    private var olderHistorySectionRows: some View {
        HStack(spacing: 8) {
            Text("\(historyOlderSegmentTitle) · \(max(historyOlderCount, displayedOlderSessions.count))")
                .font(Theme.caption(12, weight: .medium))
                .foregroundStyle(Theme.inkTertiary)
            Spacer()
            Button(historyBackToWindowLabel) {
                collapseOlderHistory()
            }
            .font(Theme.caption(12, weight: .medium))
            .foregroundStyle(Theme.inkSecondary)
            .buttonStyle(.plain)
            .accessibilityIdentifier("collapseOlderHistoryButton")
            .accessibilityLabel(historyWindowDays > 0 ? "收起更早会话，回到最近 \(historyWindowDays) 天窗口" : "收起更早会话")
        }
        .listRowInsets(EdgeInsets(top: 10, leading: 39, bottom: 4, trailing: 20))
        .listRowSeparator(.hidden)
        .listRowBackground(Theme.canvas)

        if olderHistoryLoading && displayedOlderSessions.isEmpty {
            loadingOlderRow
        }
        ForEach(Array(displayedOlderSessions.enumerated()), id: \.element.id) { index, session in
            let hasFooter = historyMeta != nil && olderHistoryHasMore
            historyListRow(
                session,
                identifier: "olderHistoryClaudeRow-\(index)",
                isLast: !hasFooter && index == displayedOlderSessions.count - 1
            )
        }
        if let error = olderHistoryError, !displayedOlderSessions.isEmpty {
            olderHistoryErrorRow(error, reset: false)
        }
        if historyMeta != nil && olderHistoryHasMore {
            if olderHistoryLoading {
                loadingOlderRow
            } else {
                Button {
                    loadOlderHistory(reset: false)
                } label: {
                    HStack(spacing: 6) {
                        Text("加载更多更早会话")
                            .font(Theme.subhead(13, weight: .medium))
                            .foregroundStyle(Theme.inkSecondary)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("loadMoreOlderHistoryButton")
                .accessibilityLabel("继续加载更早的历史会话")
                .listRowInsets(EdgeInsets(top: 4, leading: 39, bottom: 10, trailing: 20))
                .listRowSeparator(.hidden)
                .listRowBackground(Theme.canvas)
            }
        }
    }

    private func historyListRow(_ session: ClaudeHistorySession, identifier: String, isLast: Bool) -> some View {
        Button {
            path.append(.claudeHistory(sessionId: session.sessionId, cwd: session.cwd, title: session.title))
        } label: {
            historyRow(session)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
        .listRowBackground(Theme.canvas)
        .listRowSeparator(isLast ? .hidden : .visible)
        .listRowSeparatorTint(Theme.border)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 19 }
    }

    private func historyRow(_ session: ClaudeHistorySession) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Theme.inkTertiary.opacity(0.45))
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(session.title)
                        .font(Theme.rowTitle(15.5))
                        .tracking(-0.2)
                        .lineLimit(1)
                        .foregroundStyle(Theme.ink)
                    Spacer(minLength: 4)
                    Text(session.relativeDate)
                        .font(Theme.caption(11.5))
                        .monospacedDigit()
                        .foregroundStyle(Theme.inkTertiary)
                }
                if let cwd = session.cwd, !cwd.isEmpty {
                    Text(shortDirName(cwd))
                        .font(Theme.geistMono(11.5))
                        .foregroundStyle(Theme.inkSecondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private func emptyRow(_ text: String) -> some View {
        Text(text)
            .font(Theme.subhead(13.5))
            .foregroundStyle(Theme.inkTertiary)
            .padding(.vertical, 4)
    }

    // MARK: - Helpers

    private var hostStatusColor: Color {
        switch model.state {
        case .connected: return Theme.live
        case .failed: return Theme.warn
        default: return Theme.inkTertiary
        }
    }

    private func shortDirName(_ path: String) -> String {
        let name = URL(fileURLWithPath: path).lastPathComponent
        return name.isEmpty ? path : name
    }

    private func scheduleHistorySearch() {
        let query = searchQueryRaw
        if query.isEmpty {
            historySearch.clear()
            return
        }
        guard historyMeta != nil, model.state == .connected else {
            historySearch.clear()
            return
        }
        let windowDays = historyWindowDays
        let activeIds = activeSessionIds
        let appModel = model
        historySearch.schedule(
            query: query,
            activeIds: activeIds,
            fetcher: { searchQuery, beforeLastModified, beforeSessionId, limit in
                try await appModel.searchHistory(
                    query: searchQuery,
                    windowDays: windowDays,
                    beforeLastModified: beforeLastModified,
                    beforeSessionId: beforeSessionId,
                    limit: limit
                )
            }
        )
    }

    private func rescheduleHistorySearchIfNeeded(force: Bool = false) {
        let query = searchQueryRaw
        guard !query.isEmpty else { return }
        guard historyMeta != nil, model.state == .connected else { return }
        if force || (!historySearch.isLoading && !historySearch.isSettled(for: query)) {
            scheduleHistorySearch()
        }
    }

    private func retryHistorySearch() {
        let query = searchQueryRaw
        guard !query.isEmpty else { return }
        guard historyMeta != nil, model.state == .connected else { return }
        if historySearch.isDegraded {
            historySearch.retry()
        } else {
            scheduleHistorySearch()
        }
    }

    private func collapseOlderHistory() {
        olderHistoryGeneration += 1
        olderHistoryTask?.cancel()
        olderHistoryTask = nil
        olderHistoryLoading = false
        olderHistoryError = nil
        withAnimation(historyAnimation(.snappy(duration: 0.24))) {
            showOlderHistory = false
        }
    }

    private func loadOlderHistory(reset: Bool) {
        guard !olderHistoryLoading else { return }
        if historyMeta == nil {
            withAnimation(historyAnimation(.snappy(duration: 0.24))) {
                showOlderHistory = true
            }
            return
        }
        if reset {
            olderHistoryTask?.cancel()
            olderHistorySessions = []
            olderHistoryCursor = nil
            olderHistoryCursorSessionId = nil
            olderHistoryHasMore = false
        }
        olderHistoryGeneration += 1
        let generation = olderHistoryGeneration
        olderHistoryLoading = true
        olderHistoryError = nil
        let windowDays = historyWindowDays
        let cursorLast = olderHistoryCursor
        let cursorId = olderHistoryCursorSessionId
        let appModel = model
        olderHistoryTask = Task { @MainActor in
            do {
                let response = try await appModel.fetchOlderHistory(
                    windowDays: windowDays,
                    beforeLastModified: cursorLast,
                    beforeSessionId: cursorId
                )
                guard !Task.isCancelled, generation == olderHistoryGeneration else { return }
                let fresh = response.sessions.filter { !activeSessionIds.contains($0.sessionId) }
                olderHistorySessions = ClaudeHistoryWindow.mergeUnique(olderHistorySessions, fresh)
                olderHistoryCursor = response.nextBeforeLastModified
                olderHistoryCursorSessionId = response.nextBeforeSessionId
                olderHistoryHasMore = response.hasMore
                olderHistoryError = nil
                withAnimation(historyAnimation(.snappy(duration: 0.24))) {
                    showOlderHistory = true
                }
            } catch {
                guard !Task.isCancelled, generation == olderHistoryGeneration else { return }
                olderHistoryError = "加载更早会话失败"
            }
            if generation == olderHistoryGeneration {
                olderHistoryLoading = false
            }
        }
    }

    private func requestTerminal(_ session: ClaudeActiveSession, clearsAttentionOnSuccess: Bool = false) {
        if session.requiresBackgroundConversion {
            // Interactive PC windows cannot be attached: show the convert-to-background guide.
            guidanceSession = session
        } else {
            // Background agents support real `claude attach <agentId>`.
            openTerminal(session, clearsAttentionOnSuccess: clearsAttentionOnSuccess)
        }
    }

    private func openTerminal(_ session: ClaudeActiveSession, clearsAttentionOnSuccess: Bool = false) {
        guard openingSessionId == nil else { return }
        openingSessionId = session.sessionId
        Task {
            defer { openingSessionId = nil }
            do {
                let opened = try await model.openClaudeSessionInTerminal(sessionId: session.sessionId)
                if clearsAttentionOnSuccess {
                    attention.clear(sessionId: session.sessionId)
                    attention.suppressWaiting(sessionId: session.sessionId)
                    attention.showToast("已去接管，已从需要关注移除")
                }
                path.append(.terminal(sessionId: opened.sessionId, title: opened.title))
                await model.refreshSessions()
            } catch {
                if let hostError = error as? HostError, hostError.serverCode == "background_required" {
                    guidanceSession = session
                } else {
                    alert = .error(HostError.userMessage(for: error))
                }
            }
        }
    }

    // MARK: - Attention actions

    private func consumeAttentionNavigationIfNeeded() {
        guard let request = attention.consumeNavigationRequest() else { return }
        switch request.kind {
        case .openChat(let sessionId):
            openAttentionChat(sessionId: sessionId)
        case .takeOver(let sessionId):
            if let session = allProcessSessions.first(where: { $0.sessionId == sessionId }) {
                requestTerminal(session, clearsAttentionOnSuccess: true)
            } else {
                attention.clear(sessionId: sessionId)
            }
        case .showSessionsRoot:
            if !path.isEmpty {
                withAnimation(historyAnimation(.snappy(duration: 0.24))) {
                    path = []
                }
            }
        }
    }

    /// Open the chat for an attention entry: P0 managed opens inline approval, external P0 opens
    /// read-only snapshot, P1 opens the chat and marks it read (chat `onAppear` also marks read).
    private func openAttentionChat(sessionId: String) {
        let item = attention.item(for: sessionId)
        let session = allProcessSessions.first { $0.sessionId == sessionId }
        let title = session?.title ?? item?.title ?? "Claude"
        let cwd = session?.cwd ?? item?.cwd ?? ""
        let managed = session?.managed ?? (item?.kind == .managed)
        let externalStatus: String? = managed ? nil : (session?.status ?? (item?.reason.isWaiting == true ? "waiting" : "idle"))
        let isBackground = session?.isBackground ?? (item?.kind == .background)
        if let item, !item.isP0 {
            attention.markRead(sessionId: sessionId)
        }
        path.append(.claudeActive(
            sessionId: sessionId,
            cwd: cwd,
            title: title,
            managed: managed,
            externalStatus: externalStatus,
            isBackground: isBackground,
            initialPrompt: nil
        ))
    }

    private func performAttentionAction(_ item: AttentionItem) {
        switch item.reason {
        case .approval, .failed, .completed:
            openAttentionChat(sessionId: item.sessionId)
        case .waiting:
            if let session = allProcessSessions.first(where: { $0.sessionId == item.sessionId }) {
                requestTerminal(session, clearsAttentionOnSuccess: true)
            } else {
                attention.clear(sessionId: item.sessionId)
            }
        }
    }

    private func statusColor(_ session: ClaudeActiveSession) -> Color {
        switch ClaudeStatusPresentation.tone(for: session) {
        case .running: return Theme.live
        case .waiting: return Theme.warn
        case .error: return Theme.danger
        case .idle: return Theme.inkTertiary.opacity(0.45)
        }
    }

    private func statusTextColor(_ session: ClaudeActiveSession, attentionItem: AttentionItem?) -> Color {
        if let attentionItem, attentionItem.reason.statusOverrideText != nil {
            return attentionItem.reason.isFailed ? Theme.danger : Theme.ink
        }
        switch ClaudeStatusPresentation.tone(for: session) {
        case .running: return Theme.ink
        case .waiting: return Theme.warn
        case .error: return Theme.danger
        case .idle: return Theme.inkSecondary
        }
    }

    private func statusEmphasisWeight(_ session: ClaudeActiveSession, attentionItem: AttentionItem?) -> Theme.GeistWeight {
        if let attentionItem, attentionItem.reason.statusOverrideText != nil {
            return .medium
        }
        switch ClaudeStatusPresentation.tone(for: session) {
        case .running, .waiting, .error: return .medium
        case .idle: return .regular
        }
    }

    private func sessionStatusLabel(_ session: ClaudeActiveSession, attentionItem: AttentionItem? = nil) -> String {
        if let attentionItem, let override = attentionItem.reason.statusOverrideText {
            return override
        }
        return ClaudeStatusPresentation.label(for: session)
    }
}

/// Quick machine switcher presented from the Sessions host selector.
struct MachineSwitcherSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var showAddMachine = false

    var body: some View {
        NavigationStack {
            List {
                Section("已配对的电脑") {
                    ForEach(model.machines) { machine in
                        let isCurrent = machine.url == model.activeMachine?.url
                        Button {
                            model.errorMessage = nil
                            model.connect(machine)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "desktopcomputer")
                                    .font(.system(size: 16, weight: .regular))
                                    .foregroundStyle(isCurrent ? Theme.ink : Theme.inkSecondary)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(machine.displayName)
                                        .font(Theme.rowTitle(15))
                                        .foregroundStyle(Theme.ink)
                                    Text(isCurrent ? "\(model.state.label) · \(machine.workspace)" : machine.workspace)
                                        .font(Theme.geistMono(11.5))
                                        .foregroundStyle(Theme.inkSecondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                if isCurrent {
                                    Circle()
                                        .fill(Theme.live)
                                        .frame(width: 7, height: 7)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Theme.surface)
                    }
                }
                Section {
                    Button {
                        showAddMachine = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "plus")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(Theme.inkSecondary)
                                .frame(width: 24)
                            Text("添加电脑")
                                .font(Theme.prose(15))
                                .foregroundStyle(Theme.ink)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Theme.inkTertiary)
                        }
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Theme.surface)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Theme.groupedCanvas)
            .navigationTitle("切换电脑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .sheet(isPresented: $showAddMachine) {
                AddMachineView()
                    .environmentObject(model)
            }
        }
    }
}


private struct HistoryHeaderButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Theme.surfaceSecondary : Color.clear)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
