import Foundation

// MARK: - Pairing

struct PairingPayload: Codable, Equatable {
    let v: Int
    let url: String
    let code: String
    let machine: String
    let workspace: String

    enum ParseError: LocalizedError {
        case invalidFormat

        var errorDescription: String? {
            "配对码格式无效，请扫描二维码或粘贴完整的 coderemote://pair?d=... 内容"
        }
    }

    static func parse(_ input: String) throws -> PairingPayload {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ParseError.invalidFormat }
        var encoded = trimmed
        if let range = trimmed.range(of: "d=") {
            encoded = String(trimmed[range.upperBound...])
        }
        if let amp = encoded.firstIndex(of: "&") {
            encoded = String(encoded[..<amp])
        }
        encoded = encoded.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while encoded.count % 4 != 0 { encoded += "=" }
        guard let data = Data(base64Encoded: encoded),
              let payload = try? JSONDecoder().decode(PairingPayload.self, from: data),
              !payload.url.isEmpty, !payload.code.isEmpty
        else {
            throw ParseError.invalidFormat
        }
        return payload
    }
}

struct Machine: Codable, Identifiable, Equatable {
    let deviceId: String
    let name: String
    let url: String
    let workspace: String
    let token: String
    var lastConnectedAt: Double?

    var id: String { deviceId }

    var displayName: String {
        name.isEmpty ? URL(string: url)?.host ?? "Computer" : name
    }
}

// MARK: - Sessions

struct SessionListData: Decodable, Equatable {
    let claudeActive: [ClaudeActiveSession]
    let terminal: [TerminalInfo]
    let terminalHistory: [TerminalHistoryInfo]?
    let claudeHistory: [ClaudeHistorySession]
    let claudeHistoryMeta: ClaudeHistoryMeta?

    var historyItems: [TerminalHistoryInfo] {
        (terminalHistory ?? []).sorted { $0.closedAt > $1.closedAt }
    }

    var liveTerminals: [TerminalInfo] {
        terminal.filter { $0.alive }
    }
}

struct ClaudeHistoryMeta: Decodable, Equatable {
    let windowDays: Int
    let hasOlder: Bool
    let olderCount: Int?
}

struct ClaudeHistoryListResponse: Decodable, Equatable {
    let sessions: [ClaudeHistorySession]
    let hasMore: Bool
    let nextBeforeLastModified: Double?
    let nextBeforeSessionId: String?
    let totalMatched: Int?
}

/// Retention-window helpers shared by the session list and unit tests.
enum ClaudeHistoryWindow {
    static let defaultDays = 7
    static let defaultPageSize = 50

    static func cutoffMillis(now: Date = Date(), windowDays: Int = defaultDays) -> Double {
        guard windowDays > 0 else { return -.infinity }
        return (now.timeIntervalSince1970 - Double(windowDays) * 86_400) * 1000
    }

    static func split(
        _ sessions: [ClaudeHistorySession],
        now: Date = Date(),
        windowDays: Int = defaultDays
    ) -> (recent: [ClaudeHistorySession], older: [ClaudeHistorySession]) {
        let cutoff = cutoffMillis(now: now, windowDays: windowDays)
        var recent: [ClaudeHistorySession] = []
        var older: [ClaudeHistorySession] = []
        for session in sessions.sorted(by: { $0.lastModified > $1.lastModified }) {
            if session.lastModified >= cutoff {
                recent.append(session)
            } else {
                older.append(session)
            }
        }
        return (recent, older)
    }

    static func mergeUnique(
        _ existing: [ClaudeHistorySession],
        _ incoming: [ClaudeHistorySession]
    ) -> [ClaudeHistorySession] {
        var seen = Set(existing.map(\.sessionId))
        var merged = existing
        for session in incoming where !seen.contains(session.sessionId) {
            seen.insert(session.sessionId)
            merged.append(session)
        }
        return merged.sorted { $0.lastModified > $1.lastModified }
    }
}

/// How an active Claude session was started; drives type badges and terminal takeover behavior.
enum ClaudeSessionKind: Equatable {
    case background
    case interactive
    case managed
    case unknown
}

enum ClaudeSessionPhase: String {
    case working
    case waiting
    case idle
    case ended
}

enum ClaudeStatusTone {
    case running
    case waiting
    case error
    case idle
}

/// Shared status copy/tone so every surface (session list, terminal manager, chat header) agrees.
enum ClaudeStatusPresentation {
    static func label(for status: String) -> String {
        switch status {
        case "running", "busy": return "运行中"
        case "starting": return "启动中"
        case "blocked", "waiting": return "等待确认"
        case "idle": return "空闲"
        case "interrupted": return "已打断"
        case "error": return "出错"
        case "exited": return "已结束"
        default: return status
        }
    }

