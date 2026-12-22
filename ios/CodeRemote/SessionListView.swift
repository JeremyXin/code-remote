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
    @State private var showMachineSheet = false
    @State private var alert: SessionAlert?
    @State private var openingSessionId: String?

    private var activeSessions: [ClaudeActiveSession] {
        model.sessionList?.claudeActive ?? []
    }

    private var runningCount: Int {
        activeSessions.filter { ["running", "busy", "starting"].contains($0.status) }.count
    }

    private var blockedSession: ClaudeActiveSession? {
        activeSessions.first { $0.status == "blocked" }
    }

    private var liveTerminalCount: Int {
        model.sessionList?.liveTerminals.count ?? 0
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
                } else {
                    liveStatusSection
                }

                Section {
                    if activeSessions.isEmpty {
                        emptyRow("没有活跃的 Claude 会话", icon: "bubble.left.and.bubble.right")
                    } else {
                        ForEach(activeSessions) { session in
                            HStack(spacing: 10) {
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
                                        .foregroundStyle(Theme.ink)
                                        .frame(width: 36, height: 36)
                                        .background(Theme.surfaceSecondary)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(Theme.border, lineWidth: 0.7)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(openingSessionId != nil)
                                    .accessibilityIdentifier("openSessionTerminalButton-\(session.sessionId)")
                                    .accessibilityLabel("在终端中继续")
                                }
                            }
                            .listRowBackground(Theme.surface)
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
                            .listRowBackground(Theme.surface)
                        }
                    }
                } header: {
                    sectionHeader("历史会话", count: historySessions.count)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Theme.canvas)
            .searchable(text: $searchText, prompt: "搜索历史会话")
            .refreshable { await model.refreshSessions() }
            .navigationTitle("会话")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showMachineSheet = true
                    } label: {
                        Image(systemName: "desktopcomputer")
                            .font(.body.weight(.medium))
                            .foregroundStyle(Theme.ink)
                    }
                    .accessibilityIdentifier("machineSwitcherButton")
                    .accessibilityLabel("切换电脑")
                }
            }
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
            .sheet(isPresented: $showMachineSheet) {
                MachineSwitcherSheet()
                    .environmentObject(model)
                    .presentationDetents([.medium])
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

    // MARK: - Live Status Card

    private var liveStatusSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 8) {
                    Button {
                        showMachineSheet = true
                    } label: {
                        HStack(spacing: 8) {
                            BrandMarkView(size: 22, cornerRadius: 6)
                            Text(model.activeMachine?.displayName ?? "本机电脑")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                            Circle()
                                .fill(Theme.live)
                                .frame(width: 6.5, height: 6.5)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Theme.inkTertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 6)
                    Text("\(activeSessions.count) 活跃")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.inkSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Theme.surfaceSecondary, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 0.6))
                }

                if let blocked = blockedSession {
                    HStack(spacing: 10) {
                        Image(systemName: "hand.raised.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.warn)
                            .frame(width: 30, height: 30)
                            .background(Theme.warnSoft)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(blocked.title)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                            Text("等待确认 · \(URL(fileURLWithPath: blocked.cwd).lastPathComponent)")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(Theme.inkSecondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Button("进入") {
                            if blocked.managed {
                                path.append(.claudeActive(sessionId: blocked.sessionId, cwd: blocked.cwd, title: blocked.title, managed: true, initialPrompt: nil))
                            } else {
                                requestTerminal(blocked)
                            }
                        }
                        .buttonStyle(MonolithPrimaryButtonStyle(compact: true))
                        .accessibilityIdentifier("liveCardOpenBlockedButton")
                    }
                    .padding(9)
                    .background(Theme.surfaceSecondary.opacity(0.7))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Theme.border, lineWidth: 0.6)
                    )
                }

                HStack(spacing: 12) {
                    statusSummaryChip(color: Theme.live, text: "\(runningCount) 运行中")
                    if liveTerminalCount > 0 {
                        statusSummaryChip(color: Theme.inkSecondary, text: "\(liveTerminalCount) 终端")
                    }
                    Spacer()
                    Button {
                        withAnimation(.snappy(duration: 0.25)) {
                            selectedTab = .terminals
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "terminal")
                                .font(.system(size: 10, weight: .bold))
                            Text("终端")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        }
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Theme.surfaceSecondary, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 0.6))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("liveCardQuickTerminalButton")
                }
            }
            .padding(.vertical, 4)
            .listRowBackground(Theme.surface)
        }
    }

    private func statusSummaryChip(color: Color, text: String) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(text)
                .font(.caption)
                .foregroundStyle(Theme.inkSecondary)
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
                        .foregroundStyle(Theme.warn)
                } else {
                    ProgressView()
                }
                Text(model.state.label)
                    .font(.footnote)
                    .foregroundStyle(Theme.inkSecondary)
                Spacer()
                if let machine = model.activeMachine {
                    Button("重连") {
                        model.connect(machine)
                    }
                    .buttonStyle(MonolithSecondaryButtonStyle(compact: true))
                }
            }
            .listRowBackground(Theme.surface)
        }
    }

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            if count > 0 {
                Text("\(count)")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Theme.inkTertiary)
            }
        }
    }

    private func activeRow(_ session: ClaudeActiveSession) -> some View {
        HStack(spacing: 11) {
            Circle()
                .fill(statusColor(session.status))
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 3) {
                Text(session.title)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                    .foregroundStyle(Theme.ink)
                Text(session.cwd)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 6) {
                    Text(sessionStatusLabel(session.status))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(statusPillForeground(session.status))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(statusPillBackground(session.status), in: Capsule())
                    Text(session.sourceLabel)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.inkSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Theme.surfaceSecondary, in: Capsule())
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 4)
        }
        .padding(.vertical, 3)
    }

    private func historyRow(_ session: ClaudeHistorySession) -> some View {
        HStack(spacing: 12) {
            MonochromeIconBadge(systemName: "bubble.left")
            VStack(alignment: .leading, spacing: 3) {
                Text(session.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .foregroundStyle(Theme.ink)
                HStack(spacing: 5) {
                    if let cwd = session.cwd, !cwd.isEmpty {
                        Text(URL(fileURLWithPath: cwd).lastPathComponent)
                            .font(.system(.caption2, design: .monospaced))
                    }
                    Text("·")
                    Text(session.relativeDate)
                }
                .font(.caption)
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.inkTertiary)
        }
        .padding(.vertical, 3)
    }

    private func emptyRow(_ text: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(Theme.inkTertiary)
            Text(text)
                .font(.footnote)
                .foregroundStyle(Theme.inkSecondary)
        }
        .padding(.vertical, 4)
        .listRowBackground(Theme.surface)
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "running", "busy": return Theme.live
        case "starting", "blocked": return Theme.warn
        case "idle": return Theme.inkTertiary
        case "error": return Theme.danger
        default: return Theme.inkTertiary
        }
    }

    private func statusPillForeground(_ status: String) -> Color {
        switch status {
        case "running", "busy": return Theme.accent
        case "blocked", "starting": return Theme.warn
        case "error": return Theme.danger
        default: return Theme.inkSecondary
        }
    }

    private func statusPillBackground(_ status: String) -> Color {
        switch status {
        case "running", "busy": return Theme.accentSoft
        case "blocked", "starting": return Theme.warnSoft
        case "error": return Theme.danger.opacity(0.12)
        default: return Theme.surfaceSecondary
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

/// Quick machine switcher presented from the Sessions header pill.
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
                                MonochromeIconBadge(systemName: "desktopcomputer", highlighted: isCurrent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(machine.displayName)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(Theme.ink)
                                    Text(isCurrent ? "\(model.state.label) · \(machine.workspace)" : machine.workspace)
                                        .font(.system(.caption2, design: .monospaced))
                                        .foregroundStyle(Theme.inkSecondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                if isCurrent {
                                    Image(systemName: "checkmark")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Section {
                    Button {
                        showAddMachine = true
                    } label: {
                        HStack(spacing: 12) {
                            MonochromeIconBadge(systemName: "qrcode.viewfinder", highlighted: true)
                            Text("配对新电脑…")
                                .font(.body.weight(.medium))
                                .foregroundStyle(Theme.ink)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.inkTertiary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Theme.canvas)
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
