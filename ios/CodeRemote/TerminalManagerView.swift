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
    @EnvironmentObject var attention: AttentionCenter
    var tabSelection: Binding<MainTab>? = nil

    @State private var openedTerminal: TerminalRouteRef?
    @State private var showNewTerminal = false
    @State private var renameTarget: RenameTarget?
    @State private var renameText = ""
    @State private var showClearConfirm = false
    @State private var errorMessage: String?
    @State private var didAppear = false

    private var liveTerminals: [TerminalInfo] {
        model.sessionList?.liveTerminals ?? []
    }

    private var externalActiveClaudeCount: Int {
        (model.sessionList?.claudeActive ?? []).filter { !$0.managed }.count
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

            Section {
                if liveTerminals.isEmpty {
                    emptyRow(icon: "terminal", title: "没有运行中的终端", subtitle: tabSelection == nil ? "点右上角 + 新建普通终端" : "点右下角 + 新建普通终端")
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
                    emptyRow(icon: "clock.arrow.circlepath", title: "暂无历史终端", subtitle: "结束或退出的终端记录会保留在这里，可随时在原目录重新打开新 Shell")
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
                    Text("仅保存目录与记录，不恢复原进程输出；「重新打开」会在原目录启动新的普通 Shell。历史记录保存在电脑端 ~/.code-remote/terminals.json。")
                        .font(Theme.caption(11.5))
                        .accessibilityIdentifier("terminalHistoryReopenNote")
                }
            }

            if externalActiveClaudeCount > 0 {
                Section {
                    if let tabSelection {
                        Button {
                            tabSelection.wrappedValue = .sessions
                        } label: {
                            crossTabGuidanceRow(interactive: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("terminalGoToSessionsButton")
                        .accessibilityLabel("前往会话标签页查看或接管电脑上的 Claude 会话")
                        .listRowBackground(Theme.surface)
                    } else {
                        crossTabGuidanceRow(interactive: false)
                            .listRowBackground(Theme.surface)
                    }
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
                    sessionBadge: attention.badge,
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

    private func liveTerminalRow(_ terminal: TerminalInfo) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Theme.live)
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 4) {
                Text(terminalDisplayTitle(terminal))
                    .font(Theme.rowTitle(15))
                    .tracking(-0.15)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                let meta = "\(shortDirName(terminal.cwd)) · \(terminal.cols)×\(terminal.rows)"
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        runningTerminalKindBadge(terminal)
                        Text(meta)
                            .font(Theme.geistMono(11.5))
                            .monospacedDigit()
                            .foregroundStyle(Theme.inkSecondary)
                            .lineLimit(1)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        runningTerminalKindBadge(terminal)
                        Text(meta)
                            .font(Theme.geistMono(11.5))
                            .monospacedDigit()
                            .foregroundStyle(Theme.inkSecondary)
                            .lineLimit(1)
                    }
                }
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.inkTertiary)
        }
        .padding(.vertical, 3)
    }

    private func runningTerminalKindBadge(_ terminal: TerminalInfo) -> some View {
        let takeover = terminal.isClaudeTakeover
        return Text(takeover ? "Claude 接管" : "普通终端")
            .font(Theme.geist(10.5, weight: .medium, relativeTo: .footnote))
            .foregroundStyle(takeover ? Theme.accent : Theme.inkSecondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                takeover ? Theme.accentSoft : Color.clear,
                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(takeover ? Color.clear : Theme.borderStrong, lineWidth: 0.8)
            )
    }

    private func historyTakeoverBadge() -> some View {
        Text("原 Claude 接管")
            .font(Theme.geist(10.5, weight: .medium, relativeTo: .footnote))
            .foregroundStyle(Theme.inkTertiary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }

    private func crossTabGuidanceRow(interactive: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("电脑上有 \(externalActiveClaudeCount) 个活跃 Claude 会话")
                    .font(Theme.subhead(13.5, weight: .medium))
                    .foregroundStyle(Theme.ink)
                Text(interactive ? "前往「会话」查看或接管 →" : "电脑上的 Claude 会话请在「会话」页查看与接管。")
                    .font(Theme.caption(12))
                    .foregroundStyle(interactive ? Theme.inkSecondary : Theme.inkTertiary)
            }
            Spacer(minLength: 6)
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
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
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) {
                        if item.wasClaudeTakeover { historyTakeoverBadge() }
                        historyMetaText(item)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        if item.wasClaudeTakeover { historyTakeoverBadge() }
                        historyMetaText(item)
                    }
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
            .accessibilityLabel("在原目录重新打开为新的普通 Shell")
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

    private func historyMetaText(_ item: TerminalHistoryInfo) -> some View {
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
        if let takeoverTitle = terminal.claudeTakeoverTitle, !takeoverTitle.isEmpty {
            return takeoverTitle
        }
        if terminal.title.isEmpty || Self.shellDefaultTitles.contains(terminal.title) {
            return dir.isEmpty ? "终端" : dir
        }
        return terminal.title
    }

    private func terminalDisplayTitle(_ terminal: TerminalInfo) -> String {
        let dir = URL(fileURLWithPath: terminal.cwd).lastPathComponent
        if let takeoverTitle = terminal.claudeTakeoverTitle, !takeoverTitle.isEmpty {
            return takeoverTitle
        }
        if terminal.title.isEmpty { return dir.isEmpty ? "终端" : dir }
        if Self.shellDefaultTitles.contains(terminal.title) {
            return dir.isEmpty ? terminal.title : "\(terminal.title) · \(dir)"
        }
        return terminal.title
    }

    private static let shellDefaultTitles: Set<String> = ["zsh", "bash", "sh", "fish", "shell"]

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
