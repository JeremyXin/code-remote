import SwiftUI
import UIKit

struct PermissionRequestItem: Identifiable, Equatable {
    let requestId: String
    let toolName: String
    let inputText: String
    let sessionId: String
    var id: String { requestId }
}

/// One visible assistant text segment inside a turn (tool calls/results are intentionally omitted).
struct AssistantSegment: Identifiable, Equatable {
    let id: UUID
    var remoteId: String?
    var text: String

    init(id: UUID = UUID(), remoteId: String? = nil, text: String) {
        self.id = id
        self.remoteId = remoteId
        self.text = text
    }
}

/// A conversation turn organized as user prompt → ordered assistant prose segments.
struct ChatTurn: Identifiable, Equatable {
    let id: UUID
    var userRemoteId: String?
    var userText: String?
    var segments: [AssistantSegment]
    var errorText: String?

    init(
        id: UUID = UUID(),
        userRemoteId: String? = nil,
        userText: String? = nil,
        segments: [AssistantSegment] = [],
        errorText: String? = nil
    ) {
        self.id = id
        self.userRemoteId = userRemoteId
        self.userText = userText
        self.segments = segments
        self.errorText = errorText
    }
}

private struct ChatBottomAnchorKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct ClaudeChatView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var attention: AttentionCenter
    let sourceSessionId: String
    let title: String
    let openOnAppear: Bool
    let initialCwd: String?
    let initialPrompt: String?
    let externalStatus: String?
    let isExternalBackground: Bool
    let onOpenTerminal: ((String, String) -> Void)?

    @State private var sessionId: String
    @State private var turns: [ChatTurn] = []
    @State private var streamingText = ""
    @State private var status = "starting"
    @State private var pending: [PermissionRequestItem] = []
    @State private var inputText = ""
    @State private var subscriptionId: UUID?
    @State private var historyLoaded = false
    @State private var bufferedEvents: [[String: Any]] = []
    @State private var isPreparing = false
    @State private var isReadOnlyExternal = false
    @State private var isForkedBranch = false
    @State private var forkBoundaryTurnId: UUID?
    @State private var isForking = false
    @State private var isOpeningTerminal = false
    @State private var guidanceSession: ClaudeActiveSession?
    @State private var copiedResumeCommand = false
    @State private var errorMessage: String?
    @State private var permissionMode = UserDefaults.standard.string(forKey: "settings.defaultPermissionMode") ?? "default"

    @State private var historyHasMore = false
    @State private var historyBefore: String?
    @State private var isLoadingEarlier = false
    @State private var legacyTruncated = false
    @State private var historyLoadFailed = false
    @State private var initialPromptEchoConsumed = false
    @State private var hiddenToolCount = 0
    @State private var sourceMessageCount = 0
    @State private var snapshotLoadedAt: Date?
    @State private var isRefreshingSnapshot = false
    @State private var isNearBottom = true
    @State private var hasCompletedInitialScroll = false

    private let quickModes: [(id: String, label: String)] = [
        ("default", "默认审批"),
        ("acceptEdits", "自动编辑"),
        ("plan", "仅规划"),
    ]

    init(
        sessionId: String,
        cwd: String?,
        title: String,
        openOnAppear: Bool,
        initialPrompt: String? = nil,
        externalStatus: String? = nil,
        isExternalBackground: Bool = false,
        onOpenTerminal: ((String, String) -> Void)? = nil
    ) {
        self.sourceSessionId = sessionId
        self.title = title
        self.openOnAppear = openOnAppear
        self.initialCwd = cwd
        self.initialPrompt = initialPrompt
        self.externalStatus = externalStatus
        self.isExternalBackground = isExternalBackground
        self.onOpenTerminal = onOpenTerminal
        _sessionId = State(initialValue: sessionId)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(Theme.warn)
                    Text(errorMessage)
                        .font(Theme.caption(12))
                        .foregroundStyle(Theme.ink)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(Theme.warnSoft)
            }

            GeometryReader { outer in
                ScrollViewReader { proxy in
                    ZStack(alignment: .bottomTrailing) {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                if historyHasMore {
                                    loadEarlierRow(proxy: proxy)
                                } else if legacyTruncated {
                                    truncationNotice
                                }

                                let lastTurnId = turns.last?.id
                                ForEach(turns) { turn in
                                    turnView(turn, isLastTurn: turn.id == lastTurnId)
                                        .id(turn.id)
                                    if isForkedBranch, forkBoundaryTurnId == turn.id {
                                        forkDivider
                                    }
                                }
                                if isForkedBranch, forkBoundaryTurnId == nil, turns.isEmpty {
                                    forkDivider
                                }
                                if turns.isEmpty && !streamingText.isEmpty {
                                    MarkdownRenderView(text: streamingText, isStreaming: true)
                                        .padding(.bottom, 12)
                                }

                                if showEmptyState {
                                    emptyStateView
                                }

                                if !pending.isEmpty {
                                    ForEach(pending) { request in
                                        permissionCard(request)
                                            .padding(.bottom, 12)
                                    }
                                }

                                bottomAnchor
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 14)
                        }
                        .coordinateSpace(name: "chatScroll")
                        .onPreferenceChange(ChatBottomAnchorKey.self) { maxY in
                            // maxY is the bottom anchor's position in the viewport; when it sits
                            // near or above the viewport bottom (short content or scrolled down),
                            // the reader is following the latest message.
                            let distance = maxY - outer.size.height
                            let near = distance < 90
                            if near != isNearBottom {
                                isNearBottom = near
                            }
                        }
                        .scrollDismissesKeyboard(.interactively)
                        .onChange(of: turns.count) { _, _ in
                            if isNearBottom || !hasCompletedInitialScroll {
                                scrollToBottom(proxy, animated: hasCompletedInitialScroll)
                                hasCompletedInitialScroll = true
                            }
                        }
                        .onChange(of: streamingText.count) { _, _ in
                            if isNearBottom {
                                scrollToBottom(proxy, animated: false)
                            }
                        }
                        .onChange(of: pending.count) { _, _ in
                            if isNearBottom {
                                scrollToBottom(proxy, animated: true)
                            }
                        }

                        if showJumpToLatest {
                            jumpToLatestButton(proxy: proxy)
                        }
                    }
                }
            }

            if isReadOnlyExternal {
                externalSessionActionBar
            } else {
                inputBar
            }
        }
        .background(Theme.canvas)
        .navigationTitle(title.isEmpty ? "Claude" : title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 10) {
                    statusBadge
                    if isForkedBranch {
                        Menu {
                            Button {
                                copyResumeCommand()
                            } label: {
                                Label(
                                    copiedResumeCommand ? "已复制续接命令" : "复制 PC 续接命令",
                                    systemImage: copiedResumeCommand ? "checkmark" : "doc.on.doc"
                                )
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .font(.system(size: 16, weight: .regular))
                                .foregroundStyle(Theme.ink)
                        }
                        .accessibilityIdentifier("chatBranchMenuButton")
                    }
                }
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { hideKeyboard() }
                    .accessibilityIdentifier("chatKeyboardDoneButton")
            }
        }
        .onAppear {
            guard subscriptionId == nil else { return }
            attention.beginViewingChat(sessionId)
            attention.markRead(sessionId: sessionId)
            subscriptionId = model.subscribe { event in
                handleIncomingEvent(event)
            }
            Task { await prepare() }
        }
        .onDisappear {
            attention.endViewingChat(sessionId)
            if let id = subscriptionId {
                model.unsubscribe(id)
                subscriptionId = nil
            }
        }
        .onChange(of: sessionId) { oldId, newId in
            guard oldId != newId else { return }
            attention.endViewingChat(oldId)
            attention.beginViewingChat(newId)
            attention.markRead(sessionId: newId)
        }
        .sheet(item: $guidanceSession) { session in
            BackgroundConvertSheet(session: session) { termId, termTitle in
                onOpenTerminal?(termId, termTitle)
            }
            .environmentObject(model)
        }
    }

    // MARK: - Scroll helpers

    private var bottomAnchor: some View {
        Color.clear
            .frame(height: 1)
            .id("chatBottom")
            .background(
                GeometryReader { geo in
                    Color.clear.preference(
                        key: ChatBottomAnchorKey.self,
                        value: geo.frame(in: .named("chatScroll")).maxY
                    )
                }
            )
    }

    private var showJumpToLatest: Bool {
        !isNearBottom && (!turns.isEmpty || !streamingText.isEmpty)
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool) {
        if animated {
            withAnimation(.easeOut(duration: 0.2)) {
                proxy.scrollTo("chatBottom", anchor: .bottom)
            }
        } else {
            proxy.scrollTo("chatBottom", anchor: .bottom)
        }
    }

    private func jumpToLatestButton(proxy: ScrollViewProxy) -> some View {
        Button {
            isNearBottom = true
            scrollToBottom(proxy, animated: true)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.down")
                    .font(.system(size: 11, weight: .semibold))
                Text("回到最新")
                    .font(Theme.caption(12, weight: .medium))
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 13)
            .frame(minHeight: 44)
            .background(Theme.surface, in: Capsule(style: .continuous))
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 0.8)
            )
            .shadow(color: Color.black.opacity(0.1), radius: 10, x: 0, y: 4)
        }
        .buttonStyle(.plain)
        .padding(.trailing, 16)
        .padding(.bottom, 12)
        .accessibilityIdentifier("jumpToLatestButton")
        .accessibilityLabel("回到最新消息")
    }

    // MARK: - History chrome

    private func loadEarlierRow(proxy: ScrollViewProxy) -> some View {
        HStack {
            Spacer()
            Button {
                loadEarlier(proxy: proxy)
            } label: {
                HStack(spacing: 6) {
                    if isLoadingEarlier {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text(isLoadingEarlier ? "加载中…" : "加载更早")
                        .font(Theme.subhead(13, weight: .medium))
                        .foregroundStyle(Theme.inkSecondary)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isLoadingEarlier)
            .accessibilityIdentifier("loadEarlierButton")
            Spacer()
        }
        .padding(.bottom, 8)
    }

    private var truncationNotice: some View {
        Text("已加载最近记录，更早的对话可能未包含")
            .font(Theme.caption(11.5))
            .foregroundStyle(Theme.inkTertiary)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 10)
            .accessibilityIdentifier("chatTruncationNotice")
    }

    // MARK: - Status & Branch Chrome

    private var statusBadge: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(statusColor)
                .frame(width: 6, height: 6)
            Text(statusLabel)
                .font(Theme.caption(12))
                .foregroundStyle(Theme.inkSecondary)
        }
        .accessibilityIdentifier("chatStatusLabel")
    }

    private var statusColor: Color {
        switch ClaudeStatusPresentation.tone(for: status) {
        case .running: return Theme.live
        case .waiting: return Theme.warn
        case .error: return Theme.danger
        case .idle: return Theme.inkTertiary
        }
    }

    private var statusLabel: String {
        ClaudeStatusPresentation.label(for: status)
    }

    private var forkDivider: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Rectangle().fill(Theme.border).frame(height: 0.75)
                Text("已从原会话分叉 · 以下继续新分支")
                    .font(Theme.caption(11.5, weight: .medium))
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize()
                    .accessibilityIdentifier("forkBranchDivider")
                Rectangle().fill(Theme.border).frame(height: 0.75)
            }
            Button {
                copyResumeCommand()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: copiedResumeCommand ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10.5, weight: .medium))
                    Text(copiedResumeCommand ? "已复制：回到电脑终端粘贴即可接着本分支继续" : "复制 PC 续接命令（claude --resume）")
                        .font(Theme.caption(11.5))
                }
                .foregroundStyle(copiedResumeCommand ? Theme.live : Theme.inkTertiary)
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("copyForkResumeButton")
        }
        .padding(.vertical, 6)
    }

    // MARK: - Read-only external session bottom bar

    private var snapshotTimeText: String {
        guard let date = snapshotLoadedAt else { return "--:--" }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private var snapshotLabelText: String {
        if let kind = snapshotKindLabel {
            return "只读快照 · \(kind) · 加载于 \(snapshotTimeText)"
        }
        return "只读快照 · 加载于 \(snapshotTimeText)"
    }

    private var snapshotKindLabel: String? {
        if let current = currentExternalSession {
            if current.isBackground { return "后台会话" }
            if current.kind == .interactive { return "终端交互" }
            return nil
        }
        return isExternalBackground ? "后台会话" : "终端交互"
    }

    private var externalSessionActionBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 6, height: 6)
                Text(snapshotLabelText)
                    .font(Theme.caption(12))
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("chatSnapshotLabel")
                Spacer(minLength: 6)
                Button {
                    refreshSnapshot()
                } label: {
                    HStack(spacing: 4) {
                        if isRefreshingSnapshot {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .medium))
                        }
                        Text(isRefreshingSnapshot ? "刷新中" : "刷新")
                            .font(Theme.caption(12, weight: .medium))
                    }
                    .foregroundStyle(Theme.ink)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isRefreshingSnapshot)
                .accessibilityIdentifier("chatRefreshButton")
            }

            HStack(spacing: 9) {
                if onOpenTerminal != nil {
                    Button {
                        requestTerminalTakeover()
                    } label: {
                        HStack(spacing: 6) {
                            if isOpeningTerminal {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "terminal")
                                    .font(.system(size: 12.5, weight: .medium))
                            }
                            Text(isOpeningTerminal ? "正在打开终端…" : "接管为实时终端")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(MonolithSecondaryButtonStyle(compact: true, pill: true))
                    .disabled(isOpeningTerminal || isForking)
                    .accessibilityIdentifier("takeoverTerminalButton")
                }

                Button {
                    forkAndContinue()
                } label: {
                    HStack(spacing: 6) {
                        if isForking {
                            ProgressView()
                                .controlSize(.small)
                                .tint(Theme.primaryLabel)
                        } else {
                            Image(systemName: "arrow.triangle.branch")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        Text(isForking ? "正在创建分支…" : "分叉继续聊天")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(MonolithPrimaryButtonStyle(compact: true, pill: true))
                .disabled(isForking || isOpeningTerminal)
                .accessibilityIdentifier("forkSessionButton")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.canvas)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 0.75)
        }
    }

    // MARK: - Input bar

    private var inputBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(quickModes, id: \.id) { mode in
                    let isSelected = permissionMode == mode.id
                    Button {
                        switchPermissionMode(mode.id)
                    } label: {
                        Text(mode.label)
                            .font(Theme.label(11.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? Theme.ink : Theme.inkSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(isSelected ? Theme.surfaceSecondary : Color.clear, in: Capsule())
                            .overlay(
                                Capsule()
                                    .strokeBorder(isSelected ? Color.clear : Theme.border, lineWidth: 0.9)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("chatMode-\(mode.id)")
                }
                Spacer()
            }

            HStack(alignment: .bottom, spacing: 8) {
                TextField("发消息给 Claude…", text: $inputText, axis: .vertical)
                    .lineLimit(1...5)
                    .font(Theme.prose(14.5))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 9)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(Theme.borderStrong, lineWidth: 0.8)
                    )
                    .accessibilityIdentifier("chatInputField")
                if status == "running" || status == "busy" {
                    Button {
                        interrupt()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(Theme.danger, in: Circle())
                    }
                    .accessibilityIdentifier("stopButton")
                }
                Button {
                    sendMessage()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(canSend ? Theme.primaryLabel : Theme.inkTertiary)
                        .frame(width: 34, height: 34)
                        .background(canSend ? Theme.primaryFill : Theme.surfaceSecondary, in: Circle())
                }
                .disabled(!canSend)
                .accessibilityIdentifier("sendMessageButton")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Theme.canvas)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 0.75)
        }
    }

    private func switchPermissionMode(_ mode: String) {
        let previous = permissionMode
        permissionMode = mode
        Task {
            do {
                _ = try await model.request("claude.setPermissionMode", ["sessionId": sessionId, "mode": mode], timeout: 10)
            } catch {
                // Only roll back if the user has not already chosen a newer mode while this request was in flight.
                if permissionMode == mode { permissionMode = previous }
                handleRequestError(error)
            }
        }
    }

    private var canSend: Bool {
        ClaudeChatInputPolicy.canSend(
            status: status,
            inputText: inputText,
            isPreparing: isPreparing,
            isReadOnlyExternal: isReadOnlyExternal
        )
    }

    // MARK: - Turns & blocks

    private var showLiveProcessing: Bool {
        !isReadOnlyExternal
            && ["running", "busy", "starting"].contains(status)
            && streamingText.isEmpty
            && pending.isEmpty
    }

    private var showEmptyState: Bool {
        turns.isEmpty && streamingText.isEmpty && pending.isEmpty
    }

    @ViewBuilder
    private var emptyStateView: some View {
        VStack(spacing: 8) {
            if isPreparing {
                ProgressView()
                    .controlSize(.small)
                Text(openOnAppear ? "正在加载会话上下文…" : "正在加载…")
                    .font(Theme.subhead(13.5))
                    .foregroundStyle(Theme.inkSecondary)
                    .accessibilityIdentifier("chatEmptyState")
            } else if historyLoadFailed {
                Text("加载对话失败")
                    .font(Theme.subhead(14, weight: .medium))
                    .foregroundStyle(Theme.inkSecondary)
                    .accessibilityIdentifier("chatEmptyState")
                Text("请检查连接后重试，或下拉刷新")
                    .font(Theme.caption(12))
                    .foregroundStyle(Theme.inkTertiary)
                Button("重试") {
                    Task { await loadHistoryAndFlush(readOnly: isReadOnlyExternal) }
                }
                .buttonStyle(MonolithSecondaryButtonStyle(compact: true, pill: true))
                .accessibilityIdentifier("chatRetryButton")
            } else if sourceMessageCount > 0 && hiddenToolCount > 0 {
                Text("这个会话只有工具调用记录")
                    .font(Theme.subhead(14, weight: .medium))
                    .foregroundStyle(Theme.inkSecondary)
                    .accessibilityIdentifier("chatEmptyState")
                Text("暂无可读的对话正文（已隐藏 \(hiddenToolCount) 条工具记录）")
                    .font(Theme.caption(12))
                    .foregroundStyle(Theme.inkTertiary)
            } else if isReadOnlyExternal {
                Text("该会话暂未落盘对话记录，可点下方「接管为实时终端」或「分叉继续聊天」")
                    .font(Theme.subhead(13.5))
                    .foregroundStyle(Theme.inkTertiary)
                    .accessibilityIdentifier("chatEmptyState")
            } else {
                Text("发送一条消息开始对话")
                    .font(Theme.subhead(13.5))
                    .foregroundStyle(Theme.inkTertiary)
                    .accessibilityIdentifier("chatEmptyState")
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
        .padding(.bottom, 28)
    }

    private func hasAssistantContent(_ turn: ChatTurn, isLastTurn: Bool) -> Bool {
        !turn.segments.isEmpty
            || turn.errorText != nil
            || (isLastTurn && (!streamingText.isEmpty || showLiveProcessing))
    }

    private func turnView(_ turn: ChatTurn, isLastTurn: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let userText = turn.userText {
                HStack {
                    Spacer(minLength: 44)
                    Text(userText)
                        .font(Theme.prose(15))
                        .foregroundStyle(Theme.primaryLabel)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Theme.primaryFill)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .textSelection(.enabled)
                        .accessibilityIdentifier("chatUserMessage")
                }
            }

            if hasAssistantContent(turn, isLastTurn: isLastTurn) {
                HStack(spacing: 7) {
                    Text("Claude")
                        .font(Theme.label(12.5, weight: .medium))
                        .foregroundStyle(Theme.inkSecondary)
                    if isLastTurn && showLiveProcessing {
                        ProgressView()
                            .controlSize(.small)
                        Text("处理中…")
                            .font(Theme.caption(12))
                            .foregroundStyle(Theme.inkSecondary)
                            .accessibilityIdentifier("chatLiveStatus")
                    }
                    Spacer()
                }

                ForEach(turn.segments) { segment in
                    MarkdownRenderView(text: segment.text, isStreaming: false)
                }

                if isLastTurn && !streamingText.isEmpty {
                    MarkdownRenderView(text: streamingText, isStreaming: true)
                }

                if let err = turn.errorText {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.warn)
                            .padding(.top, 3)
                        Text(err)
                            .font(Theme.subhead(13))
                            .foregroundStyle(Theme.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("chatTurnError")
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(.bottom, 14)
    }

    private func permissionCard(_ request: PermissionRequestItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Circle()
                    .fill(Theme.warn)
                    .frame(width: 7, height: 7)
                Text("请求执行：\(request.toolName)")
                    .font(Theme.subhead(14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .accessibilityIdentifier("permissionCard")
            }
            if !request.inputText.isEmpty {
                Text(truncate(request.inputText, 900))
                    .font(Theme.geistMono(11.5))
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(8)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .textSelection(.enabled)
            }
            HStack(spacing: 8) {
                Button(role: .destructive) {
                    respond(request, allow: false)
                } label: {
                    Text("拒绝")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(MonolithSecondaryButtonStyle(compact: true, pill: true))
                .accessibilityIdentifier("denyPermissionButton")

                Button {
                    respond(request, allow: true)
                } label: {
                    Text("允许")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(MonolithPrimaryButtonStyle(compact: true, pill: true))
                .accessibilityIdentifier("allowPermissionButton")
            }
            Button {
                respond(request, allow: true, remember: true)
            } label: {
                Text("本会话总是允许 \(request.toolName)")
                    .font(Theme.caption(12, weight: .medium))
                    .foregroundStyle(Theme.inkSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("alwaysAllowPermissionButton")
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.borderStrong, lineWidth: 0.9)
        )
        .shadow(color: Color.black.opacity(0.05), radius: 14, x: 0, y: 4)
    }

    // MARK: - History parsing

    private func intValue(_ value: Any?) -> Int? {
        if let int = value as? Int { return int }
        if let number = value as? NSNumber { return number.intValue }
        return nil
    }

    private func textBlocks(of message: [String: Any]) -> [String] {
        guard let blocks = message["blocks"] as? [[String: Any]] else { return [] }
        return blocks.compactMap { block -> String? in
            guard (block["type"] as? String) == "text",
                  let text = block["text"] as? String,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { return nil }
            return text
        }
    }

    private func makeTurns(from messages: [[String: Any]]) -> [ChatTurn] {
        var result: [ChatTurn] = []
        for message in messages {
            let role = message["role"] as? String ?? ""
            let remoteId = message["id"] as? String
            switch role {
            case "user":
                if let text = message["text"] as? String,
                   !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   !SessionDialogueFilter.isHarnessMeta(text) {
                    result.append(ChatTurn(id: UUID(), userRemoteId: remoteId, userText: text, segments: [], errorText: nil))
                }
            case "assistant":
                let texts = textBlocks(of: message)
                guard !texts.isEmpty else { continue }
                if result.isEmpty {
                    result.append(ChatTurn(id: UUID(), userText: nil, segments: [], errorText: nil))
                }
                result[result.count - 1].segments.append(
                    contentsOf: texts.map { AssistantSegment(id: UUID(), remoteId: remoteId, text: $0) }
                )
            case "result":
                let isError = message["isError"] as? Bool ?? false
                guard isError else { continue }
                let reason = (message["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let text = reason.isEmpty ? "本轮执行出错" : reason
                if result.isEmpty {
                    result.append(ChatTurn(id: UUID(), userText: nil, segments: [], errorText: text))
                } else {
                    result[result.count - 1].errorText = text
                }
            default:
                continue
            }
        }
        return result
    }

    private func appendLiveUser(_ text: String, remoteId: String? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let remoteId, turns.contains(where: { $0.userRemoteId == remoteId }) {
            return
        }
        // Adopt the initial-prompt placeholder once when an echo of that prompt arrives.
        if let prompt = initialPrompt, text == prompt, !initialPromptEchoConsumed,
           let index = turns.firstIndex(where: {
               $0.userText == prompt && $0.userRemoteId == nil && $0.segments.isEmpty && $0.errorText == nil
           }) {
            initialPromptEchoConsumed = true
            if let remoteId { turns[index].userRemoteId = remoteId }
            return
        }
        turns.append(ChatTurn(id: UUID(), userRemoteId: remoteId, userText: text, segments: [], errorText: nil))
    }

    private func appendLiveAssistant(_ texts: [String], remoteId: String? = nil) {
        guard !texts.isEmpty else { return }
        if let remoteId, turns.contains(where: { $0.segments.contains { $0.remoteId == remoteId } }) {
            return
        }
        if turns.isEmpty {
            turns.append(ChatTurn(id: UUID(), userText: nil, segments: [], errorText: nil))
        }
        let segments = texts.map { AssistantSegment(id: UUID(), remoteId: remoteId, text: $0) }
        turns[turns.count - 1].segments.append(contentsOf: segments)
    }

    private func appendLiveError(_ text: String) {
        if turns.isEmpty {
            turns.append(ChatTurn(id: UUID(), userText: nil, segments: [], errorText: text))
        } else {
            turns[turns.count - 1].errorText = text
        }
    }

    // MARK: - Actions

    private func prepare() async {
        isPreparing = true
        defer { isPreparing = false }

        if openOnAppear {
            if let externalStatus {
                status = externalStatus
                isReadOnlyExternal = true
                await loadHistoryAndFlush(readOnly: true)
                return
            }

            let outcome = await openSession(fork: false)
            switch outcome {
            case .opened:
                await loadHistoryAndFlush(readOnly: false)
            case .busyExternal:
                isReadOnlyExternal = true
                status = "running"
                await loadHistoryAndFlush(readOnly: true)
            case .failed:
                isReadOnlyExternal = true
                status = "idle"
                await loadHistoryAndFlush(readOnly: true)
            }
        } else {
            await loadHistoryAndFlush(readOnly: false)
        }
    }

    private enum OpenOutcome {
        case opened
        case busyExternal
        case failed
    }

    private func openSession(fork: Bool) async -> OpenOutcome {
        var params: [String: Any] = ["sessionId": sourceSessionId]
        if let cwd = initialCwd, !cwd.isEmpty {
            params["cwd"] = cwd
        }
        if fork {
            params["fork"] = true
        }
        do {
            let response = try await model.request("claude.open", params, timeout: 30)
            if let newId = response["sessionId"] as? String {
                sessionId = newId
            }
            if (response["forked"] as? Bool) == true {
                isForkedBranch = true
            }
            return .opened
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            if !fork && (message.contains("分叉") || message.lowercased().contains("fork") || message.lowercased().contains("active")) {
                return .busyExternal
            }
            errorMessage = message
            return .failed
        }
    }

    private func forkAndContinue() {
        guard !isForking else { return }
        isForking = true
        errorMessage = nil
        Task {
            defer { isForking = false }
            let outcome = await openSession(fork: true)
            guard outcome == .opened else { return }
            withAnimation(.snappy(duration: 0.22)) {
                isReadOnlyExternal = false
                isForkedBranch = true
            }
            await loadHistoryAndFlush(readOnly: false)
            forkBoundaryTurnId = turns.last?.id
            await model.refreshSessions()
        }
    }

    private var currentExternalSession: ClaudeActiveSession? {
        model.sessionList?.claudeActive.first(where: { $0.sessionId == sourceSessionId })
    }

    private var fallbackExternalSession: ClaudeActiveSession {
        ClaudeActiveSession(
            sessionId: sourceSessionId,
            cwd: initialCwd ?? "",
            title: title,
            status: status,
            phase: nil,
            managed: false,
            source: "cli",
            agentId: nil,
            agentKind: isExternalBackground ? "background" : "interactive",
            pid: nil,
            forkedFromSessionId: nil,
            startedAt: nil,
            lastActivityAt: nil
        )
    }

    private func requestTerminalTakeover() {
        let current = currentExternalSession
        if let current {
            if current.requiresBackgroundConversion {
                guidanceSession = current
            } else {
                openInTerminal()
            }
        } else if isExternalBackground {
            openInTerminal()
        } else {
            guidanceSession = fallbackExternalSession
        }
    }

    private func openInTerminal() {
        guard !isOpeningTerminal else { return }
        isOpeningTerminal = true
        errorMessage = nil
        Task {
            defer { isOpeningTerminal = false }
            do {
                let opened = try await model.openClaudeSessionInTerminal(sessionId: sourceSessionId, fork: false)
                onOpenTerminal?(opened.sessionId, opened.title)
                await model.refreshSessions()
            } catch {
                if let hostError = error as? HostError, hostError.serverCode == "background_required" {
                    guidanceSession = currentExternalSession ?? fallbackExternalSession
                } else {
                    errorMessage = HostError.userMessage(for: error)
                }
            }
        }
    }

    private func copyResumeCommand() {
        let escaped = sessionId.replacingOccurrences(of: "'", with: "'\\''")
        UIPasteboard.general.string = "claude --resume '\(escaped)'"
        copiedResumeCommand = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            copiedResumeCommand = false
        }
    }

    private func refreshSnapshot() {
        guard !isRefreshingSnapshot else { return }
        isRefreshingSnapshot = true
        Task {
            defer { isRefreshingSnapshot = false }
            await loadHistoryAndFlush(readOnly: true, errorPrefix: "刷新失败")
        }
    }

    private func loadEarlier(proxy: ScrollViewProxy) {
        guard historyHasMore, let before = historyBefore, !isLoadingEarlier else { return }
        isLoadingEarlier = true
        let anchorId = turns.first?.id
        Task {
            defer { isLoadingEarlier = false }
            var params: [String: Any] = ["sessionId": sessionId, "view": "dialogue", "before": before]
            if let cwd = initialCwd, !cwd.isEmpty {
                params["cwd"] = cwd
            }
            do {
                let response = try await model.request("claude.history", params, timeout: 30)
                guard let rawMessages = response["messages"] as? [[String: Any]] else { return }
                let older = makeTurns(from: rawMessages)
                guard !older.isEmpty else {
                    historyHasMore = false
                    return
                }
                // If the cursor message was compacted away the host returns an empty page with hasMore=false.
                turns.insert(contentsOf: older, at: 0)
                historyHasMore = response["hasMore"] as? Bool ?? false
                historyBefore = response["nextBefore"] as? String
                if let anchorId {
                    DispatchQueue.main.async {
                        proxy.scrollTo(anchorId, anchor: .top)
                    }
                }
            } catch {
                errorMessage = "加载更早失败：\((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)"
            }
        }
    }

    private func loadHistoryAndFlush(readOnly: Bool, errorPrefix: String = "加载对话失败") async {
        var params: [String: Any] = ["sessionId": sessionId, "view": "dialogue"]
        if let cwd = initialCwd, !cwd.isEmpty {
            params["cwd"] = cwd
        }
        do {
            let response = try await model.request("claude.history", params, timeout: 30)
            if let messages = response["messages"] as? [[String: Any]] {
                var loaded = makeTurns(from: messages)
                if let prompt = initialPrompt, !prompt.isEmpty {
                    let hasPrompt = loaded.contains { $0.userText == prompt }
                    if !hasPrompt {
                        loaded.insert(ChatTurn(id: UUID(), userText: prompt, segments: [], errorText: nil), at: 0)
                        initialPromptEchoConsumed = false
                    } else {
                        initialPromptEchoConsumed = true
                    }
                }
                if !loaded.isEmpty || turns.isEmpty {
                    turns = loaded
                }
                if let hasMore = response["hasMore"] as? Bool {
                    historyHasMore = hasMore
                    legacyTruncated = false
                    historyBefore = response["nextBefore"] as? String
                } else {
                    historyHasMore = false
                    legacyTruncated = messages.count >= 300
                    historyBefore = nil
                }
                if let hidden = intValue(response["hiddenToolCount"]) {
                    hiddenToolCount = hidden
                } else {
                    let visible = makeTurns(from: messages).reduce(0) { $0 + ($1.userText == nil ? 0 : 1) + $1.segments.count }
                    hiddenToolCount = max(0, messages.count - visible)
                }
                sourceMessageCount = intValue(response["sourceMessageCount"]) ?? messages.count
                historyLoadFailed = false
                if readOnly {
                    snapshotLoadedAt = Date()
                }
            }
        } catch {
            historyLoadFailed = true
            errorMessage = "\(errorPrefix)：\((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)"
        }
        if !readOnly, let info = try? await model.request("claude.sessionInfo", ["sessionId": sessionId], timeout: 15) {
            if let pendingList = info["pendingPermissions"] as? [[String: Any]] {
                for p in pendingList {
                    if let requestId = p["requestId"] as? String,
                       let toolName = p["toolName"] as? String,
                       !pending.contains(where: { $0.requestId == requestId }) {
                        pending.append(
                            PermissionRequestItem(
                                requestId: requestId,
                                toolName: toolName,
                                inputText: JSONHelper.prettyString(p["input"]),
                                sessionId: sessionId
                            )
                        )
                    }
                }
            }
            if let sessionStatus = info["status"] as? String, sessionStatus != "unknown" {
                status = sessionStatus
            }
            if let forkedFrom = info["forkedFromSessionId"] as? String, !forkedFrom.isEmpty {
                isForkedBranch = true
            }
        }
        historyLoaded = true
        if !readOnly {
            let queued = bufferedEvents
            bufferedEvents = []
            for event in queued {
                applyEvent(event)
            }
            if initialPrompt != nil {
                initialPromptEchoConsumed = true
            }
        }
    }

    private func handleIncomingEvent(_ event: [String: Any]) {
        guard let name = event["event"] as? String, name.hasPrefix("claude."),
              let data = event["data"] as? [String: Any],
              (data["sessionId"] as? String) == sessionId
        else { return }
        if !historyLoaded {
            bufferedEvents.append(event)
            return
        }
        applyEvent(event)
    }

    private func applyEvent(_ event: [String: Any]) {
        guard let name = event["event"] as? String,
              let data = event["data"] as? [String: Any],
              (data["sessionId"] as? String) == sessionId
        else { return }

        switch name {
        case "claude.status":
            if let newStatus = data["status"] as? String {
                status = newStatus
                if ClaudeChatInputPolicy.isEnded(newStatus), !isReadOnlyExternal, errorMessage == nil {
                    errorMessage = ClaudeChatInputPolicy.endedMessage
                }
            }
        case "claude.delta":
            if let text = data["text"] as? String {
                streamingText += text
            }
        case "claude.message":
            guard let message = data["message"] as? [String: Any] else { break }
            let role = message["role"] as? String ?? ""
            let remoteId = message["id"] as? String
            if role == "assistant" {
                streamingText = ""
            }
            switch role {
            case "user":
                if let text = message["text"] as? String {
                    appendLiveUser(text, remoteId: remoteId)
                }
            case "assistant":
                appendLiveAssistant(textBlocks(of: message), remoteId: remoteId)
            case "result":
                let isError = message["isError"] as? Bool ?? false
                if isError {
                    let reason = (message["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    appendLiveError(reason.isEmpty ? "本轮执行出错" : reason)
                }
                status = "idle"
            default:
                break
            }
        case "claude.permissionRequest":
            if let requestId = data["requestId"] as? String,
               !pending.contains(where: { $0.requestId == requestId }) {
                pending.append(
                    PermissionRequestItem(
                        requestId: requestId,
                        toolName: data["toolName"] as? String ?? "tool",
                        inputText: JSONHelper.prettyString(data["input"]),
                        sessionId: data["sessionId"] as? String ?? sessionId
                    )
                )
            }
        case "claude.permissionResolved":
            if let requestId = data["requestId"] as? String {
                pending.removeAll { $0.requestId == requestId }
            }
        case "claude.error":
            errorMessage = data["message"] as? String
        default:
            break
        }
    }

    private func sendMessage() {
        let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        inputText = ""
        errorMessage = nil
        Task {
            do {
                _ = try await model.request("claude.send", ["sessionId": sessionId, "text": text], timeout: 20)
                attention.noteUserMessage(sessionId: sessionId)
                attention.noteUserMessage(sessionId: sourceSessionId)
            } catch {
                handleRequestError(error, restoreInput: text)
            }
        }
    }

    private func handleRequestError(_ error: Error, restoreInput text: String? = nil) {
        let outcome = ClaudeChatInputPolicy.requestFailure(status: status, error: error)
        status = outcome.status
        errorMessage = outcome.message
        if let text {
            if inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                inputText = text
            } else if inputText != text {
                errorMessage = "\(outcome.message) 上一条消息未发送：\(text.prefix(40))"
            }
        }
    }

    private func interrupt() {
        Task {
            do {
                _ = try await model.request("claude.interrupt", ["sessionId": sessionId], timeout: 15)
            } catch {
                handleRequestError(error)
            }
        }
    }

    private func respond(_ request: PermissionRequestItem, allow: Bool, remember: Bool = false) {
        pending.removeAll { $0.requestId == request.requestId }
        Task {
            do {
                _ = try await model.request("claude.permissionResponse", [
                    "sessionId": request.sessionId,
                    "requestId": request.requestId,
                    "behavior": allow ? "allow" : "deny",
                    "remember": remember,
                ], timeout: 15)
            } catch {
                handleRequestError(error)
            }
        }
    }

    private func truncate(_ text: String, _ limit: Int) -> String {
        if text.count <= limit { return text }
        return String(text.prefix(limit)) + "\n…（已截断）"
    }
}
