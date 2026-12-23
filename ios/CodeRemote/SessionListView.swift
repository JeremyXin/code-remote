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
    @Binding var selectedTab: MainTab
    @State private var path: [AppRoute] = []
    @State private var searchText = ""
    @State private var showSearch = false
    @FocusState private var searchFocused: Bool
    @State private var filter: SessionFilter = .all
    @State private var showAllIdle = false
    @State private var showNewClaude = false
    @State private var showMachineSheet = false
    @State private var alert: SessionAlert?
    @State private var openingSessionId: String?
    @State private var guidanceSession: ClaudeActiveSession?

    private let defaultIdleLimit = 3

    private var allProcessSessions: [ClaudeActiveSession] {
        model.sessionList?.claudeActive ?? []
    }

    private var workingSessions: [ClaudeActiveSession] {
        allProcessSessions
            .filter(\.isWorking)
            .sorted { lhs, rhs in
                let lhsBlocked = lhs.status == "blocked"
                let rhsBlocked = rhs.status == "blocked"
                if lhsBlocked != rhsBlocked { return lhsBlocked }
                return false
            }
    }

    private var idleSessions: [ClaudeActiveSession] {
        allProcessSessions.filter { !$0.isWorking }
    }

    private var blockedSession: ClaudeActiveSession? {
        workingSessions.first { $0.status == "blocked" }
    }

    private var allHistorySessions: [ClaudeHistorySession] {
        let activeIds = Set(allProcessSessions.map(\.sessionId))
        return (model.sessionList?.claudeHistory ?? [])
            .filter { !activeIds.contains($0.sessionId) }
            .sorted { $0.lastModified > $1.lastModified }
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
        guard !trimmedQuery.isEmpty else { return allHistorySessions }
        return allHistorySessions.filter {
            $0.title.lowercased().contains(trimmedQuery) || ($0.cwd ?? "").lowercased().contains(trimmedQuery)
        }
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
        case .all: return workingSessions.count + idleSessions.count + allHistorySessions.count
        case .active: return workingSessions.count
        case .idle: return idleSessions.count
        case .history: return allHistorySessions.count
        }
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
                        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 10, trailing: 20))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Theme.canvas)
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
                } else if let blocked = blockedSession, filter != .history && filter != .idle {
                    approvalNoticeRow(blocked)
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
                                    withAnimation(.snappy(duration: 0.22)) {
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
                        if filteredHistorySessions.isEmpty {
                            emptyRow(model.isRefreshing ? "加载中…" : "没有历史会话")
                                .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Theme.canvas)
                        } else {
                            ForEach(Array(filteredHistorySessions.enumerated()), id: \.element.id) { index, session in
                                Button {
                                    path.append(.claudeHistory(sessionId: session.sessionId, cwd: session.cwd, title: session.title))
                                } label: {
                                    historyRow(session)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("historyClaudeRow-\(index)")
                                .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
                                .listRowBackground(Theme.canvas)
                                .listRowSeparator(index == filteredHistorySessions.count - 1 ? .hidden : .visible)
                                .listRowSeparatorTint(Theme.border)
                                .alignmentGuide(.listRowSeparatorLeading) { _ in 19 }
                            }
                        }
                    } header: {
                        sectionHeader("历史会话", count: filteredHistorySessions.count)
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
                withAnimation(.snappy(duration: 0.22)) {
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
                        withAnimation(.snappy(duration: 0.2)) {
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

    private func approvalNoticeRow(_ blocked: ClaudeActiveSession) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Theme.warn)
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 2) {
                Text(blocked.title)
                    .font(Theme.subhead(13, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text(shortDirName(blocked.cwd))
                    .font(Theme.geistMono(11.5))
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Button("审批") {
                if blocked.managed {
                    path.append(.claudeActive(
                        sessionId: blocked.sessionId,
                        cwd: blocked.cwd,
                        title: blocked.title,
                        managed: true,
                        externalStatus: nil,
                        isBackground: false,
                        initialPrompt: nil
                    ))
                } else {
                    requestTerminal(blocked)
                }
            }
            .buttonStyle(MonolithPrimaryButtonStyle(compact: true, pill: true))
            .accessibilityIdentifier("liveCardOpenBlockedButton")
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .background(Theme.warnSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Section & Rows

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

    private func processSessionListRow(_ session: ClaudeActiveSession, isLast: Bool) -> some View {
        HStack(spacing: 8) {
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

            if !session.managed {
                Button {
                    requestTerminal(session)
                } label: {
                    Group {
                        if openingSessionId == session.sessionId {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "terminal")
                                .font(.system(size: 14, weight: .medium))
                        }
                    }
                    .foregroundStyle(Theme.inkTertiary)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(openingSessionId != nil)
                .accessibilityIdentifier("openSessionTerminalButton-\(session.sessionId)")
                .accessibilityLabel("终端接管")
            }
        }
        .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 16))
        .listRowBackground(Theme.canvas)
        .listRowSeparator(isLast ? .hidden : .visible)
        .listRowSeparatorTint(Theme.border)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 19 }
    }

    private func activeRow(_ session: ClaudeActiveSession) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(statusColor(session.status))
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
                            activeStatusMeta(session)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            SessionKindBadge(label: badge, kind: session.kind)
                            activeStatusMeta(session)
                        }
                    }
                } else {
                    activeStatusMeta(session)
                }
            }
            Spacer(minLength: 4)
        }
    }

    private func activeStatusMeta(_ session: ClaudeActiveSession) -> some View {
        HStack(spacing: 5) {
            Text(sessionStatusLabel(session.status))
                .font(Theme.caption(12, weight: statusEmphasisWeight(session.status)))
                .foregroundStyle(statusTextColor(session.status))
            Text("·")
                .font(Theme.caption(12))
                .foregroundStyle(Theme.inkTertiary)
            Text(shortDirName(session.cwd))
                .font(Theme.geistMono(11.5))
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(1)
        }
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

    private func requestTerminal(_ session: ClaudeActiveSession) {
        if session.requiresBackgroundConversion {
            // Interactive PC windows cannot be attached: show the convert-to-background guide.
            guidanceSession = session
        } else {
            // Background agents support real `claude attach <agentId>`.
            openTerminal(session)
        }
    }

    private func openTerminal(_ session: ClaudeActiveSession) {
        guard openingSessionId == nil else { return }
        openingSessionId = session.sessionId
        Task {
            defer { openingSessionId = nil }
            do {
                let opened = try await model.openClaudeSessionInTerminal(sessionId: session.sessionId)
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

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "running", "busy": return Theme.live
        case "starting", "blocked": return Theme.warn
        case "error": return Theme.danger
        default: return Theme.inkTertiary.opacity(0.45)
        }
    }

    private func statusTextColor(_ status: String) -> Color {
        switch status {
        case "running", "busy": return Theme.ink
        case "starting", "blocked": return Theme.warn
        case "error": return Theme.danger
        default: return Theme.inkSecondary
        }
    }

    private func statusEmphasisWeight(_ status: String) -> Theme.GeistWeight {
        switch status {
        case "running", "busy", "blocked", "error": return .medium
        default: return .regular
        }
    }

    private func sessionStatusLabel(_ status: String) -> String {
        switch status {
        case "running", "busy": return "运行中"
        case "starting": return "启动中"
        case "idle": return "空闲"
        case "blocked": return "等待确认"
        case "interrupted": return "已打断"
        case "exited": return "已结束"
        case "error": return "出错"
        default: return status
        }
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
