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

    private var liveTerminals: [TerminalInfo] {
        model.sessionList?.liveTerminals ?? []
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
                            Image(systemName: "wifi.exclamationmark").foregroundStyle(.orange)
                        } else {
                            ProgressView()
                        }
                        Text(model.state.label)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if let machine = model.activeMachine {
                            Button("重连") { model.connect(machine) }
                                .font(.footnote)
                        }
                    }
                }
            }

            Section {
                if liveTerminals.isEmpty {
                    emptyRow(icon: "terminal", title: "没有运行中的终端", subtitle: "点右上角 + 新建一个终端会话")
                } else {
                    ForEach(liveTerminals) { terminal in
                        Button {
                            openedTerminal = TerminalRouteRef(id: terminal.sessionId, title: terminalDisplayTitle(terminal))
                        } label: {
                            liveTerminalRow(terminal)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("terminalRow-\(terminal.sessionId)")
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
                HStack {
                    Text("运行中的终端")
                    Spacer()
                    if !liveTerminals.isEmpty {
                        Text("\(liveTerminals.count)")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                if historyItems.isEmpty {
                    emptyRow(icon: "clock.arrow.circlepath", title: "暂无历史终端", subtitle: "结束或退出的终端会保留在这里，随时重新打开")
                } else {
                    ForEach(Array(historyItems.enumerated()), id: \.element.id) { index, item in
                        historyRow(item, index: index)
                    }
                }
            } header: {
                HStack {
                    Text("历史终端")
                    Spacer()
                    if !historyItems.isEmpty {
                        Text("\(historyItems.count)")
                            .foregroundStyle(.secondary)
                    }
                }
            } footer: {
                if !historyItems.isEmpty {
                    Text("历史记录保存在电脑端 ~/.code-remote/terminals.json。「重新打开」会在同一目录启动一个新的终端会话。")
                        .font(.caption2)
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { await model.refreshSessions() }
        .navigationTitle("终端")
        .navigationBarTitleDisplayMode(.inline)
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
                    }
                    .accessibilityIdentifier("terminalManagerMenuButton")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showNewTerminal = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityIdentifier("addTerminalButton")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let tabSelection {
                FloatingTabBar(selection: tabSelection)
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

    // MARK: - Rows

    private func liveTerminalRow(_ terminal: TerminalInfo) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Color.green)
                .frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 3) {
                Text(terminalDisplayTitle(terminal))
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text("\(terminal.cwd) · \(terminal.cols)×\(terminal.rows)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 3)
    }

    private func historyRow(_ item: TerminalHistoryInfo, index: Int) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "terminal")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 30)
                .background(Color(.tertiarySystemFill))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.displayTitle)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(item.cwd)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("\(item.reasonLabel) · \(item.relativeClosedDate)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 6)
            Button {
                reopen(item)
            } label: {
                Text("重新打开")
                    .font(.footnote.weight(.medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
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
                .font(.title3)
                .foregroundStyle(.tertiary)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
        }
        .padding(.vertical, 4)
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
