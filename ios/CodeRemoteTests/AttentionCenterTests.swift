import XCTest
@testable import CodeRemote

final class AttentionCenterTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeSession(
        _ id: String,
        title: String = "Session",
        cwd: String = "/tmp/project",
        managed: Bool = false,
        phase: String? = nil,
        status: String = "idle",
        agentKind: String? = nil,
        lastActivityAt: Double? = nil
    ) -> ClaudeActiveSession {
        ClaudeActiveSession(
            sessionId: id,
            cwd: cwd,
            title: title,
            status: status,
            phase: phase,
            managed: managed,
            source: managed ? "host" : "cli",
            agentId: nil,
            agentKind: agentKind,
            pid: nil,
            forkedFromSessionId: nil,
            startedAt: nil,
            lastActivityAt: lastActivityAt
        )
    }

    @MainActor
    private func permissionRequest(
        _ center: AttentionCenter,
        sessionId: String,
        requestId: String,
        toolName: String? = "Write",
        now: Date
    ) {
        var data: [String: Any] = ["sessionId": sessionId, "requestId": requestId]
        if let toolName { data["toolName"] = toolName }
        center.handleEvent(name: "claude.permissionRequest", data: data, now: now)
    }

    @MainActor
    private func permissionResolved(
        _ center: AttentionCenter,
        sessionId: String,
        requestId: String?,
        behavior: String = "allow",
        now: Date
    ) {
        var data: [String: Any] = ["sessionId": sessionId, "behavior": behavior]
        if let requestId { data["requestId"] = requestId }
        center.handleEvent(name: "claude.permissionResolved", data: data, now: now)
    }

    @MainActor
    private func result(
        _ center: AttentionCenter,
        sessionId: String,
        isError: Bool = false,
        now: Date
    ) {
        center.handleEvent(
            name: "claude.message",
            data: ["sessionId": sessionId, "message": ["role": "result", "isError": isError]],
            now: now
        )
    }

    @MainActor
    private func status(
        _ center: AttentionCenter,
        sessionId: String,
        status: String,
        title: String? = nil,
        cwd: String? = nil,
        now: Date
    ) {
        var data: [String: Any] = ["sessionId": sessionId, "status": status]
        if let title { data["title"] = title }
        if let cwd { data["cwd"] = cwd }
        center.handleEvent(name: "claude.status", data: data, now: now)
    }

    // MARK: - Baseline

    @MainActor
    func testColdStartBaselineRestoresWaitingOnly() {
        let center = AttentionCenter()
        let sessions = [
            makeSession("idle", phase: "idle"),
            makeSession("waiting", title: "外部等待", phase: "waiting", status: "waiting", agentKind: "interactive"),
            makeSession("managed", managed: true, phase: "working", status: "running"),
        ]
        center.reconcile(sessions: sessions, isResync: true, now: base)

        XCTAssertEqual(center.orderedItems.map(\.sessionId), ["waiting"])
        XCTAssertEqual(center.item(for: "waiting")?.reason, .waiting)
        XCTAssertEqual(center.item(for: "waiting")?.kind, .interactive)
        XCTAssertNil(center.item(for: "idle"), "cold-start idle must not become P1")
        XCTAssertNil(center.item(for: "managed"))
        XCTAssertNil(center.banner, "baseline must not pop a banner")
        XCTAssertNil(center.haptic)
        XCTAssertEqual(center.badge, AttentionBadge(count: 1, emphasized: true))
    }

    @MainActor
    func testManagedPendingPermissionsRestoredOnResync() {
        let center = AttentionCenter()
        center.setVisibleTab(.terminals)
        let managed = makeSession("m1", title: "发布前检查", cwd: "/tmp/sample-api", managed: true, phase: "working", status: "running")
        center.reconcile(sessions: [managed], isResync: true, now: base)

        let sequence = center.eventSequence(for: "m1")
        center.applyManagedPending(
            sessionId: "m1",
            permissions: [AttentionPendingRequest(requestId: "r1", toolName: "Write")],
            eventSeqAtStart: sequence,
            now: base.addingTimeInterval(2)
        )

        let item = center.item(for: "m1")
        XCTAssertEqual(item?.reason, .approval(toolName: "Write"))
        XCTAssertEqual(item?.title, "发布前检查")
        XCTAssertEqual(item?.kind, .managed)
        XCTAssertNil(center.banner, "resync fills the card without a banner")

        let since = item?.since
        center.applyManagedPending(
            sessionId: "m1",
            permissions: [AttentionPendingRequest(requestId: "r2", toolName: "Bash")],
            eventSeqAtStart: sequence,
            now: base.addingTimeInterval(5)
        )
        XCTAssertEqual(center.item(for: "m1")?.reason, .approval(toolName: "Bash"))
        XCTAssertEqual(center.item(for: "m1")?.since, since, "resync preserves the first-seen time")

        center.applyManagedPending(sessionId: "m1", permissions: [], eventSeqAtStart: sequence)
        XCTAssertNil(center.item(for: "m1"))
    }

    @MainActor
    func testStaleManagedPendingIsIgnoredAfterRealtimeEvent() {
        let center = AttentionCenter()
        let managed = makeSession("m1", title: "Agent", managed: true, phase: "working", status: "running")
        center.reconcile(sessions: [managed], isResync: true, now: base)
        let sequence = center.eventSequence(for: "m1")

        permissionRequest(center, sessionId: "m1", requestId: "r-live", now: base.addingTimeInterval(1))
        center.applyManagedPending(
            sessionId: "m1",
            permissions: [],
            eventSeqAtStart: sequence
        )
        XCTAssertEqual(center.item(for: "m1")?.reason, .approval(toolName: "Write"), "stale resync must not clear a live request")
    }

    // MARK: - Managed lifecycle

    @MainActor
    func testManagedApprovalAndResultLifecycle() {
        let center = AttentionCenter()
        center.setVisibleTab(.terminals)
        let managed = makeSession("m1", title: "发布前检查", cwd: "/tmp/sample-api", managed: true, phase: "working", status: "running")
        center.reconcile(sessions: [managed], isResync: true, now: base)

        permissionRequest(center, sessionId: "m1", requestId: "r1", now: base.addingTimeInterval(1))
        XCTAssertEqual(center.item(for: "m1")?.reason, .approval(toolName: "Write"))
        XCTAssertEqual(center.banner?.sessionIds, ["m1"])
        XCTAssertEqual(center.banner?.isSummary, false)
        XCTAssertEqual(center.banner?.duration, 4)
        XCTAssertEqual(center.haptic?.kind, .warning)
        XCTAssertEqual(center.bannerContent()?.actionTitle, "审批")

        // Same request delivered twice must not duplicate the pending entry.
        permissionRequest(center, sessionId: "m1", requestId: "r1", now: base.addingTimeInterval(1.2))
        XCTAssertEqual(center.item(for: "m1")?.pendingRequests.count, 1)

        permissionResolved(center, sessionId: "m1", requestId: "r1", behavior: "allow", now: base.addingTimeInterval(2))
        XCTAssertNil(center.item(for: "m1"))
        XCTAssertNil(center.banner)
        XCTAssertEqual(center.toast?.message, "已允许，已从需要关注移除")

        result(center, sessionId: "m1", now: base.addingTimeInterval(3))
        XCTAssertEqual(center.item(for: "m1")?.reason, .completed)
        XCTAssertEqual(center.banner?.sessionIds, ["m1"])
        XCTAssertEqual(center.haptic?.kind, .impact)

        // `claude.status idle` right after result must not duplicate or clear the P1 entry.
        status(center, sessionId: "m1", status: "idle", now: base.addingTimeInterval(3.1))
        XCTAssertEqual(center.item(for: "m1")?.reason, .completed)

        status(center, sessionId: "m1", status: "running", now: base.addingTimeInterval(4))
        XCTAssertNil(center.item(for: "m1"), "a new turn clears the unread P1")

        result(center, sessionId: "m1", isError: true, now: base.addingTimeInterval(6))
        XCTAssertEqual(center.item(for: "m1")?.reason, .failed)
        XCTAssertEqual(center.item(for: "m1")?.reason.statusOverrideText, "执行出错")
        XCTAssertEqual(center.haptic?.kind, .error)
        XCTAssertEqual(center.bannerContent()?.dotTone, .danger)
        XCTAssertEqual(center.bannerContent()?.actionTitle, "查看")

        status(center, sessionId: "m1", status: "error", now: base.addingTimeInterval(7))
        XCTAssertNil(center.item(for: "m1"), "session teardown clears attention (P2)")
    }

    @MainActor
    func testPermissionResolutionKeepsOtherPendingRequests() {
        let center = AttentionCenter()
        center.setVisibleTab(.terminals)
        let managed = makeSession("m1", managed: true, phase: "working", status: "running")
        center.reconcile(sessions: [managed], isResync: true, now: base)

        permissionRequest(center, sessionId: "m1", requestId: "r1", toolName: "Write", now: base.addingTimeInterval(1))
        permissionRequest(center, sessionId: "m1", requestId: "r2", toolName: "Bash", now: base.addingTimeInterval(1.1))
        XCTAssertEqual(center.item(for: "m1")?.pendingRequests.map(\.requestId), ["r1", "r2"])
        XCTAssertEqual(center.item(for: "m1")?.reason, .approval(toolName: "Write"))

        permissionResolved(center, sessionId: "m1", requestId: "r1", behavior: "allow", now: base.addingTimeInterval(2))
        XCTAssertEqual(center.item(for: "m1")?.pendingRequests.map(\.requestId), ["r2"])
        XCTAssertEqual(center.item(for: "m1")?.reason, .approval(toolName: "Bash"))
        XCTAssertNil(center.toast, "approval item remains until all pending requests resolve")

        // A stale resolution for an unrelated request must not drop the remaining pending approval.
        permissionResolved(center, sessionId: "m1", requestId: "r-old", behavior: "deny", now: base.addingTimeInterval(2.1))
        XCTAssertEqual(center.item(for: "m1")?.pendingRequests.map(\.requestId), ["r2"])

        permissionResolved(center, sessionId: "m1", requestId: "r2", behavior: "deny", now: base.addingTimeInterval(3))
        XCTAssertNil(center.item(for: "m1"))
    }

    @MainActor
    func testP0OverridesP1AndCompletedIsAutoReadInVisibleChat() {
        let center = AttentionCenter()
        center.setVisibleTab(.terminals)
        let managed = makeSession("m1", managed: true, phase: "working", status: "running")
        center.reconcile(sessions: [managed], isResync: true, now: base)

        result(center, sessionId: "m1", now: base.addingTimeInterval(1))
        XCTAssertEqual(center.item(for: "m1")?.reason, .completed)

        permissionRequest(center, sessionId: "m1", requestId: "r1", now: base.addingTimeInterval(2))
        XCTAssertEqual(center.item(for: "m1")?.reason, .approval(toolName: "Write"))
        XCTAssertNil(center.item(for: "m1")?.finishedAt)

        permissionResolved(center, sessionId: "m1", requestId: "r1", now: base.addingTimeInterval(3))
        XCTAssertNil(center.item(for: "m1"))

        // Viewing the same chat auto-reads new P1 results.
        center.beginViewingChat("m1")
        center.setVisibleTab(.sessions)
        center.beginViewingChat("m1")
        result(center, sessionId: "m1", now: base.addingTimeInterval(4))
        XCTAssertNil(center.item(for: "m1"))
        XCTAssertNil(center.banner)

        // P0 still lands in the card/badge while the same chat is visible, without a banner.
        permissionRequest(center, sessionId: "m1", requestId: "r2", now: base.addingTimeInterval(5))
        XCTAssertEqual(center.item(for: "m1")?.reason, .approval(toolName: "Write"))
        XCTAssertNil(center.banner)
    }

    @MainActor
    func testUserMessageClearsP1() {
        let center = AttentionCenter()
        let managed = makeSession("m1", managed: true, phase: "idle", status: "idle")
        center.reconcile(sessions: [managed], isResync: true, now: base)
        result(center, sessionId: "m1", now: base.addingTimeInterval(1))
        XCTAssertNotNil(center.item(for: "m1"))

        center.noteUserMessage(sessionId: "m1")
        XCTAssertNil(center.item(for: "m1"))

        result(center, sessionId: "m1", now: base.addingTimeInterval(2))
        center.handleEvent(name: "claude.message", data: ["sessionId": "m1", "message": ["role": "user", "text": "hi"]], now: base.addingTimeInterval(3))
        XCTAssertNil(center.item(for: "m1"))
    }

    // MARK: - External transitions

    @MainActor
    func testExternalWorkingToIdleCreatesCompletedP1() {
        let center = AttentionCenter()
        center.setVisibleTab(.terminals)
        let working = makeSession("e1", title: "后台会话", cwd: "/tmp/workspace", phase: "working", status: "running", agentKind: "background")
        center.reconcile(sessions: [working], isResync: true, now: base)
        XCTAssertTrue(center.items.isEmpty)

        let activity = (base.addingTimeInterval(10).timeIntervalSince1970) * 1000
        let idle = makeSession("e1", title: "后台会话", cwd: "/tmp/workspace", phase: "idle", status: "idle", agentKind: "background", lastActivityAt: activity)
        center.reconcile(sessions: [idle], isResync: false, now: base.addingTimeInterval(12))

        let item = center.item(for: "e1")
        XCTAssertEqual(item?.reason, .completed)
        XCTAssertEqual(item?.kind, .background)
        XCTAssertEqual(item?.finishedAt, Date(timeIntervalSince1970: activity / 1000))
        XCTAssertEqual(center.banner?.sessionIds, ["e1"])
        XCTAssertEqual(center.banner?.duration, 4)

        let bannerId = center.banner?.id
        center.reconcile(sessions: [idle], isResync: false, now: base.addingTimeInterval(20))
        XCTAssertEqual(center.item(for: "e1")?.reason, .completed, "same idle snapshot must not duplicate or re-banner")
        XCTAssertEqual(center.banner?.id, bannerId)
    }

    @MainActor
    func testExternalWaitingTransitions() {
        let center = AttentionCenter()
        center.setVisibleTab(.terminals)
        let working = makeSession("e1", phase: "working", status: "running", agentKind: "interactive")
        let waiting = makeSession("e1", phase: "waiting", status: "waiting", agentKind: "interactive")
        let idle = makeSession("e1", phase: "idle", status: "idle", agentKind: "interactive")

        center.reconcile(sessions: [working], isResync: true, now: base)
        center.reconcile(sessions: [waiting], isResync: false, now: base.addingTimeInterval(1))
        XCTAssertEqual(center.item(for: "e1")?.reason, .waiting)
        XCTAssertEqual(center.item(for: "e1")?.reason.rowBadgeText, "待接管")
        XCTAssertEqual(center.banner?.sessionIds, ["e1"])
        XCTAssertEqual(center.haptic?.kind, .warning)
        XCTAssertEqual(center.bannerContent()?.actionTitle, "去接管")

        // waiting -> working clears P0.
        center.reconcile(sessions: [working], isResync: false, now: base.addingTimeInterval(2))
        XCTAssertNil(center.item(for: "e1"))
        XCTAssertNil(center.banner)

        // waiting -> idle clears P0 and must NOT fabricate a completed P1.
        center.reconcile(sessions: [waiting], isResync: false, now: base.addingTimeInterval(3))
        XCTAssertEqual(center.item(for: "e1")?.reason, .waiting)
        center.reconcile(sessions: [idle], isResync: false, now: base.addingTimeInterval(4))
        XCTAssertNil(center.item(for: "e1"))

        // Session disappearance clears everything (P2).
        center.reconcile(sessions: [working], isResync: false, now: base.addingTimeInterval(5))
        result(center, sessionId: "e1", now: base.addingTimeInterval(6))
        XCTAssertNotNil(center.item(for: "e1"))
        center.reconcile(sessions: [], isResync: false, now: base.addingTimeInterval(7))
        XCTAssertNil(center.item(for: "e1"))
    }

    @MainActor
    func testExternalNewWaitingAndSuppression() {
        let center = AttentionCenter()
        center.setVisibleTab(.terminals)
        center.reconcile(sessions: [], isResync: true, now: base)

        let working = makeSession("e1", phase: "working", status: "running", agentKind: "background")
        let waiting = makeSession("e1", phase: "waiting", status: "waiting", agentKind: "background")
        center.reconcile(sessions: [working], isResync: false, now: base.addingTimeInterval(1))
        XCTAssertNil(center.item(for: "e1"))

        center.reconcile(sessions: [waiting], isResync: false, now: base.addingTimeInterval(2))
        XCTAssertEqual(center.item(for: "e1")?.reason, .waiting)

        // after 去接管 succeeds: clear and suppress until the snapshot leaves waiting
        center.clear(sessionId: "e1")
        center.suppressWaiting(sessionId: "e1")
        center.reconcile(sessions: [waiting], isResync: false, now: base.addingTimeInterval(3))
        XCTAssertNil(center.item(for: "e1"))
        center.reconcile(sessions: [working], isResync: false, now: base.addingTimeInterval(4))
        center.reconcile(sessions: [waiting], isResync: false, now: base.addingTimeInterval(5))
        XCTAssertEqual(center.item(for: "e1")?.reason, .waiting, "a new waiting transition after leaving waiting surfaces again")
    }

    @MainActor
    func testResyncNoBannerButAliveBaselineBackfillsCard() {
        let center = AttentionCenter()
        center.setVisibleTab(.terminals)
        let working = makeSession("e1", phase: "working", status: "running", agentKind: "background")
        let idle = makeSession("e1", phase: "idle", status: "idle", agentKind: "background")
        center.reconcile(sessions: [working], isResync: true, now: base)

        center.reconcile(sessions: [idle], isResync: true, now: base.addingTimeInterval(20))
        XCTAssertEqual(center.item(for: "e1")?.reason, .completed, "foreground/reconnect backfills working→idle into the card")
        XCTAssertNil(center.banner, "resync never pops a banner")
        XCTAssertNil(center.haptic)
    }

    @MainActor
    func testUnknownEventSessionSurvivesStaleSnapshotUntilExited() {
        let center = AttentionCenter()
        center.reconcile(sessions: [], isResync: true, now: base)
        permissionRequest(center, sessionId: "brand-new", requestId: "r1", now: base.addingTimeInterval(1))
        XCTAssertNotNil(center.item(for: "brand-new"))

        center.reconcile(sessions: [], isResync: false, now: base.addingTimeInterval(2))
        XCTAssertNotNil(center.item(for: "brand-new"), "an event-only session not yet observed in a snapshot is protected from stale snapshots")

        status(center, sessionId: "brand-new", status: "exited", now: base.addingTimeInterval(3))
        XCTAssertNil(center.item(for: "brand-new"))
    }

    // MARK: - Ordering / read state

    @MainActor
    func testOrderingP0ThenFailedThenCompleted() {
        let center = AttentionCenter()
        permissionRequest(center, sessionId: "b", requestId: "rb", now: base.addingTimeInterval(2))
        permissionRequest(center, sessionId: "a", requestId: "ra", now: base.addingTimeInterval(1))
        result(center, sessionId: "c", isError: true, now: base.addingTimeInterval(3))
        result(center, sessionId: "d", isError: true, now: base.addingTimeInterval(4))
        result(center, sessionId: "e", now: base.addingTimeInterval(5))
        result(center, sessionId: "f", now: base.addingTimeInterval(6))

        XCTAssertEqual(center.orderedItems.map(\.sessionId), ["a", "b", "d", "c", "f", "e"])
        XCTAssertEqual(center.badge, AttentionBadge(count: 6, emphasized: true))
    }

    @MainActor
    func testMarkReadAndMarkAllReadOnlyClearP1() {
        let center = AttentionCenter()
        permissionRequest(center, sessionId: "p0", requestId: "r1", now: base.addingTimeInterval(1))
        result(center, sessionId: "done", now: base.addingTimeInterval(2))
        result(center, sessionId: "failed", isError: true, now: base.addingTimeInterval(3))

        XCTAssertFalse(center.markRead(sessionId: "p0"))
        XCTAssertNotNil(center.item(for: "p0"))

        XCTAssertTrue(center.markRead(sessionId: "done"))
        XCTAssertNil(center.item(for: "done"))
        XCTAssertEqual(center.toast?.message, "已读：已从需要关注移除")

        let cleared = center.markAllRead()
        XCTAssertEqual(cleared, 1)
        XCTAssertNil(center.item(for: "failed"))
        XCTAssertNotNil(center.item(for: "p0"), "全部已读 keeps P0 items")
        XCTAssertEqual(center.toast?.message, "已标记 1 条已完成/出错为已读")
        XCTAssertEqual(center.badge, AttentionBadge(count: 1, emphasized: true))
        XCTAssertEqual(center.markAllRead(), 0)
    }

    @MainActor
    func testBadgeEmphasisAndNilWhenEmpty() {
        let center = AttentionCenter()
        XCTAssertNil(center.badge)
        result(center, sessionId: "s1", now: base)
        XCTAssertEqual(center.badge, AttentionBadge(count: 1, emphasized: false))
        permissionRequest(center, sessionId: "s2", requestId: "r1", now: base.addingTimeInterval(1))
        XCTAssertEqual(center.badge, AttentionBadge(count: 2, emphasized: true))
    }

    // MARK: - Banner

    @MainActor
    func testBannerQuietContexts() {
        let center = AttentionCenter()
        // Session list root: card is visible, no banner.
        result(center, sessionId: "s1", now: base)
        XCTAssertNotNil(center.item(for: "s1"))
        XCTAssertNil(center.banner)

        // Another chat is open; a different session completes -> banner.
        center.beginViewingChat("other")
        result(center, sessionId: "s2", now: base.addingTimeInterval(1))
        XCTAssertEqual(center.banner?.sessionIds, ["s2"])

        // Tapping the same session opens its chat -> single banner is dismissed, P1 auto-read.
        center.beginViewingChat("s2")
        XCTAssertNil(center.banner)
        center.markRead(sessionId: "s2")
        XCTAssertNil(center.item(for: "s2"))
    }

    @MainActor
    func testBannerMergeSummaryUpgradeAndDismiss() {
        let center = AttentionCenter()
        center.setVisibleTab(.terminals)
        result(center, sessionId: "s1", now: base)
        XCTAssertEqual(center.banner?.isSummary, false)
        XCTAssertEqual(center.banner?.duration, 4)

        result(center, sessionId: "s2", isError: true, now: base.addingTimeInterval(0.5))
        XCTAssertEqual(center.banner?.isSummary, true)
        XCTAssertEqual(center.banner?.duration, 5)
        XCTAssertEqual(Set(center.banner?.sessionIds ?? []), ["s1", "s2"])
        let summary = center.bannerContent()
        XCTAssertEqual(summary?.title, "2 个会话需要关注")
        XCTAssertEqual(summary?.subtitle, "1 个执行出错 · 1 个本轮已完成")
        XCTAssertEqual(summary?.actionTitle, "查看")

        // Dismissing the banner keeps every item and the badge.
        center.dismissBanner()
        XCTAssertNil(center.banner)
        XCTAssertEqual(center.items.count, 2)
        XCTAssertEqual(center.badge?.count, 2)

        // A new P1 single banner is upgraded by a P0 from another session.
        result(center, sessionId: "s3", now: base.addingTimeInterval(2))
        permissionRequest(center, sessionId: "s4", requestId: "r1", now: base.addingTimeInterval(2.2))
        XCTAssertEqual(center.banner?.isSummary, false)
        XCTAssertEqual(center.banner?.sessionIds, ["s4"])
        XCTAssertEqual(center.banner?.duration, 4)
        XCTAssertEqual(center.bannerContent()?.actionTitle, "审批")

        // Expire only matches the current banner id.
        let currentId = center.banner?.id
        center.expireBanner(id: UUID())
        XCTAssertNotNil(center.banner)
        if let currentId { center.expireBanner(id: currentId) }
        XCTAssertNil(center.banner)
        XCTAssertEqual(center.items.count, 4)
    }

    @MainActor
    func testBannerActionsRequestNavigation() {
        let center = AttentionCenter()
        center.setVisibleTab(.terminals)
        result(center, sessionId: "s1", now: base)
        center.activateBanner()
        XCTAssertNil(center.banner)
        XCTAssertEqual(center.consumeNavigationRequest()?.kind, .openChat(sessionId: "s1"))
        XCTAssertNil(center.consumeNavigationRequest())

        permissionRequest(center, sessionId: "s2", requestId: "r1", now: base.addingTimeInterval(2))
        center.activateBanner()
        XCTAssertEqual(center.consumeNavigationRequest()?.kind, .openChat(sessionId: "s2"))

        let working = makeSession("e1", phase: "working", status: "running", agentKind: "background")
        let waiting = makeSession("e1", phase: "waiting", status: "waiting", agentKind: "background")
        center.reconcile(sessions: [working], isResync: true, now: base.addingTimeInterval(3))
        center.reconcile(sessions: [waiting], isResync: false, now: base.addingTimeInterval(4))
        center.activateBanner()
        XCTAssertEqual(center.consumeNavigationRequest()?.kind, .takeOver(sessionId: "e1"))

        // Summary banner action returns to the sessions root.
        result(center, sessionId: "s3", now: base.addingTimeInterval(5))
        result(center, sessionId: "s4", now: base.addingTimeInterval(5.1))
        XCTAssertEqual(center.banner?.isSummary, true)
        center.activateBanner()
        XCTAssertEqual(center.consumeNavigationRequest()?.kind, .showSessionsRoot)
    }

    @MainActor
    func testPruningBannerWhenItemCleared() {
        let center = AttentionCenter()
        center.setVisibleTab(.terminals)
        result(center, sessionId: "s1", now: base)
        result(center, sessionId: "s2", now: base.addingTimeInterval(0.2))
        XCTAssertEqual(center.banner?.isSummary, true)

        center.markRead(sessionId: "s1")
        XCTAssertEqual(center.banner?.isSummary, false, "summary collapses to a single banner when one item clears")
        XCTAssertEqual(center.banner?.sessionIds, ["s2"])

        center.markRead(sessionId: "s2")
        XCTAssertNil(center.banner)
    }

    @MainActor
    func testHapticBatchKeepsHighestPriorityWithinOneSecond() {
        let center = AttentionCenter()
        center.setVisibleTab(.terminals)
        result(center, sessionId: "s1", now: base)
        XCTAssertEqual(center.haptic?.kind, .impact)

        result(center, sessionId: "s2", isError: true, now: base.addingTimeInterval(0.3))
        XCTAssertEqual(center.haptic?.kind, .error, "higher priority replaces within the batch window")
        let errorHaptic = center.haptic

        result(center, sessionId: "s3", now: base.addingTimeInterval(0.5))
        XCTAssertEqual(center.haptic, errorHaptic, "lower priority is suppressed within 1s")

        result(center, sessionId: "s4", now: base.addingTimeInterval(2.0))
        XCTAssertNotEqual(center.haptic, errorHaptic)
        XCTAssertEqual(center.haptic?.kind, .impact)
    }

    // MARK: - Copy & reset

    @MainActor
    func testCopyAndAccessibilityLabels() {
        let center = AttentionCenter()
        center.setVisibleTab(.terminals)
        let managed = makeSession("m1", title: "发布前检查", cwd: "/tmp/sample-api", managed: true, phase: "working", status: "running")
        center.reconcile(sessions: [managed], isResync: true, now: base)
        permissionRequest(center, sessionId: "m1", requestId: "r1", toolName: "Write", now: base)

        let item = center.item(for: "m1")
        XCTAssertEqual(item?.reason.reasonText, "请求审批 Write")
        XCTAssertEqual(item?.sourceBadgeLabel, "应用托管")
        XCTAssertEqual(item?.directoryName, "sample-api")
        XCTAssertEqual(item?.rowAccessibilityLabel.contains("需要确认"), true)
        XCTAssertEqual(item?.actionAccessibilityLabel, "审批 发布前检查")

        let center2 = AttentionCenter()
        center2.reconcile(sessions: [makeSession("e1", title: "外部会话", cwd: "/tmp/cf-leads-data", phase: "working", agentKind: "interactive")], isResync: true, now: base)
        center2.reconcile(sessions: [makeSession("e1", title: "外部会话", cwd: "/tmp/cf-leads-data", phase: "idle", agentKind: "interactive")], isResync: false, now: base.addingTimeInterval(1))
        let p1 = center2.item(for: "e1")
        XCTAssertEqual(p1?.reason.statusOverrideText, "已完成")
        XCTAssertEqual(p1?.actionAccessibilityLabel, "查看 外部会话")
        XCTAssertEqual(p1?.rowAccessibilityLabel.contains("本轮已完成，未查看"), true)

        XCTAssertEqual(center.bannerContent()?.accessibilityLabel, "需要关注：发布前检查，请求审批 Write，sample-api")
    }

    @MainActor
    func testSwitchingToSessionRootDismissesBannerRegardlessOfOrder() {
        let center = AttentionCenter()
        center.setVisibleTab(.terminals)
        center.setSessionListRootVisible(false)
        result(center, sessionId: "s1", now: base)
        XCTAssertNotNil(center.banner)

        // onAppear flips the root flag before the tab selection onChange is delivered.
        center.setSessionListRootVisible(true)
        XCTAssertNotNil(center.banner)
        center.setVisibleTab(.sessions)
        XCTAssertNil(center.banner, "landing on the session list root should dismiss the banner")
    }

    @MainActor
    func testDisappearedSessionCleansMetadataAndSequence() {
        let center = AttentionCenter()
        center.reconcile(sessions: [makeSession("e1", phase: "idle", status: "idle")], isResync: true, now: base)
        status(center, sessionId: "e1", status: "exited", now: base.addingTimeInterval(1))
        XCTAssertEqual(center.eventSequence(for: "e1"), 1)

        center.reconcile(sessions: [], isResync: false, now: base.addingTimeInterval(2))
        XCTAssertEqual(center.eventSequence(for: "e1"), 0)
    }

    @MainActor
    func testUnrelatedEventsDoNotDiscardResyncPending() {
        let center = AttentionCenter()
        let managed = makeSession("m1", managed: true, phase: "working", status: "running")
        center.reconcile(sessions: [managed], isResync: true, now: base)
        let sequence = center.eventSequence(for: "m1")

        center.handleEvent(name: "claude.delta", data: ["sessionId": "m1", "text": "hi"], now: base.addingTimeInterval(0.5))
        center.handleEvent(
            name: "claude.message",
            data: ["sessionId": "m1", "message": ["role": "user", "text": "tool result"]],
            now: base.addingTimeInterval(0.6)
        )
        status(center, sessionId: "m1", status: "running", now: base.addingTimeInterval(0.7))
        XCTAssertEqual(center.eventSequence(for: "m1"), sequence)

        center.applyManagedPending(
            sessionId: "m1",
            permissions: [AttentionPendingRequest(requestId: "r1", toolName: "Write")],
            eventSeqAtStart: sequence
        )
        XCTAssertEqual(center.item(for: "m1")?.reason, .approval(toolName: "Write"))
    }

    @MainActor
    func testResetClearsAllState() {
        let center = AttentionCenter()
        center.setVisibleTab(.terminals)
        let managed = makeSession("m1", managed: true, phase: "working", status: "running")
        center.reconcile(sessions: [managed], isResync: true, now: base)
        permissionRequest(center, sessionId: "m1", requestId: "r1", now: base)
        center.showToast("test")
        center.beginViewingChat("other")
        XCTAssertNotNil(center.banner)

        center.reset()
        XCTAssertTrue(center.items.isEmpty)
        XCTAssertNil(center.banner)
        XCTAssertNil(center.toast)
        XCTAssertNil(center.haptic)
        XCTAssertNil(center.navigationRequest)
        XCTAssertNil(center.badge)
        XCTAssertEqual(center.eventSequence(for: "m1"), 0)

        // Fresh baseline semantics after reset: existing idle sessions stay silent.
        center.reconcile(sessions: [makeSession("i1", phase: "idle")], isResync: true, now: base.addingTimeInterval(2))
        XCTAssertTrue(center.items.isEmpty)
    }
}


