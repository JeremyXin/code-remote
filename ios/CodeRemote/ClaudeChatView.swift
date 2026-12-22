import SwiftUI

struct PermissionRequestItem: Identifiable, Equatable {
    let requestId: String
    let toolName: String
    let inputText: String
    let sessionId: String
    var id: String { requestId }
}

enum ChatItem: Identifiable {
    case user(id: UUID, text: String)
    case assistant(id: UUID, text: String)
    case toolUse(id: UUID, name: String, inputText: String)
    case toolResult(id: UUID, toolUseId: String, content: String, isError: Bool)
    case result(id: UUID, isError: Bool, durationMs: Double?, costUsd: Double?)

    var id: UUID {
        switch self {
        case .user(let id, _), .assistant(let id, _), .toolUse(let id, _, _),
             .toolResult(let id, _, _, _), .result(let id, _, _, _):
            return id
        }
    }
}

struct ClaudeChatView: View {
    @EnvironmentObject var model: AppModel
    let title: String
    let openOnAppear: Bool
    let initialCwd: String?
    let initialPrompt: String?

    @State private var sessionId: String
    @State private var items: [ChatItem] = []
    @State private var streamingText = ""
    @State private var status = "starting"
    @State private var pending: [PermissionRequestItem] = []
    @State private var inputText = ""
    @State private var subscriptionId: UUID?
    @State private var historyLoaded = false
    @State private var bufferedEvents: [[String: Any]] = []
    @State private var isPreparing = false
    @State private var errorMessage: String?
    @State private var showForkAlert = false
    @State private var actionError: String?
    @State private var permissionMode = UserDefaults.standard.string(forKey: "settings.defaultPermissionMode") ?? "default"
    @State private var expandedTools: Set<UUID> = []

    private let quickModes: [(id: String, label: String)] = [
        ("default", "默认审批"),
        ("acceptEdits", "自动编辑"),
        ("plan", "仅规划"),
    ]

