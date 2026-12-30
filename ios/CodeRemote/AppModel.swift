import Foundation
import Combine
import UIKit

@MainActor
final class AppModel: ObservableObject {
    @Published var machines: [Machine] = []
    @Published var activeMachine: Machine?
    @Published var state: ConnectionState = .disconnected
    @Published var sessionList: SessionListData?
    @Published var errorMessage: String?
    @Published var isPairing = false
    @Published var isRefreshing = false

    /// App-wide P0/P1 attention derive state and transient banner queue.
    let attention = AttentionCenter()

    private var client: HostClient?
    private var subscribers: [UUID: ([String: Any]) -> Void] = [:]
    private var needsResync = true
    private var pendingFetchGeneration = 0
    private var pendingFetchTasks: [Task<Void, Never>] = []
    private let machinesAccount = "machines"
    private let deviceIdKey = "dev.coderemote.deviceId"
    private let launchedKey = "dev.coderemote.hasLaunched"

    /// Test seam: replaces the WebSocket request used by `refreshSessions`.
    var sessionListFetcher: (@MainActor () async throws -> [String: Any])?
    /// Test seam: replaces the WebSocket request used by `claude.historyList`.
    var historyListFetcher: (@MainActor ([String: Any]) async throws -> [String: Any])?
    /// Test seam: replaces the WebSocket request used for managed `claude.sessionInfo` resync.
    var sessionInfoFetcher: (@MainActor (String) async throws -> [String: Any])?

    init(autoConnect: Bool = true) {
        loadMachines()
        if autoConnect, let last = machines.first {
            connect(last)
        }
    }

    // MARK: - Persistence

    private func loadMachines() {
        // Keychain items survive app uninstall on iOS, while UserDefaults (and the deviceId stored
        // there) do not. On a fresh install, drop stale machines/tokens so the user starts cleanly
        // from the pairing screen instead of accumulating dead entries from previous installs.
        if !UserDefaults.standard.bool(forKey: launchedKey) {
            UserDefaults.standard.set(true, forKey: launchedKey)
            KeychainStore.delete(account: machinesAccount)
            machines = []
            return
        }
        guard let data = KeychainStore.load(account: machinesAccount),
              let decoded = try? JSONDecoder().decode([Machine].self, from: data)
        else { return }
        machines = decoded
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(machines) {
            KeychainStore.save(data, account: machinesAccount)
        }
    }