    static func tone(for status: String) -> ClaudeStatusTone {
        switch status {
        case "running", "busy": return .running
        case "starting", "blocked", "waiting", "interrupted": return .waiting
        case "error": return .error
        default: return .idle
        }
    }

    /// Session rows derive from the host-provided phase so `phase` and `status` never disagree visually.
    static func label(for session: ClaudeActiveSession) -> String {
        switch session.sessionPhase {
        case .working:
            if session.status == "starting" { return "启动中" }
            return "运行中"
        case .waiting:
            return "等待确认"
        case .ended:
            return session.status == "error" ? "出错" : "已结束"
        case .idle:
            return session.status == "interrupted" ? "已打断" : "空闲"
        }
    }

    static func tone(for session: ClaudeActiveSession) -> ClaudeStatusTone {
        if session.status == "error" { return .error }
        switch session.sessionPhase {
        case .working: return session.status == "starting" ? .waiting : .running
        case .waiting: return .waiting
        case .ended, .idle: return .idle
        }
    }
}

/// Input rules for the chat composer, kept pure so ended-session behavior is unit-testable.
enum ClaudeChatInputPolicy {
    static let endedMessage = "会话已结束，请返回历史会话重新打开。"

    static func isEnded(_ status: String) -> Bool {
        status == "exited" || status == "error"
    }

    static func canSend(
        status: String,
        inputText: String,
        isPreparing: Bool,
        isReadOnlyExternal: Bool
    ) -> Bool {
        guard !isReadOnlyExternal, !isPreparing, !isEnded(status) else { return false }
        return !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// State transition when a chat request fails: `session_closed` drops the chat into its ended state.
    static func requestFailure(status: String, error: Error) -> (status: String, message: String) {
        if let hostError = error as? HostError, hostError.serverCode == "session_closed" {
            return ("exited", endedMessage)
        }
        return (status, HostError.userMessage(for: error))
    }
}

struct ClaudeActiveSession: Decodable, Identifiable, Equatable {
    let sessionId: String
    let cwd: String
    let title: String
    let status: String
    let phase: String?
    let managed: Bool
    let source: String
    let agentId: String?
    let agentKind: String?
    let pid: Int?
    let forkedFromSessionId: String?
    let startedAt: Double?
    let lastActivityAt: Double?
    var id: String { sessionId }

    var isBackground: Bool { agentKind == "background" }

    /// Recency used to order idle sessions: last message/activity time, falling back to start time.
    var activityTimestamp: Double {
        lastActivityAt ?? startedAt ?? 0
    }

    /// Canonical phase from the host; falls back to the raw status for older hosts.
    var sessionPhase: ClaudeSessionPhase {
        if let phase, let parsed = ClaudeSessionPhase(rawValue: phase) {
            return parsed
        }
        switch status {
        case "running", "busy", "starting": return .working
        case "waiting", "blocked": return .waiting
        case "exited", "error": return .ended
        default: return .idle
        }
    }

    var kind: ClaudeSessionKind {
        if managed { return .managed }
        switch agentKind {
        case "background": return .background
        case "interactive": return .interactive
        default: return .unknown
        }
    }

    /// Badge text shown in session lists; nil for old hosts without a recognizable type.
    var kindBadgeLabel: String? {
        switch kind {
        case .background: return "后台会话"
        case .interactive: return "终端交互"
        case .managed: return "应用托管"
        case .unknown: return nil
        }
    }

    /// True when the PC process is still open and cannot be attached directly.
    var requiresBackgroundConversion: Bool {
        kind == .interactive || kind == .unknown
    }

    /// True when the session is working or waiting on the user (counts as active in the list).
    var isWorking: Bool {
        let phase = sessionPhase
        return phase == .working || phase == .waiting
    }

    /// True when the session needs user attention (approval/input) before continuing.
    var isWaiting: Bool {
        sessionPhase == .waiting
    }

    var sourceLabel: String {
        if managed { return "应用" }
        if agentKind == "background" { return "后台" }
        if agentKind == "interactive" { return "终端" }
        return "CLI"
    }
}

private func hasMoreRecentActivity(_ lhs: ClaudeActiveSession, _ rhs: ClaudeActiveSession) -> Bool {
    let lhsTime = lhs.activityTimestamp
    let rhsTime = rhs.activityTimestamp
    if lhsTime != rhsTime { return lhsTime > rhsTime }
    return lhs.sessionId < rhs.sessionId
}

extension Array where Element == ClaudeActiveSession {
    /// Newest activity first; equal timestamps fall back to sessionId so the order is deterministic.
    func sortedByRecentActivity() -> [ClaudeActiveSession] {
        sorted(by: hasMoreRecentActivity)
    }

