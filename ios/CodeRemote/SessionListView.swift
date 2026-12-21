import SwiftUI

enum AppRoute: Hashable {
    case claudeActive(sessionId: String, cwd: String, title: String, managed: Bool, initialPrompt: String?)
    case claudeHistory(sessionId: String, cwd: String?, title: String)
    case terminal(sessionId: String, title: String)
}

private enum SessionAlert: Identifiable {
    case busy(ClaudeActiveSession)
    case error(String)

    var id: String {
        switch self {
        case .busy(let session): return "busy-\(session.sessionId)"
        case .error(let message): return "error-\(message)"
        }
    }
}

struct SessionListView: View {
    @EnvironmentObject var model: AppModel
    @Binding var selectedTab: MainTab
    @State private var path: [AppRoute] = []
    @State private var searchText = ""
    @State private var showNewClaude = false
    @State private var alert: SessionAlert?
    @State private var openingSessionId: String?

    private var activeSessions: [ClaudeActiveSession] {
        model.sessionList?.claudeActive ?? []
    }

    private var historySessions: [ClaudeHistorySession] {
        let activeIds = Set(activeSessions.map(\.sessionId))
        let all = (model.sessionList?.claudeHistory ?? [])
            .filter { !activeIds.contains($0.sessionId) }
            .sorted { $0.lastModified > $1.lastModified }
        guard !searchText.trimmingCharacters(in: .whitespaces).isEmpty else { return all }
        let query = searchText.lowercased()
        return all.filter { $0.title.lowercased().contains(query) || ($0.cwd ?? "").lowercased().contains(query) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if model.state != .connected {
                    connectionBanner
                }

                Section {
                    if activeSessions.isEmpty {
                        emptyRow("没有活跃的 Claude 会话", icon: "bubble.left.and.bubble.right")
                    } else {
                        ForEach(activeSessions) { session in
                            HStack(spacing: 8) {
                                Button {
                                    path.append(.claudeActive(sessionId: session.sessionId, cwd: session.cwd, title: session.title, managed: session.managed, initialPrompt: nil))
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
                                            } else {
                                                Image(systemName: "terminal")
                                                    .font(.footnote.weight(.semibold))
                                            }
                                        }
                                        .foregroundStyle(.blue)
                                        .frame(width: 34, height: 34)
                                        .background(Color.accentColor.opacity(0.12))
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(openingSessionId != nil)
                                    .accessibilityIdentifier("openSessionTerminalButton-\(session.sessionId)")
                                    .accessibilityLabel("在终端中继续")
                                }
                            }
                        }
                    }
                } header: {
                    sectionHeader("活跃 Claude 会话", count: activeSessions.count)
                }

                Section {
                    if historySessions.isEmpty {
                        emptyRow(model.isRefreshing ? "加载中…" : "没有历史会话", icon: "clock.arrow.circlepath")
                    } else {
                        ForEach(Array(historySessions.enumerated()), id: \.element.id) { index, session in
                            Button {
                                path.append(.claudeHistory(sessionId: session.sessionId, cwd: session.cwd, title: session.title))
                            } label: {
                                historyRow(session)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("historyClaudeRow-\(index)")
                        }
                    }
                } header: {
                    sectionHeader("历史会话", count: historySessions.count)
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $searchText, prompt: "搜索历史会话")
            .refreshable { await model.refreshSessions() }
            .navigationTitle(model.activeMachine?.displayName ?? "会话")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showNewClaude = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityIdentifier("addSessionButton")
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                FloatingTabBar(selection: $selectedTab)
            }
            .navigationDestination(for: AppRoute.self) { route in
                switch route {
                case .claudeActive(let sessionId, let cwd, let title, let managed, let initialPrompt):
                    ClaudeChatView(
                        sessionId: sessionId,
                        cwd: cwd,
                        title: title,
                        openOnAppear: !managed,
                        initialPrompt: initialPrompt
                    )
                case .claudeHistory(let sessionId, let cwd, let title):
                    ClaudeChatView(
                        sessionId: sessionId,
                        cwd: cwd,
                        title: title,
                        openOnAppear: true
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
                    path.append(.claudeActive(sessionId: sessionId, cwd: cwd, title: title.isEmpty ? "Claude" : title, managed: true, initialPrompt: prompt))
                }
                .environmentObject(model)
            }
            .alert(item: $alert) { item in
                switch item {
                case .busy(let session):
                    return Alert(
                        title: Text("会话仍在电脑上运行"),
                        message: Text("继续操作可能在两端并发写入同一会话。建议先在电脑端退出该会话，或将手机端作为唯一输入端。"),
                        primaryButton: .default(Text("继续进入终端")) { openTerminal(session) },
                        secondaryButton: .cancel(Text("取消"))
                    )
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

    // MARK: - Terminal continuation

    private func requestTerminal(_ session: ClaudeActiveSession) {
        if !session.isBackground && ["running", "busy", "starting"].contains(session.status) {
            alert = .busy(session)
        } else {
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
                alert = .error((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            }
        }
    }

    private var connectionBanner: some View {
        Section {
            HStack(spacing: 10) {
                if case .failed = model.state {
                    Image(systemName: "wifi.exclamationmark")
                        .foregroundStyle(.orange)
                } else {
                    ProgressView()
                }
                Text(model.state.label)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                if let machine = model.activeMachine {
                    Button("重连") {
                        model.connect(machine)
                    }
                    .font(.footnote)
                }
            }
        }
    }

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            if count > 0 {
                Text("\(count)")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func activeRow(_ session: ClaudeActiveSession) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(statusColor(session.status))
                .frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 3) {
                Text(session.title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                    .foregroundStyle(.primary)
                Text(session.cwd)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(sessionStatusLabel(session.status))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(session.sourceLabel)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color(.tertiarySystemFill))
                    .clipShape(Capsule())
            }
        }
        .padding(.vertical, 2)
    }

    private func historyRow(_ session: ClaudeHistorySession) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "bubble.left")
                .foregroundStyle(.blue)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(session.title)
                    .font(.body.weight(.medium))
                    .lineLimit(2)
                    .foregroundStyle(.primary)
                HStack(spacing: 6) {
                    if let cwd = session.cwd, !cwd.isEmpty {
                        Text(URL(fileURLWithPath: cwd).lastPathComponent)
                    }
                    Text("·")
                    Text(session.relativeDate)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }

    private func emptyRow(_ text: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(.tertiary)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "running", "busy": return .green
        case "starting": return .yellow
        case "idle": return .blue
        case "blocked": return .orange
        case "error": return .red
        default: return .gray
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