    init(sessionId: String, cwd: String?, title: String, openOnAppear: Bool, initialPrompt: String? = nil) {
        self.title = title
        self.openOnAppear = openOnAppear
        self.initialCwd = cwd
        self.initialPrompt = initialPrompt
        _sessionId = State(initialValue: sessionId)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.primary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.orange.opacity(0.12))
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if items.isEmpty && streamingText.isEmpty && isPreparing {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text(openOnAppear ? "正在打开会话…" : "正在加载…")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.top, 24)
                        }
                        if items.isEmpty && streamingText.isEmpty && !isPreparing && pending.isEmpty {
                            Text("发送一条消息开始对话")
                                .font(.footnote)
                                .foregroundStyle(.tertiary)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 24)
                        }
                        ForEach(items) { item in
                            itemView(item)
                        }
                        if !streamingText.isEmpty {
                            assistantBubble(streamingText, streaming: true)
                        }
                        if status == "running" && streamingText.isEmpty {
                            HStack(spacing: 6) {
                                ProgressView()
                                Text("思考中…")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                        if !pending.isEmpty {
                            ForEach(pending) { request in
                                permissionCard(request)
                            }
                        }
                        Color.clear
                            .frame(height: 1)
                            .id("chatBottom")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
                .onChange(of: items.count) { _, _ in
                    scrollToBottom(proxy)
                }
                .onChange(of: streamingText.count) { _, _ in
                    scrollToBottom(proxy)
                }
                .onChange(of: pending.count) { _, _ in
                    scrollToBottom(proxy)
                }
                .scrollDismissesKeyboard(.interactively)
            }

            inputBar
        }
        .background(Theme.canvas)
        .navigationTitle(title.isEmpty ? "Claude" : title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                statusBadge
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { hideKeyboard() }
                    .accessibilityIdentifier("chatKeyboardDoneButton")
            }
        }
        .onAppear {
            guard subscriptionId == nil else { return }
            subscriptionId = model.subscribe { event in
                handleIncomingEvent(event)
            }
            Task { await prepare() }
        }
        .onDisappear {
            if let id = subscriptionId {
                model.unsubscribe(id)
                subscriptionId = nil
            }
        }
        .alert("会话正在其他进程中运行", isPresented: $showForkAlert) {
            Button("分叉打开") {
                Task {
                    if await openSession(fork: true) {
                        await loadHistoryAndFlush()
                    }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("该会话正被本机另一个进程使用，直接继续可能并发写入同一份历史。分叉会在一个新会话中继续。")
        }
    }

    // MARK: - Status

    private var statusBadge: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(statusColor)
                .frame(width: 7, height: 7)
            Text(statusLabel)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("chatStatusLabel")
    }

    private var statusColor: Color {
        switch status {
        case "running": return Theme.live
        case "starting": return Theme.warn
        case "idle": return Theme.inkTertiary
        case "interrupted": return Theme.warn
        case "error": return Theme.danger
        case "exited": return Theme.inkTertiary
        default: return Theme.inkTertiary
        }
    }

    private var statusLabel: String {
        switch status {
        case "running": return "运行中"
        case "starting": return "启动中"
        case "idle": return "空闲"
        case "interrupted": return "已打断"
        case "error": return "出错"
        case "exited": return "已结束"
        default: return status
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
                            .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? Theme.accent : Theme.inkSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(isSelected ? Theme.accentSoft : Theme.surface, in: Capsule())
                            .overlay(
                                Capsule()
                                    .strokeBorder(isSelected ? Color.clear : Theme.border, lineWidth: 0.7)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("chatMode-\(mode.id)")
                }
                Spacer()
            }

            HStack(alignment: .bottom, spacing: 8) {
                TextField("给 Claude 发消息…", text: $inputText, axis: .vertical)
                    .lineLimit(1...5)
                    .font(.body)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(Theme.border, lineWidth: 0.8)
                    )
                    .accessibilityIdentifier("chatInputField")
                if status == "running" {
                    Button {
                        interrupt()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(Theme.danger, in: Circle())
                    }
                    .accessibilityIdentifier("stopButton")
                }
                Button {
                    sendMessage()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(canSend ? Theme.primaryLabel : Theme.inkTertiary)
                        .frame(width: 36, height: 36)
                        .background(canSend ? Theme.primaryFill : Theme.surfaceSecondary, in: Circle())
                }
                .disabled(!canSend)
                .accessibilityIdentifier("sendMessageButton")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Theme.canvas)
        .overlay(alignment: .top) {
            Divider().overlay(Theme.border)
        }
    }

    private func switchPermissionMode(_ mode: String) {
        permissionMode = mode
        Task {
            _ = try? await model.request("claude.setPermissionMode", ["sessionId": sessionId, "mode": mode], timeout: 10)
        }
    }

    private var canSend: Bool {
        !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isPreparing
    }

    // MARK: - Item views

    @ViewBuilder
    private func itemView(_ item: ChatItem) -> some View {
        switch item {
        case .user(_, let text):
            HStack {
                Spacer(minLength: 40)
                Text(text)
                    .font(.body)
                    .foregroundStyle(Theme.primaryLabel)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Theme.primaryFill)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .textSelection(.enabled)
            }
        case .assistant(_, let text):
            assistantBubble(text, streaming: false)
        case .toolUse(let id, let name, let inputText):
            let expanded = expandedTools.contains(id)
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        if expanded { expandedTools.remove(id) } else { expandedTools.insert(id) }
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "wrench.and.screwdriver")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                        Text(name)
                            .font(.system(.caption, design: .monospaced).bold())
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.inkTertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if !inputText.isEmpty {
                    Text(truncate(inputText, expanded ? 2400 : 280))
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(Theme.code)
                        .lineLimit(expanded ? 24 : 3)
                        .textSelection(.enabled)
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 0.8)
            )
            .accessibilityIdentifier("toolUseCard")
        case .toolResult(let id, _, let content, let isError):
            let expanded = expandedTools.contains(id)
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        if expanded { expandedTools.remove(id) } else { expandedTools.insert(id) }
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: isError ? "xmark.circle.fill" : "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(isError ? Theme.danger : Theme.live)
                        Text(isError ? "工具结果（失败）" : "工具结果")
                            .font(.caption.bold())
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        if !content.isEmpty {
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Theme.inkTertiary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if !content.isEmpty {
                    Text(truncate(content, expanded ? 3000 : 320))
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(isError ? Theme.danger : Theme.inkSecondary)
                        .lineLimit(expanded ? 28 : 4)
                        .textSelection(.enabled)
                }
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surfaceSecondary)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 0.6)
            )
            .accessibilityIdentifier("toolResultCard")
        case .result(_, let isError, let durationMs, let costUsd):
            HStack(spacing: 6) {
                Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle")
                    .font(.caption2)
                    .foregroundStyle(isError ? Theme.danger : Theme.inkTertiary)
                Text(resultSummary(isError: isError, durationMs: durationMs, costUsd: costUsd))
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(Theme.inkSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
            .accessibilityIdentifier("resultMarker")
        }
    }

    private func assistantBubble(_ text: String, streaming: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(streaming ? text + "▍" : text)
                    .font(.body)
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 0.7)
            )
            Spacer(minLength: 32)
        }
        .accessibilityIdentifier(streaming ? "streamingText" : "assistantBubble")
    }

    private func permissionCard(_ request: PermissionRequestItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.warn)
                    .frame(width: 28, height: 28)
                    .background(Theme.warnSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text("工具权限请求：\(request.toolName)")
                    .font(.subheadline.bold())
                    .foregroundStyle(Theme.ink)
                    .accessibilityIdentifier("permissionCard")
            }
            if !request.inputText.isEmpty {
                Text(truncate(request.inputText, 900))
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(8)
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.surfaceSecondary)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .textSelection(.enabled)
            }
            HStack(spacing: 8) {
                Button(role: .destructive) {
                    respond(request, allow: false)
                } label: {
                    Text("拒绝")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(MonolithSecondaryButtonStyle(compact: true))
                .accessibilityIdentifier("denyPermissionButton")

                Button {
                    respond(request, allow: true)
                } label: {
                    Text("允许")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(MonolithPrimaryButtonStyle(compact: true))
                .accessibilityIdentifier("allowPermissionButton")
            }
            Button {
                respond(request, allow: true, remember: true)
            } label: {
                Text("本会话总是允许 \(request.toolName)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.inkSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("alwaysAllowPermissionButton")
        }
        .padding(14)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.warn.opacity(0.45), lineWidth: 1)
        )
    }

    // MARK: - Actions

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.15)) {
            proxy.scrollTo("chatBottom", anchor: .bottom)
        }
    }

    private func prepare() async {
        isPreparing = true
        defer { isPreparing = false }
        if openOnAppear {
            let opened = await openSession(fork: false)
            if !opened {
                return
            }
        }
        await loadHistoryAndFlush()
    }

    private func openSession(fork: Bool) async -> Bool {
        var params: [String: Any] = ["sessionId": sessionId]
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
            return true
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            if !fork && (message.contains("分叉") || message.lowercased().contains("fork") || message.lowercased().contains("active")) {
                showForkAlert = true
            } else {
                errorMessage = message
            }
            return false
        }
    }

    private func loadHistoryAndFlush() async {
        var params: [String: Any] = ["sessionId": sessionId]
        if let cwd = initialCwd, !cwd.isEmpty {
            params["cwd"] = cwd
        }
        if let response = try? await model.request("claude.history", params, timeout: 30),
           let messages = response["messages"] as? [[String: Any]] {
            var loaded: [ChatItem] = []
            for message in messages {
                appendMessage(message, to: &loaded)
            }
            // When a session was created from the phone with an initial prompt, make sure it shows
            // even if the SDK has not flushed it into the transcript yet.
            if let prompt = initialPrompt, !prompt.isEmpty {
                let hasPrompt = loaded.contains { item in
                    if case .user(_, let text) = item { return text == prompt }
                    return false
                }
                if !hasPrompt {
                    loaded.insert(.user(id: UUID(), text: prompt), at: 0)
                }
            }
            items = loaded
        }
        if let info = try? await model.request("claude.sessionInfo", ["sessionId": sessionId], timeout: 15) {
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
        }
        historyLoaded = true
        let queued = bufferedEvents
        bufferedEvents = []
        for event in queued {
            applyEvent(event)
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
            }
        case "claude.delta":
            if let text = data["text"] as? String {
                streamingText += text
            }
        case "claude.message":
            guard let message = data["message"] as? [String: Any] else { break }
            if (message["role"] as? String) == "assistant" {
                streamingText = ""
            }
            var newItems: [ChatItem] = []
            appendMessage(message, to: &newItems)
            items.append(contentsOf: newItems)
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

    private func appendMessage(_ message: [String: Any], to items: inout [ChatItem]) {
        let role = message["role"] as? String ?? ""
        switch role {
        case "user":
            if let text = message["text"] as? String, !text.isEmpty {
                let exists = items.contains { item in
                    if case .user(_, let existing) = item { return existing == text }
                    return false
                }
                if !exists {
                    items.append(.user(id: UUID(), text: text))
                }
            }
        case "assistant":
            if let blocks = message["blocks"] as? [[String: Any]] {
                for block in blocks {
                    let type = block["type"] as? String ?? ""
                    if type == "text", let text = block["text"] as? String,
                       !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        items.append(.assistant(id: UUID(), text: text))
                    } else if type == "tool_use" {
                        items.append(
                            .toolUse(
                                id: UUID(),
                                name: block["name"] as? String ?? "tool",
                                inputText: JSONHelper.prettyString(block["input"])
                            )
                        )
                    }
                }
            }
        case "tool":
            items.append(
                .toolResult(
                    id: UUID(),
                    toolUseId: message["toolUseId"] as? String ?? "",
                    content: message["content"] as? String ?? "",
                    isError: message["isError"] as? Bool ?? false
                )
            )
        case "result":
            items.append(
                .result(
                    id: UUID(),
                    isError: message["isError"] as? Bool ?? false,
                    durationMs: message["durationMs"] as? Double,
                    costUsd: message["costUsd"] as? Double
                )
            )
            status = "idle"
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
            } catch {
                actionError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func interrupt() {
        Task {
            _ = try? await model.request("claude.interrupt", ["sessionId": sessionId], timeout: 15)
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
                actionError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func resultSummary(isError: Bool, durationMs: Double?, costUsd: Double?) -> String {
        var parts: [String] = [isError ? "执行出错" : "回合结束"]
        if let durationMs {
            parts.append(String(format: "%.1fs", durationMs / 1000))
        }
        if let costUsd, costUsd > 0 {
            parts.append(String(format: "$%.3f", costUsd))
        }
        return parts.joined(separator: " · ")
    }

    private func truncate(_ text: String, _ limit: Int) -> String {
        if text.count <= limit { return text }
        return String(text.prefix(limit)) + "\n…（已截断）"
    }
}