final class AppModelAttentionIntegrationTests: XCTestCase {
    @MainActor
    func testResyncRestoresManagedPendingOnceWithoutBanner() async throws {
        let model = AppModel(autoConnect: false)
        model.state = .connected
        let managed: [String: Any] = [
            "sessionId": "m1",
            "cwd": "/tmp/project",
            "title": "发布前检查",
            "status": "running",
            "phase": "working",
            "managed": true,
            "source": "host",
        ]
        let list: [String: Any] = [
            "claudeActive": [managed],
            "terminal": [Any](),
            "claudeHistory": [Any](),
        ]
        model.sessionListFetcher = { list }
        var calls = 0
        model.sessionInfoFetcher = { sessionId in
            calls += 1
            return [
                "sessionId": sessionId,
                "pendingPermissions": [["requestId": "r1", "toolName": "Write", "input": [String: Any]()]],
            ]
        }

        await model.refreshSessions()
        var waited = 0
        while model.attention.item(for: "m1") == nil && waited < 100 {
            try await Task.sleep(nanoseconds: 10_000_000)
            waited += 1
        }
        XCTAssertEqual(model.attention.item(for: "m1")?.reason, .approval(toolName: "Write"))
        XCTAssertNil(model.attention.banner, "resync restore must not show a banner")
        XCTAssertEqual(calls, 1)

        await model.refreshSessions()
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(calls, 1, "non-resync refreshes must not re-query sessionInfo")
    }
}
