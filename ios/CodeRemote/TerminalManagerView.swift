import SwiftUI

struct TerminalRouteRef: Identifiable, Hashable {
    let id: String
    let title: String
}

struct TerminalTabView: View {
    @Binding var selectedTab: MainTab

    var body: some View {
        NavigationStack {
            TerminalManagerView(tabSelection: $selectedTab)
        }
    }
}

private struct RenameTarget: Identifiable {
    let id: String
}

/// Terminal session manager: running terminals + persisted terminal history.
/// Works as the Terminal tab root (with floating tab bar) and as a pushed page from
/// the terminal page's "管理终端会话…" menu or Settings → 历史终端.
struct TerminalManagerView: View {
    @EnvironmentObject var model: AppModel
    var tabSelection: Binding<MainTab>? = nil

    @State private var openedTerminal: TerminalRouteRef?
    @State private var showNewTerminal = false
    @State private var renameTarget: RenameTarget?
    @State private var renameText = ""
    @State private var showClearConfirm = false
    @State private var errorMessage: String?
    @State private var didAppear = false
    @State private var guidanceSession: ClaudeActiveSession?
    @State private var openingSessionId: String?
    @State private var showActiveClaude = false

    private var liveTerminals: [TerminalInfo] {
        model.sessionList?.liveTerminals ?? []
    }

    private var activeClaudeSessions: [ClaudeActiveSession] {
        (model.sessionList?.claudeActive ?? []).filter { !$0.managed }
    }

    private var historyItems: [TerminalHistoryInfo] {
        model.sessionList?.historyItems ?? []
    }

