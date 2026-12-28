import Foundation
import Combine

/// One unresolved permission request tracked for a managed session.
struct AttentionPendingRequest: Equatable {
    let requestId: String
    let toolName: String
}

/// Why a session asks for attention. P0 (approval / waiting) outranks P1 (failed / completed).
enum AttentionReason: Equatable {
    case approval(toolName: String?)
    case waiting
    case failed
    case completed

    var isP0: Bool {
        switch self {
        case .approval, .waiting: return true
        case .failed, .completed: return false
        }
    }

    var isApproval: Bool {
        if case .approval = self { return true }
        return false
    }

    var isWaiting: Bool {
        if case .waiting = self { return true }
        return false
    }

    var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }

    var isCompleted: Bool {
        if case .completed = self { return true }
        return false
    }

    var reasonText: String {
        switch self {
        case .approval(let toolName):
            if let toolName, !toolName.isEmpty { return "请求审批 \(toolName)" }
            return "请求审批"
        case .waiting: return "等待确认"
        case .failed: return "本轮执行出错"
        case .completed: return "本轮已完成"
        }
    }

    var actionTitle: String {
        switch self {
        case .approval: return "审批"
        case .waiting: return "去接管"
        case .failed, .completed: return "查看"
        }
    }

    /// Row-tail capsule label for P0 entries.
    var rowBadgeText: String? {
        switch self {
        case .approval: return "待审批"
        case .waiting: return "待接管"
        case .failed, .completed: return nil
        }
    }

    /// Row status copy that replaces the natural 空闲 label while P1 is unread.
    var statusOverrideText: String? {
        switch self {
        case .failed: return "执行出错"
        case .completed: return "已完成"
        default: return nil
        }
    }

    var unreadAccessibilitySuffix: String? {
        switch self {
        case .failed: return "本轮执行出错，未查看"
        case .completed: return "本轮已完成，未查看"
        default: return nil
        }
    }
}

/// A single pending-attention entry; at most one per session.
struct AttentionItem: Equatable, Identifiable {
    let sessionId: String
    var title: String
    var cwd: String
    var kind: ClaudeSessionKind
    var reason: AttentionReason
    var pendingRequests: [AttentionPendingRequest]
    var since: Date
    var finishedAt: Date?

    var id: String { sessionId }

    var isP0: Bool { reason.isP0 }

    var sourceBadgeLabel: String? {
        switch kind {
        case .background: return "后台会话"
        case .interactive: return "终端交互"
        case .managed: return "应用托管"
        case .unknown: return nil
        }
    }

    var directoryName: String {
        guard !cwd.isEmpty else { return "" }
        let name = URL(fileURLWithPath: cwd).lastPathComponent
        return name.isEmpty ? cwd : name
    }

    func relativeTime(now: Date = Date()) -> String {
        let reference = finishedAt ?? since
        let seconds = max(0, now.timeIntervalSince(reference))
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return "\(Int(seconds / 60)) 分钟前" }
        if seconds < 86_400 { return "\(Int(seconds / 3600)) 小时前" }
        return "\(Int(seconds / 86_400)) 天前"
    }

    var rowAccessibilityLabel: String {
        var parts: [String] = [title, reason.reasonText]
        if !directoryName.isEmpty { parts.append(directoryName) }
        parts.append(relativeTime())
        if let badge = sourceBadgeLabel { parts.append(badge) }
        if isP0 {
            parts.append("需要确认")
        } else if let suffix = reason.unreadAccessibilitySuffix {
            parts.append(suffix)
        }
        return parts.joined(separator: "，")
    }

    var actionAccessibilityLabel: String {
        "\(reason.actionTitle) \(title)"
    }

    /// P0 entries first (longest waiting first), then failed and completed (newest first).
    var sortRank: Int {
        switch reason {
        case .approval, .waiting: return 0
        case .failed: return 1
        case .completed: return 2
        }
    }

    func isOrderedBefore(_ other: AttentionItem) -> Bool {
        if sortRank != other.sortRank { return sortRank < other.sortRank }
        if sortRank == 0 {
            if since != other.since { return since < other.since }
        } else {
            let lhs = finishedAt ?? since
            let rhs = other.finishedAt ?? other.since
            if lhs != rhs { return lhs > rhs }
        }
        return sessionId < other.sessionId
    }
}