    /// Sessions needing attention first, then newest activity first, with a deterministic sessionId tie-break.
    func sortedByWaitingThenRecentActivity() -> [ClaudeActiveSession] {
        sorted { lhs, rhs in
            if lhs.isWaiting != rhs.isWaiting { return lhs.isWaiting }
            return hasMoreRecentActivity(lhs, rhs)
        }
    }
}

struct TerminalInfo: Decodable, Identifiable, Equatable {
    let sessionId: String
    let cwd: String
    let title: String
    let alive: Bool
    let createdAt: Double
    let cols: Int
    let rows: Int
    let terminalKind: String?
    let claudeSessionId: String?
    var id: String { sessionId }

    /// True when this PTY was created by taking over a Claude session (attach or resume).
    var isClaudeTakeover: Bool {
        if let terminalKind {
            return terminalKind == "claude-attach" || terminalKind == "claude-resume"
        }
        return title.hasPrefix("Claude · ")
    }

    /// Title without the host "Claude · " prefix for takeover PTYs.
    var claudeTakeoverTitle: String? {
        guard isClaudeTakeover else { return nil }
        if title.hasPrefix("Claude · ") {
            return String(title.dropFirst("Claude · ".count)).trimmingCharacters(in: .whitespaces)
        }
        return title
    }
}

struct TerminalHistoryInfo: Decodable, Identifiable, Equatable {
    let sessionId: String
    let title: String
    let cwd: String
    let shell: String
    let createdAt: Double
    let closedAt: Double
    let exitCode: Int?
    let reason: String
    let terminalKind: String?
    var id: String { sessionId }

    /// True when the closed PTY originally came from a Claude takeover.
    var wasClaudeTakeover: Bool {
        if let terminalKind {
            return terminalKind == "claude-attach" || terminalKind == "claude-resume"
        }
        return title.hasPrefix("Claude · ")
    }

    var directoryName: String {
        URL(fileURLWithPath: cwd).lastPathComponent
    }

    var displayTitle: String {
        title.isEmpty ? (shell.isEmpty ? "shell" : URL(fileURLWithPath: shell).lastPathComponent) : title
    }

    var reasonLabel: String {
        switch reason {
        case "exited": return exitCode.map { "已退出（\($0)）" } ?? "已退出"
        case "closed": return "已关闭"
        case "host-restart": return "主机重启时关闭"
        default: return "已结束"
        }
    }

    var relativeClosedDate: String {
        let date = Date(timeIntervalSince1970: closedAt / 1000)
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

struct ClaudeHistorySession: Decodable, Identifiable, Equatable {
    let sessionId: String
    let cwd: String?
    let title: String
    let lastModified: Double
    var id: String { sessionId }

    var relativeDate: String {
        let date = Date(timeIntervalSince1970: lastModified / 1000)
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

struct WorkspaceInfo: Decodable, Identifiable, Equatable {
    let path: String
    let name: String
    var id: String { path }
}

struct WorkspacesResponse: Decodable {
    let home: String
    let recent: [WorkspaceInfo]
}

struct WorkspaceBrowseEntry: Decodable, Identifiable, Equatable {
    let name: String
    let path: String
    var id: String { path }
}

struct WorkspaceBrowseResponse: Decodable, Equatable {
    let path: String
    let parent: String?
    let home: String
    let entries: [WorkspaceBrowseEntry]
}

struct PairResponse: Decodable {
    let token: String
    let deviceId: String
    let machine: String
    let workspace: String
}

// MARK: - Session dialogue

/// Claude Code stores harness-injected notes (task notifications, slash command output, system
/// reminders) with role "user" in transcripts. They must not render as the user's chat bubbles.
enum SessionDialogueFilter {
    private static let metaTags = [
        "task-notification",
        "system-reminder",
        "local-command-caveat",
        "local-command-stdout",
        "command-name",
        "command-message",
        "command-args",
        "bash-input",
        "bash-stdout",
        "bash-stderr",
    ]

    static func isHarnessMeta(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("This session is being continued from a previous conversation that ran out of context.") {
            return true
        }
        guard trimmed.hasPrefix("<") else { return false }
        return metaTags.contains { tag in
            trimmed.hasPrefix("<\(tag)>") && trimmed.contains("</\(tag)>")
        }
    }
}

// MARK: - JSON helpers

enum JSONHelper {
    static func decode<T: Decodable>(_ type: T.Type, from dict: [String: Any]) -> T? {
        guard let data = try? JSONSerialization.data(withJSONObject: dict) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func prettyString(_ value: Any?) -> String {
        guard let value else { return "" }
        if let str = value as? String { return str }
        if JSONSerialization.isValidJSONObject(value),
           let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]),
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        return "\(value)"
    }
}