    var body: some View {
        List {
            if model.state != .connected {
                Section {
                    HStack(spacing: 10) {
                        if case .failed = model.state {
                            Image(systemName: "wifi.exclamationmark")
                                .foregroundStyle(Theme.warn)
                        } else {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text(model.state.label)
                            .font(Theme.subhead(13))
                            .foregroundStyle(Theme.inkSecondary)
                        Spacer()
                        if let machine = model.activeMachine {
                            Button("重连") { model.connect(machine) }
                                .buttonStyle(MonolithSecondaryButtonStyle(compact: true, pill: true))
                        }
                    }
                    .listRowBackground(Theme.surface)
                }
            }

            if !activeClaudeSessions.isEmpty {
                Section {
                    if showActiveClaude {
                        ForEach(activeClaudeSessions) { session in
                            Button {
                                requestClaudeTerminal(session)
                            } label: {
                                activeClaudeRow(session)
                            }
                            .buttonStyle(.plain)
                            .disabled(openingSessionId != nil)
                            .accessibilityIdentifier("activeClaudeTerminalRow-\(session.sessionId)")
                            .listRowBackground(Theme.surface)
                        }
                    }
                } header: {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            showActiveClaude.toggle()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text("电脑上的活跃 Claude 会话")
                                .font(Theme.caption(12, weight: .medium))
                                .foregroundStyle(Theme.inkSecondary)
                            Spacer()
                            Text("\(activeClaudeSessions.count)")
                                .font(Theme.caption(12))
                                .monospacedDigit()
                                .foregroundStyle(Theme.inkTertiary)
                            Image(systemName: showActiveClaude ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(Theme.inkTertiary)
                        }
                        .textCase(nil)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("toggleActiveClaudeSection")
                } footer: {
                    if showActiveClaude {
                        Text("点击接管会话：后台会话直接 claude attach 实时同步；终端交互会话需先在电脑转为后台会话。")
                            .font(Theme.caption(11.5))
                    }
                }
            }

            Section {
                if liveTerminals.isEmpty {
                    emptyRow(icon: "terminal", title: "没有运行中的终端", subtitle: "点右下角 + 新建一个终端会话")
                        .listRowBackground(Theme.surface)
                } else {
                    ForEach(liveTerminals) { terminal in
                        Button {
                            openedTerminal = TerminalRouteRef(id: terminal.sessionId, title: terminalRouteTitle(terminal))
                        } label: {
                            liveTerminalRow(terminal)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("terminalRow-\(terminal.sessionId)")
                        .listRowBackground(Theme.surface)
                        .contextMenu {
                            Button {
                                beginRename(id: terminal.sessionId, title: terminal.title)
                            } label: {
                                Label("重命名", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                killTerminal(terminal.sessionId)
                            } label: {
                                Label("结束会话", systemImage: "stop.circle")
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                killTerminal(terminal.sessionId)
                            } label: {
                                Label("结束", systemImage: "stop.circle")
                            }
                            Button {
                                beginRename(id: terminal.sessionId, title: terminal.title)
                            } label: {
                                Label("重命名", systemImage: "pencil")
                            }
                            .tint(.blue)
                        }
                    }
                }
            } header: {
                sectionHeader("运行中的终端", count: liveTerminals.count)
            }

            Section {
                if historyItems.isEmpty {
                    emptyRow(icon: "clock.arrow.circlepath", title: "暂无历史终端", subtitle: "结束或退出的终端会保留在这里，随时重新打开")
                        .listRowBackground(Theme.surface)
                } else {
                    ForEach(Array(historyItems.enumerated()), id: \.element.id) { index, item in
                        historyRow(item, index: index)
                            .listRowBackground(Theme.surface)
                    }
                }
            } header: {
                sectionHeader("历史终端", count: historyItems.count)
            } footer: {
                if !historyItems.isEmpty {
                    Text("历史记录保存在电脑端 ~/.code-remote/terminals.json。「重新打开」会在同一目录启动一个新的终端会话。")
                        .font(Theme.caption(11.5))
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Theme.groupedCanvas)
        .refreshable { await model.refreshSessions() }
        .navigationTitle("终端")
        .navigationBarTitleDisplayMode(tabSelection == nil ? .inline : .large)
        .toolbar {
            if !historyItems.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button(role: .destructive) {
                            showClearConfirm = true
                        } label: {
                            Label("清空历史终端", systemImage: "trash")
                        }
                        .accessibilityIdentifier("clearTerminalHistoryButton")
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(Theme.ink)
                    }
                    .accessibilityIdentifier("terminalManagerMenuButton")
                }
            }
            if tabSelection == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showNewTerminal = true
                    } label: {
                        Image(systemName: "plus")
                            .foregroundStyle(Theme.ink)
                    }
                    .accessibilityIdentifier("addTerminalButton")
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let tabSelection {
                FloatingTabBar(
                    selection: tabSelection,
                    actionIcon: "plus",
                    actionLabel: "新建终端",
                    actionIdentifier: "addTerminalButton",
                    onAction: { showNewTerminal = true }
                )
            }
        }
        .sheet(isPresented: $showNewTerminal) {
            NewTerminalSessionView { sessionId, cwd in
                showNewTerminal = false
                let title = URL(fileURLWithPath: cwd).lastPathComponent
                openedTerminal = TerminalRouteRef(id: sessionId, title: title.isEmpty ? "终端" : title)
            }
            .environmentObject(model)
        }
        .navigationDestination(item: $openedTerminal) { ref in
            TerminalView(sessionId: ref.id, title: ref.title)
                .environmentObject(model)
        }
        .alert(
            "重命名终端",
            isPresented: Binding(
                get: { renameTarget != nil },
                set: { if !$0 { renameTarget = nil } }
            )
        ) {
            TextField("终端名称", text: $renameText)
            Button("取消", role: .cancel) { renameTarget = nil }
            Button("保存") { commitRename() }
        }
        .sheet(item: $guidanceSession) { session in
            BackgroundConvertSheet(session: session) { termId, termTitle in
                openedTerminal = TerminalRouteRef(id: termId, title: termTitle)
            }
            .environmentObject(model)
        }
        .confirmationDialog(
            "清除全部历史终端记录？",
            isPresented: $showClearConfirm,
            titleVisibility: .visible
        ) {
            Button("清除历史记录", role: .destructive) { clearHistory() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("只删除历史记录，不会影响正在运行的终端会话。")
        }
        .alert(
            "操作失败",
            isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
        ) {
            Button("好", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .task {
            if !didAppear {
                didAppear = true
            }
            await model.refreshSessions()
        }
    }

    // MARK: - Section & Rows

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack {
            Text(title)
                .font(Theme.caption(12, weight: .medium))
                .foregroundStyle(Theme.inkSecondary)
            Spacer()
            if count > 0 {
                Text("\(count)")
                    .font(Theme.caption(12))
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkTertiary)
            }
        }
        .textCase(nil)
    }

    private func activeClaudeRow(_ session: ClaudeActiveSession) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(claudeStatusColor(session.status))
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 3) {
                Text(session.title)
                    .font(Theme.rowTitle(15))
                    .tracking(-0.15)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                if let badge = session.kindBadgeLabel {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            SessionKindBadge(label: badge, kind: session.kind)
                            activeClaudeStatusMeta(session)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            SessionKindBadge(label: badge, kind: session.kind)
                            activeClaudeStatusMeta(session)
                        }
                    }
                } else {
                    activeClaudeStatusMeta(session)
                }
            }
            Spacer(minLength: 6)
            if openingSessionId == session.sessionId {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: "terminal")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.inkTertiary)
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }

    private func activeClaudeStatusMeta(_ session: ClaudeActiveSession) -> some View {
        HStack(spacing: 5) {
            Text(claudeStatusLabel(session.status))
                .font(Theme.caption(12))
                .foregroundStyle(Theme.inkSecondary)
            Text("·")
                .font(Theme.caption(12))
                .foregroundStyle(Theme.inkTertiary)
            Text(shortDirName(session.cwd))
                .font(Theme.geistMono(11.5))
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(1)
        }
    }

    private func claudeStatusColor(_ status: String) -> Color {
        switch status {
        case "running", "busy": return Theme.live
        case "starting", "blocked": return Theme.warn
        case "error": return Theme.danger
        default: return Theme.inkTertiary.opacity(0.45)
        }
    }

    private func claudeStatusLabel(_ status: String) -> String {
        switch status {
        case "running", "busy": return "运行中"
        case "starting": return "启动中"
        case "blocked": return "等待确认"
        case "idle": return "空闲"
        case "interrupted": return "已打断"
        default: return status
        }
    }

    private func liveTerminalRow(_ terminal: TerminalInfo) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Theme.live)
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 3) {
                Text(terminalDisplayTitle(terminal))
                    .font(Theme.rowTitle(15))
                    .tracking(-0.15)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text("\(shortDirName(terminal.cwd)) · \(terminal.cols)×\(terminal.rows)")
                    .font(Theme.geistMono(11.5))
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.inkTertiary)
        }
        .padding(.vertical, 3)
    }

    private func historyRow(_ item: TerminalHistoryInfo, index: Int) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Circle()
                .fill(Theme.inkTertiary.opacity(0.45))
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.displayTitle)
                    .font(Theme.rowTitle(15))
                    .tracking(-0.15)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Text(shortDirName(item.cwd))
                        .font(Theme.geistMono(11.5))
                        .foregroundStyle(Theme.inkSecondary)
                        .lineLimit(1)
                    Text("·")
                        .font(Theme.caption(11.5))
                        .foregroundStyle(Theme.inkTertiary)
                    Text(item.relativeClosedDate)
                        .font(Theme.caption(11.5))
                        .monospacedDigit()
                        .foregroundStyle(Theme.inkTertiary)
                }
            }
            Spacer(minLength: 6)
            Button {
                reopen(item)
            } label: {
                Text("重新打开")
            }
            .buttonStyle(MonolithSecondaryButtonStyle(compact: true, pill: true))
            .accessibilityIdentifier("reopenHistoryButton-\(index)")
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("terminalHistoryRow-\(index)")
        .contextMenu {
            Button {
                reopen(item)
            } label: {
                Label("重新打开", systemImage: "arrow.clockwise")
            }
            Button {
                beginRename(id: item.sessionId, title: item.title)
            } label: {
                Label("重命名", systemImage: "pencil")
            }
            Button(role: .destructive) {
                deleteHistory(item.sessionId)
            } label: {
                Label("删除记录", systemImage: "trash")
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                deleteHistory(item.sessionId)
            } label: {
                Label("删除", systemImage: "trash")
            }
            Button {
                beginRename(id: item.sessionId, title: item.title)
            } label: {
                Label("重命名", systemImage: "pencil")
            }
            .tint(.blue)
        }
    }

    private func emptyRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(Theme.inkTertiary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Theme.subhead(14, weight: .medium))
                    .foregroundStyle(Theme.inkSecondary)
                Text(subtitle)
                    .font(Theme.caption(12))
                    .foregroundStyle(Theme.inkTertiary)
            }
            Spacer()
        }
        .padding(.vertical, 4)
    }

    private func shortDirName(_ path: String) -> String {
        let dir = URL(fileURLWithPath: path).lastPathComponent
        return dir.isEmpty ? path : dir
    }

    /// Title passed to the terminal page: custom title when set, otherwise the directory name
    /// (the host's default title is the shell basename, which is not meaningful to the user).
    private func terminalRouteTitle(_ terminal: TerminalInfo) -> String {
        let dir = URL(fileURLWithPath: terminal.cwd).lastPathComponent
        let shellDefaults: Set<String> = ["zsh", "bash", "sh", "fish", "shell"]
        if terminal.title.isEmpty || shellDefaults.contains(terminal.title) {
            return dir.isEmpty ? "终端" : dir
        }
        return terminal.title
    }

    private func terminalDisplayTitle(_ terminal: TerminalInfo) -> String {
        let dir = URL(fileURLWithPath: terminal.cwd).lastPathComponent
        if terminal.title.isEmpty { return dir.isEmpty ? "终端" : dir }
        return dir.isEmpty ? terminal.title : "\(terminal.title) · \(dir)"
    }

    // MARK: - Actions

    private func beginRename(id: String, title: String) {
        renameText = title
        renameTarget = RenameTarget(id: id)
    }

    private func commitRename() {
        guard let target = renameTarget else { return }
        let title = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        renameTarget = nil
        guard !title.isEmpty else { return }
        Task {
            do {
                _ = try await model.request("terminal.rename", ["sessionId": target.id, "title": title], timeout: 10)
                await model.refreshSessions()
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func requestClaudeTerminal(_ session: ClaudeActiveSession) {
        if session.requiresBackgroundConversion {
            guidanceSession = session
        } else {
            openClaudeTerminal(session)
        }
    }

    private func openClaudeTerminal(_ session: ClaudeActiveSession) {
        guard openingSessionId == nil else { return }
        openingSessionId = session.sessionId
        Task {
            defer { openingSessionId = nil }
            do {
                let opened = try await model.openClaudeSessionInTerminal(sessionId: session.sessionId, fork: false)
                openedTerminal = TerminalRouteRef(id: opened.sessionId, title: opened.title)
                await model.refreshSessions()
            } catch {
                if let hostError = error as? HostError, hostError.serverCode == "background_required" {
                    guidanceSession = session
                } else {
                    errorMessage = HostError.userMessage(for: error)
                }
            }
        }
    }

    private func killTerminal(_ id: String) {
        Task {
            _ = try? await model.request("terminal.kill", ["sessionId": id], timeout: 10)
            await model.refreshSessions()
        }
    }

    private func deleteHistory(_ id: String) {
        Task {
            _ = try? await model.request("terminal.history.delete", ["sessionId": id], timeout: 10)
            await model.refreshSessions()
        }
    }

    private func clearHistory() {
        Task {
            do {
                _ = try await model.request("terminal.history.clear", [:], timeout: 10)
                await model.refreshSessions()
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func reopen(_ item: TerminalHistoryInfo) {
        Task {
            do {
                let response = try await model.request("terminal.create", [
                    "cwd": item.cwd,
                    "cols": 80,
                    "rows": 24,
                ], timeout: 15)
                if let sessionId = response["sessionId"] as? String {
                    let dir = URL(fileURLWithPath: item.cwd).lastPathComponent
                    openedTerminal = TerminalRouteRef(id: sessionId, title: dir.isEmpty ? item.displayTitle : dir)
                    await model.refreshSessions()
                } else {
                    errorMessage = "重新打开失败：服务器未返回会话 ID"
                }
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