struct AttentionBanner: Equatable, Identifiable {
    var id: UUID
    var sessionIds: [String]
    var isSummary: Bool
    let duration: TimeInterval

    init(id: UUID = UUID(), sessionIds: [String], isSummary: Bool, duration: TimeInterval) {
        self.id = id
        self.sessionIds = sessionIds
        self.isSummary = isSummary
        self.duration = duration
    }
}

struct AttentionToast: Equatable, Identifiable {
    let id: UUID
    let message: String

    init(message: String) {
        self.id = UUID()
        self.message = message
    }
}

struct AttentionHaptic: Equatable {
    enum Kind: Equatable {
        case warning
        case impact
        case error
    }

    let id: UUID
    let kind: Kind

    init(kind: Kind) {
        self.id = UUID()
        self.kind = kind
    }
}

struct AttentionBadge: Equatable {
    let count: Int
    let emphasized: Bool
}

struct AttentionNavigationRequest: Equatable, Identifiable {
    enum Kind: Equatable {
        case openChat(sessionId: String)
        case takeOver(sessionId: String)
        case showSessionsRoot
    }

    let id: UUID
    let kind: Kind

    init(kind: Kind) {
        self.id = UUID()
        self.kind = kind
    }
}

enum AttentionDotTone {
    case warn
    case danger
    case ink
}

/// Presentation-ready banner content derived from live items so cleared entries never linger.
struct AttentionBannerContent: Equatable {
    let isSummary: Bool
    let title: String
    let subtitle: String
    let accessibilityLabel: String
    let actionTitle: String
    let actionAccessibilityLabel: String
    let dotTone: AttentionDotTone
    let isP0: Bool
}

/// App-wide "需要关注" reducer: derives P0/P1 attention items from managed Claude events,
/// external session snapshot transitions and resync snapshots, and owns the transient banner.
@MainActor
final class AttentionCenter: ObservableObject {
    static let collapsedLimit = 3
    /// Default single-banner duration (D5). UI tests may lengthen it via launch environment so
    /// screenshots and manual-dismiss assertions are not racing the 4s auto-expiry.
    static var singleBannerDuration: TimeInterval { configuredDuration(4) }
    static var summaryBannerDuration: TimeInterval { configuredDuration(5) }
    static let toastDuration: TimeInterval = 2.4

    private static func configuredDuration(_ fallback: TimeInterval) -> TimeInterval {
        guard let raw = ProcessInfo.processInfo.environment["CR_ATTENTION_BANNER_SECONDS"],
              let value = Double(raw), value > 0 else { return fallback }
        return value
    }

    @Published private(set) var items: [String: AttentionItem] = [:]
    @Published private(set) var banner: AttentionBanner?
    @Published private(set) var toast: AttentionToast?
    @Published private(set) var haptic: AttentionHaptic?
    @Published var navigationRequest: AttentionNavigationRequest?

    private struct SessionMetadata: Equatable {
        var title: String
        var cwd: String
        var kind: ClaudeSessionKind
    }

    private enum BannerPriority {
        case p0
        case p1
    }

    private var metadata: [String: SessionMetadata] = [:]
    private var lastPhases: [String: ClaudeSessionPhase] = [:]
    private var suppressedWaiting: Set<String> = []
    private var seenInSnapshot: Set<String> = []
    private var hasBaseline = false
    private var eventSequences: [String: Int] = [:]

    private var visibleTab: MainTab = .sessions
    private var visibleChatSessionId: String?
    private var isSessionListRootVisible = true

    private var lastHapticAt: Date?
    private var lastHapticRank = 0

    // MARK: - Derived state

    var orderedItems: [AttentionItem] {
        items.values.sorted { $0.isOrderedBefore($1) }
    }

    var badge: AttentionBadge? {
        guard !items.isEmpty else { return nil }
        return AttentionBadge(count: items.count, emphasized: items.values.contains { $0.isP0 })
    }