    var deviceId: String {
        if let existing = UserDefaults.standard.string(forKey: deviceIdKey) {
            return existing
        }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: deviceIdKey)
        return id
    }

    // MARK: - Pairing & connection

    func pair(_ pairingString: String) async {
        guard !isPairing else { return }
        isPairing = true
        errorMessage = nil
        defer { isPairing = false }
        do {
            let machine = try await HostClient.pair(
                pairingString: pairingString,
                deviceName: UIDevice.current.name,
                deviceId: deviceId
            )
            machines.removeAll { $0.url == machine.url || $0.deviceId == machine.deviceId }
            machines.insert(machine, at: 0)
            persist()
            connect(machine)
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func connect(_ machine: Machine) {
        client?.stop()
        attention.reset()
        cancelPendingAttentionFetches()
        pendingFetchGeneration += 1
        needsResync = true
        activeMachine = machine
        sessionList = nil
        let newClient = HostClient(urlString: machine.url, token: machine.token)
        newClient.onEvent = { [weak self] event in
            self?.handleEvent(event)
        }
        newClient.onStateChange = { [weak self] newState in
            Task { @MainActor in
                self?.state = newState
                if newState == .connected {
                    self?.needsResync = true
                    await self?.refreshSessions()
                } else if case .failed(let message) = newState {
                    self?.errorMessage = message
                }
            }
        }
        client = newClient
        newClient.start()
    }

    func disconnect() {
        client?.stop()
        client = nil
        activeMachine = nil
        sessionList = nil
        state = .disconnected
        attention.reset()
        cancelPendingAttentionFetches()
        pendingFetchGeneration += 1
        needsResync = true
    }

    func removeMachine(_ machine: Machine) {
        machines.removeAll { $0.deviceId == machine.deviceId && $0.url == machine.url }
        persist()
        if activeMachine == machine {
            disconnect()
        }
    }

    func request(_ type: String, _ params: [String: Any] = [:], timeout: Double = 30) async throws -> [String: Any] {
        guard let client else { throw HostError.notConnected }
        return try await client.request(type, params, timeout: timeout)
    }

    /// Open an active PC Claude session in a fresh terminal on the host.
    /// For interactive sessions `fork: true` passes `--fork-session` so the phone never races
    /// with the still-running PC process on the same transcript branch.
    func openClaudeSessionInTerminal(sessionId: String, fork: Bool = false) async throws -> (sessionId: String, title: String) {
        var params: [String: Any] = ["sessionId": sessionId]
        if fork { params["fork"] = true }
        let response = try await request("terminal.openClaudeSession", params, timeout: 20)
        guard let terminalId = response["sessionId"] as? String, !terminalId.isEmpty else {
            throw HostError.invalidResponse
        }
        let title = response["title"] as? String ?? "Claude"
        return (terminalId, title)
    }

    func fetchOlderHistory(
        windowDays: Int = ClaudeHistoryWindow.defaultDays,
        beforeLastModified: Double? = nil,
        beforeSessionId: String? = nil,
        limit: Int = ClaudeHistoryWindow.defaultPageSize
    ) async throws -> ClaudeHistoryListResponse {
        var params: [String: Any] = ["scope": "older", "windowDays": windowDays, "limit": limit]
        if let beforeLastModified { params["beforeLastModified"] = beforeLastModified }
        if let beforeSessionId { params["beforeSessionId"] = beforeSessionId }
        return try await fetchHistoryList(params)
    }

    func searchHistory(
        query: String,
        windowDays: Int = ClaudeHistoryWindow.defaultDays,
        beforeLastModified: Double? = nil,
        beforeSessionId: String? = nil,
        limit: Int = ClaudeHistoryWindow.defaultPageSize
    ) async throws -> ClaudeHistoryListResponse {
        var params: [String: Any] = ["scope": "all", "windowDays": windowDays, "query": query, "limit": limit]
        if let beforeLastModified { params["beforeLastModified"] = beforeLastModified }
        if let beforeSessionId { params["beforeSessionId"] = beforeSessionId }
        return try await fetchHistoryList(params)
    }

    private func fetchHistoryList(_ params: [String: Any]) async throws -> ClaudeHistoryListResponse {
        let data: [String: Any]
        if let historyListFetcher {
            data = try await historyListFetcher(params)
        } else {
            data = try await request("claude.historyList", params, timeout: 20)
        }
        guard let response = JSONHelper.decode(ClaudeHistoryListResponse.self, from: data) else {
            throw HostError.invalidResponse
        }
        return response
    }

    private var refreshInFlight = false
    private var refreshQueued = false

    /// Called when the app returns to the foreground; events emitted while suspended may be missed.
    func handleScenePhaseActive() async {
        guard state == .connected else { return }
        needsResync = true
        await refreshSessions()
    }

    func refreshSessions() async {
        guard state == .connected else { return }
        if refreshInFlight {
            // Coalesce bursts of session.updated events: run one more fetch after the current one,
            // so the list never stays on a snapshot older than the last event.
            refreshQueued = true
            return
        }
        refreshInFlight = true
        isRefreshing = true
        defer {
            refreshInFlight = false
            isRefreshing = false
        }
        // Loop inside this task so queued updates are fetched before it completes (no detached Task).
        while true {
            refreshQueued = false
            guard state == .connected, !Task.isCancelled else { break }
            do {
                let data: [String: Any]
                if let sessionListFetcher {
                    data = try await sessionListFetcher()
                } else {
                    data = try await request("session.list", [:], timeout: 20)
                }
                if let list = JSONHelper.decode(SessionListData.self, from: data) {
                    sessionList = list
                    let isResync = needsResync
                    needsResync = false
                    attention.reconcile(sessions: list.claudeActive, isResync: isResync)
                    if isResync {
                        refreshManagedPending(list.claudeActive)
                    }
                }
            } catch {
                // Keep previous list on transient errors; connection state surfaces problems.
            }
            if !refreshQueued { break }
        }
    }

    /// During a resync (first connect, reconnect, foreground) managed sessions whose `phase` is
    /// `working` may still be waiting on a permission; fetch `pendingPermissions` to restore P0.
    private func refreshManagedPending(_ sessions: [ClaudeActiveSession]) {
        cancelPendingAttentionFetches()
        pendingFetchGeneration += 1
        let generation = pendingFetchGeneration
        let managed = sessions.filter { $0.managed && $0.sessionPhase != .ended }
        guard !managed.isEmpty else { return }
        for session in managed {
            let sessionId = session.sessionId
            let sequence = attention.eventSequence(for: sessionId)
            let task = Task { @MainActor [weak self] in
                guard let self else { return }
                let info: [String: Any]
                do {
                    if let fetcher = self.sessionInfoFetcher {
                        info = try await fetcher(sessionId)
                    } else {
                        info = try await self.request(
                            "claude.sessionInfo",
                            ["sessionId": sessionId],
                            timeout: 15
                        )
                    }
                } catch {
                    // Best-effort restore; real-time events remain authoritative.
                    return
                }
                guard !Task.isCancelled,
                      generation == self.pendingFetchGeneration,
                      self.state == .connected
                else { return }
                let raw = info["pendingPermissions"] as? [[String: Any]] ?? []
                let permissions: [AttentionPendingRequest] = raw.compactMap { entry in
                    guard let requestId = entry["requestId"] as? String, !requestId.isEmpty else { return nil }
                    return AttentionPendingRequest(
                        requestId: requestId,
                        toolName: entry["toolName"] as? String ?? ""
                    )
                }
                self.attention.applyManagedPending(
                    sessionId: sessionId,
                    permissions: permissions,
                    eventSeqAtStart: sequence
                )
            }
            pendingFetchTasks.append(task)
        }
    }

    private func cancelPendingAttentionFetches() {
        for task in pendingFetchTasks { task.cancel() }
        pendingFetchTasks = []
    }

    // MARK: - Events

    private func handleEvent(_ event: [String: Any]) {
        if let name = event["event"] as? String {
            if name.hasPrefix("claude."), let data = event["data"] as? [String: Any] {
                attention.handleEvent(name: name, data: data)
            }
            if name == "session.updated" {
                Task { await refreshSessions() }
            }
        }
        for handler in subscribers.values {
            handler(event)
        }
    }

    func subscribe(_ handler: @escaping ([String: Any]) -> Void) -> UUID {
        let id = UUID()
        subscribers[id] = handler
        return id
    }

    func unsubscribe(_ id: UUID) {
        subscribers.removeValue(forKey: id)
    }
}