    var hasP1: Bool {
        items.values.contains { !$0.isP0 }
    }

    func item(for sessionId: String) -> AttentionItem? {
        items[sessionId]
    }

    func eventSequence(for sessionId: String) -> Int {
        eventSequences[sessionId] ?? 0
    }

    // MARK: - Visible context

    func setVisibleTab(_ tab: MainTab) {
        visibleTab = tab
        if tab == .sessions, visibleChatSessionId == nil, isSessionListRootVisible {
            // Regardless of whether onAppear or selection onChange arrives first, landing on the
            // visible session list root dismisses any transient banner.
            dismissBanner()
        }
    }

    func setSessionListRootVisible(_ visible: Bool) {
        isSessionListRootVisible = visible
        if visible, visibleTab == .sessions, visibleChatSessionId == nil {
            // The list root already shows the attention card; a transient banner would duplicate it.
            dismissBanner()
        }
    }

    func beginViewingChat(_ sessionId: String) {
        visibleTab = .sessions
        visibleChatSessionId = sessionId
        if let current = banner, !current.isSummary, current.sessionIds == [sessionId] {
            banner = nil
        }
    }

    func endViewingChat(_ sessionId: String) {
        if visibleChatSessionId == sessionId { visibleChatSessionId = nil }
    }

    private func isViewingChat(_ sessionId: String) -> Bool {
        visibleTab == .sessions && visibleChatSessionId == sessionId
    }

    private func isOnSessionListRoot() -> Bool {
        visibleTab == .sessions && visibleChatSessionId == nil && isSessionListRootVisible
    }

    private func isQuietForBanner(sessionId: String) -> Bool {
        isViewingChat(sessionId) || isOnSessionListRoot()
    }

    // MARK: - Lifecycle

    func reset() {
        items = [:]
        banner = nil
        toast = nil
        haptic = nil
        navigationRequest = nil
        metadata = [:]
        lastPhases = [:]
        suppressedWaiting = []
        seenInSnapshot = []
        hasBaseline = false
        eventSequences = [:]
        visibleChatSessionId = nil
        lastHapticAt = nil
        lastHapticRank = 0
    }

    // MARK: - User actions

    func suppressWaiting(sessionId: String) {
        suppressedWaiting.insert(sessionId)
    }

    @discardableResult
    func markRead(sessionId: String) -> Bool {
        guard let existing = items[sessionId], !existing.isP0 else { return false }
        items.removeValue(forKey: sessionId)
        pruneBanner()
        showToast("已读：已从需要关注移除")
        return true
    }

    @discardableResult
    func markAllRead() -> Int {
        let p1Ids = items.filter { !$0.value.isP0 }.map(\.key)
        guard !p1Ids.isEmpty else { return 0 }
        for id in p1Ids { items.removeValue(forKey: id) }
        pruneBanner()
        showToast("已标记 \(p1Ids.count) 条已完成/出错为已读")
        return p1Ids.count
    }

    func clear(sessionId: String) {
        guard items.removeValue(forKey: sessionId) != nil else { return }
        pruneBanner()
    }

    /// A new outgoing user message ends the unread state of the previous turn.
    func noteUserMessage(sessionId: String) {
        clearP1(sessionId: sessionId)
    }

    func showToast(_ message: String) {
        toast = AttentionToast(message: message)
    }

    func expireToast(id: UUID) {
        if toast?.id == id { toast = nil }
    }

    func dismissBanner() {
        banner = nil
    }

    func expireBanner(id: UUID) {
        if banner?.id == id { banner = nil }
    }

    /// Primary action of the visible banner (also triggered by tapping the banner body).
    func activateBanner() {
        guard let current = banner else { return }
        let existing = orderedItems.filter { current.sessionIds.contains($0.sessionId) }
        guard let first = existing.first else {
            banner = nil
            return
        }
        if current.isSummary || existing.count > 1 {
            navigationRequest = AttentionNavigationRequest(kind: .showSessionsRoot)
        } else {
            switch first.reason {
            case .approval, .failed, .completed:
                navigationRequest = AttentionNavigationRequest(kind: .openChat(sessionId: first.sessionId))
            case .waiting:
                navigationRequest = AttentionNavigationRequest(kind: .takeOver(sessionId: first.sessionId))
            }
        }
        banner = nil
    }

    func consumeNavigationRequest() -> AttentionNavigationRequest? {
        guard let request = navigationRequest else { return nil }
        navigationRequest = nil
        return request
    }

    func bannerContent() -> AttentionBannerContent? {
        guard let current = banner else { return nil }
        let existing = orderedItems.filter { current.sessionIds.contains($0.sessionId) }
        guard !existing.isEmpty else { return nil }
        if !current.isSummary, existing.count == 1, let item = existing.first {
            let dir = item.directoryName
            let subtitle = dir.isEmpty ? item.reason.reasonText : "\(item.reason.reasonText) · \(dir)"
            let prefix = item.isP0 ? "需要关注" : "本轮结束"
            let label = dir.isEmpty
                ? "\(prefix)：\(item.title)，\(item.reason.reasonText)"
                : "\(prefix)：\(item.title)，\(item.reason.reasonText)，\(dir)"
            let tone: AttentionDotTone
            if item.isP0 {
                tone = .warn
            } else if item.reason.isFailed {
                tone = .danger
            } else {
                tone = .ink
            }
            return AttentionBannerContent(
                isSummary: false,
                title: item.title,
                subtitle: subtitle,
                accessibilityLabel: label,
                actionTitle: item.reason.actionTitle,
                actionAccessibilityLabel: item.actionAccessibilityLabel,
                dotTone: tone,
                isP0: item.isP0
            )
        }
        let p0 = existing.filter { $0.isP0 }.count
        let failed = existing.filter { $0.reason.isFailed }.count
        let completed = existing.filter { $0.reason.isCompleted }.count
        var parts: [String] = []
        if p0 > 0 { parts.append("\(p0) 个需要确认") }
        if failed > 0 { parts.append("\(failed) 个执行出错") }
        if completed > 0 { parts.append("\(completed) 个本轮已完成") }
        let title = "\(existing.count) 个会话需要关注"
        let subtitle = parts.joined(separator: " · ")
        return AttentionBannerContent(
            isSummary: true,
            title: title,
            subtitle: subtitle,
            accessibilityLabel: "\(title)，\(subtitle)",
            actionTitle: "查看",
            actionAccessibilityLabel: "查看全部需要关注的会话",
            dotTone: p0 > 0 ? .warn : .ink,
            isP0: p0 > 0
        )
    }

    // MARK: - Real-time events

    func handleEvent(name: String, data: [String: Any], now: Date = Date()) {
        guard let sessionId = data["sessionId"] as? String, !sessionId.isEmpty else { return }

        switch name {
        case "claude.permissionRequest":
            eventSequences[sessionId, default: 0] += 1
            guard let requestId = data["requestId"] as? String, !requestId.isEmpty else { return }
            let toolName = (data["toolName"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            handleApprovalRequest(sessionId: sessionId, requestId: requestId, toolName: toolName, now: now)
        case "claude.permissionResolved":
            eventSequences[sessionId, default: 0] += 1
            let requestId = data["requestId"] as? String
            let behavior = data["behavior"] as? String
            handleApprovalResolved(sessionId: sessionId, requestId: requestId, behavior: behavior)
        case "claude.message":
            guard let message = data["message"] as? [String: Any] else { return }
            let role = message["role"] as? String
            if role == "result" {
                let isError = message["isError"] as? Bool ?? false
                handleResult(sessionId: sessionId, isError: isError, now: now)
            } else if role == "user" {
                clearP1(sessionId: sessionId)
            }
        case "claude.status":
            if let title = data["title"] as? String, let cwd = data["cwd"] as? String, !title.isEmpty {
                let kind = metadata[sessionId]?.kind ?? .managed
                updateMetadata(sessionId: sessionId, title: title, cwd: cwd, kind: kind)
            }
            guard let status = data["status"] as? String else { return }
            switch status {
            case "running", "busy", "starting":
                clearP1(sessionId: sessionId)
            case "error", "exited":
                eventSequences[sessionId, default: 0] += 1
                clear(sessionId: sessionId)
            default:
                break
            }
        case "claude.error":
            break
        default:
            break
        }
    }

    private func handleApprovalRequest(
        sessionId: String,
        requestId: String,
        toolName: String?,
        now: Date
    ) {
        let request = AttentionPendingRequest(requestId: requestId, toolName: toolName ?? "")
        if var existing = items[sessionId], existing.reason.isApproval {
            if let index = existing.pendingRequests.firstIndex(where: { $0.requestId == requestId }) {
                existing.pendingRequests[index] = request
                existing.reason = .approval(toolName: Self.toolName(of: existing.pendingRequests))
                items[sessionId] = existing
                return
            }
            existing.pendingRequests.append(request)
            existing.reason = .approval(toolName: Self.toolName(of: existing.pendingRequests))
            existing.finishedAt = nil
            items[sessionId] = existing
        } else {
            let meta = metadataFor(sessionId: sessionId, fallbackKind: .managed)
            items[sessionId] = AttentionItem(
                sessionId: sessionId,
                title: meta.title,
                cwd: meta.cwd,
                kind: meta.kind,
                reason: .approval(toolName: toolName),
                pendingRequests: [request],
                since: now,
                finishedAt: nil
            )
        }
        presentRealtimeAttention(sessionId: sessionId, priority: .p0, now: now)
    }

    private func handleApprovalResolved(
        sessionId: String,
        requestId: String?,
        behavior: String?
    ) {
        guard var existing = items[sessionId], existing.reason.isApproval else { return }
        guard let requestId else {
            clearApprovalItem(sessionId: sessionId, behavior: behavior)
            return
        }
        guard existing.pendingRequests.contains(where: { $0.requestId == requestId }) else {
            // Stale resolution for an older request must not wipe a newer pending approval.
            return
        }
        existing.pendingRequests.removeAll { $0.requestId == requestId }
        if existing.pendingRequests.isEmpty {
            clearApprovalItem(sessionId: sessionId, behavior: behavior)
        } else {
            existing.reason = .approval(toolName: Self.toolName(of: existing.pendingRequests))
            items[sessionId] = existing
        }
    }

    private func clearApprovalItem(sessionId: String, behavior: String?) {
        items.removeValue(forKey: sessionId)
        pruneBanner()
        if behavior == "allow" {
            showToast("已允许，已从需要关注移除")
        }
    }

    private func handleResult(sessionId: String, isError: Bool, now: Date) {
        if isViewingChat(sessionId) {
            // Looking at the same chat marks the new turn automatically read.
            clearP1(sessionId: sessionId)
            return
        }
        if let existing = items[sessionId], existing.isP0 {
            return
        }
        let meta = metadataFor(sessionId: sessionId, fallbackKind: .managed)
        items[sessionId] = AttentionItem(
            sessionId: sessionId,
            title: meta.title,
            cwd: meta.cwd,
            kind: meta.kind,
            reason: isError ? .failed : .completed,
            pendingRequests: [],
            since: now,
            finishedAt: now
        )
        presentRealtimeAttention(sessionId: sessionId, priority: .p1, now: now)
    }

    private func clearP1(sessionId: String) {
        guard let existing = items[sessionId], !existing.isP0 else { return }
        items.removeValue(forKey: sessionId)
        pruneBanner()
    }

    // MARK: - Resync / snapshot reconciliation

    /// Reconcile the latest `claudeActive` snapshot. External sessions derive P0/P1 from phase
    /// transitions; managed sessions only refresh metadata here (their P0 comes from
    /// pendingPermissions or real-time events, and their P1 from `claude.message result`).
    func reconcile(sessions: [ClaudeActiveSession], isResync: Bool, now: Date = Date()) {
        let live = sessions.filter { $0.sessionPhase != .ended }

        for session in live {
            let meta = SessionMetadata(title: session.title, cwd: session.cwd, kind: session.kind)
            metadata[session.sessionId] = meta
            if var item = items[session.sessionId],
               item.title != meta.title || item.cwd != meta.cwd || item.kind != meta.kind {
                item.title = meta.title
                item.cwd = meta.cwd
                item.kind = meta.kind
                items[session.sessionId] = item
            }
        }

        let baseline = !hasBaseline
        let allowBanner = !isResync && !baseline
        var realtimeAlerts: [String] = []

        var newLastPhases: [String: ClaudeSessionPhase] = [:]
        for session in live where !session.managed {
            let sessionId = session.sessionId
            let phase = session.sessionPhase
            let previous = lastPhases[sessionId]
            switch phase {
            case .waiting:
                if previous != .waiting && !suppressedWaiting.contains(sessionId) {
                    setWaitingItem(session, now: now)
                    realtimeAlerts.append(sessionId)
                }
                newLastPhases[sessionId] = .waiting
            case .working:
                if items[sessionId]?.reason.isWaiting == true {
                    items.removeValue(forKey: sessionId)
                    pruneBanner()
                }
                clearP1(sessionId: sessionId)
                suppressedWaiting.remove(sessionId)
                newLastPhases[sessionId] = .working
            case .idle:
                if previous == .working {
                    if setCompletedItem(session, now: now) {
                        realtimeAlerts.append(sessionId)
                    }
                } else if previous == .waiting, items[sessionId]?.reason.isWaiting == true {
                    items.removeValue(forKey: sessionId)
                    pruneBanner()
                }
                suppressedWaiting.remove(sessionId)
                newLastPhases[sessionId] = .idle
            case .ended:
                break
            }
        }

        let liveIds = Set(live.map(\.sessionId))
        let previouslySeen = seenInSnapshot
        for sessionId in Array(items.keys) {
            if !liveIds.contains(sessionId), previouslySeen.contains(sessionId) {
                items.removeValue(forKey: sessionId)
                pruneBanner()
            }
        }
        for sessionId in previouslySeen.subtracting(liveIds) {
            metadata.removeValue(forKey: sessionId)
            eventSequences.removeValue(forKey: sessionId)
        }
        suppressedWaiting = suppressedWaiting.intersection(liveIds)

        lastPhases = newLastPhases
        seenInSnapshot.formUnion(liveIds)
        hasBaseline = true

        if allowBanner {
            for sessionId in realtimeAlerts {
                guard let item = items[sessionId] else { continue }
                presentRealtimeAttention(
                    sessionId: sessionId,
                    priority: item.isP0 ? .p0 : .p1,
                    now: now
                )
            }
        }
    }

    /// Apply `claude.sessionInfo.pendingPermissions` fetched during a resync. Ignored when a
    /// real-time event for the session arrived after the request started.
    func applyManagedPending(
        sessionId: String,
        permissions: [AttentionPendingRequest],
        eventSeqAtStart: Int,
        now: Date = Date()
    ) {
        guard eventSequence(for: sessionId) == eventSeqAtStart else { return }
        if permissions.isEmpty {
            if items[sessionId]?.reason.isApproval == true {
                items.removeValue(forKey: sessionId)
                pruneBanner()
            }
            return
        }
        let meta = metadataFor(sessionId: sessionId, fallbackKind: .managed)
        let since = items[sessionId]?.reason.isApproval == true ? (items[sessionId]?.since ?? now) : now
        items[sessionId] = AttentionItem(
            sessionId: sessionId,
            title: meta.title,
            cwd: meta.cwd,
            kind: meta.kind,
            reason: .approval(toolName: Self.toolName(of: permissions)),
            pendingRequests: permissions,
            since: since,
            finishedAt: nil
        )
    }

    private func setWaitingItem(_ session: ClaudeActiveSession, now: Date) {
        items[session.sessionId] = AttentionItem(
            sessionId: session.sessionId,
            title: session.title,
            cwd: session.cwd,
            kind: session.kind,
            reason: .waiting,
            pendingRequests: [],
            since: now,
            finishedAt: nil
        )
    }

    /// Returns true when a new P1 entry was created (and should surface a real-time banner).
    private func setCompletedItem(_ session: ClaudeActiveSession, now: Date) -> Bool {
        if isViewingChat(session.sessionId) {
            clearP1(sessionId: session.sessionId)
            return false
        }
        if items[session.sessionId]?.isP0 == true {
            return false
        }
        let finishedAt = session.lastActivityAt.map { Date(timeIntervalSince1970: $0 / 1000) } ?? now
        items[session.sessionId] = AttentionItem(
            sessionId: session.sessionId,
            title: session.title,
            cwd: session.cwd,
            kind: session.kind,
            reason: .completed,
            pendingRequests: [],
            since: now,
            finishedAt: finishedAt
        )
        return true
    }

    private func metadataFor(sessionId: String, fallbackKind: ClaudeSessionKind) -> SessionMetadata {
        if let existing = metadata[sessionId] { return existing }
        let fallback = SessionMetadata(title: "Claude 会话", cwd: "", kind: fallbackKind)
        metadata[sessionId] = fallback
        return fallback
    }

    private func updateMetadata(sessionId: String, title: String, cwd: String, kind: ClaudeSessionKind) {
        metadata[sessionId] = SessionMetadata(title: title, cwd: cwd, kind: kind)
        if var item = items[sessionId] {
            item.title = title
            item.cwd = cwd
            item.kind = kind
            items[sessionId] = item
        }
    }

    private static func toolName(of requests: [AttentionPendingRequest]) -> String? {
        guard let first = requests.first, !first.toolName.isEmpty else { return nil }
        return first.toolName
    }

    // MARK: - Banner & haptics

    private func presentRealtimeAttention(sessionId: String, priority: BannerPriority, now: Date) {
        guard !isQuietForBanner(sessionId: sessionId) else { return }
        if let current = banner {
            if current.isSummary {
                var ids = current.sessionIds
                if !ids.contains(sessionId) { ids.append(sessionId) }
                banner = AttentionBanner(
                    sessionIds: ids,
                    isSummary: true,
                    duration: Self.summaryBannerDuration
                )
            } else if current.sessionIds.contains(sessionId) {
                banner = AttentionBanner(
                    sessionIds: [sessionId],
                    isSummary: false,
                    duration: Self.singleBannerDuration
                )
            } else if priority == .p0 && !containsP0(current) {
                // A new P0 upgrades an on-screen P1 single banner.
                banner = AttentionBanner(
                    sessionIds: [sessionId],
                    isSummary: false,
                    duration: Self.singleBannerDuration
                )
            } else {
                var ids = current.sessionIds
                if !ids.contains(sessionId) { ids.append(sessionId) }
                banner = AttentionBanner(
                    sessionIds: ids,
                    isSummary: true,
                    duration: Self.summaryBannerDuration
                )
            }
        } else {
            banner = AttentionBanner(
                sessionIds: [sessionId],
                isSummary: false,
                duration: Self.singleBannerDuration
            )
        }
        let isError = priority == .p1 && (items[sessionId]?.reason.isFailed ?? false)
        fireHaptic(priority: priority, isError: isError, now: now)
    }

    private func containsP0(_ banner: AttentionBanner) -> Bool {
        banner.sessionIds.contains { items[$0]?.isP0 == true }
    }

    private func fireHaptic(priority: BannerPriority, isError: Bool, now: Date) {
        let kind: AttentionHaptic.Kind
        let rank: Int
        if priority == .p0 {
            kind = .warning
            rank = 3
        } else if isError {
            kind = .error
            rank = 2
        } else {
            kind = .impact
            rank = 1
        }
        if let last = lastHapticAt, now.timeIntervalSince(last) < 1.0, rank <= lastHapticRank {
            return
        }
        lastHapticAt = now
        lastHapticRank = rank
        haptic = AttentionHaptic(kind: kind)
    }

    private func pruneBanner() {
        guard let current = banner else { return }
        let remaining = current.sessionIds.filter { items[$0] != nil }
        if remaining.isEmpty {
            banner = nil
            return
        }
        if remaining != current.sessionIds {
            var updated = current
            updated.sessionIds = remaining
            if remaining.count == 1, updated.isSummary {
                updated.isSummary = false
            }
            banner = updated
        } else if remaining.count == 1, current.isSummary {
            var updated = current
            updated.isSummary = false
            banner = updated
        }
    }
}
