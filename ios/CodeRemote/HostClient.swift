import Foundation
import Combine

/// Sendable wrapper for JSON response dictionaries returned from the websocket callback queue to the main actor.
private struct JSONBox: @unchecked Sendable {
    let value: [String: Any]
}

enum HostError: LocalizedError, Equatable {
    case invalidURL
    case notConnected
    case timeout
    case server(code: String, message: String)
    case authFailed
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "服务器地址无效"
        case .notConnected: return "尚未连接到电脑"
        case .timeout: return "请求超时"
        case .server(let code, let message): return "\(message)（\(code)）"
        case .authFailed: return "身份验证失败，请重新配对"
        case .invalidResponse: return "服务器返回了无法识别的数据"
        }
    }

    var serverCode: String? {
        if case .server(let code, _) = self { return code }
        return nil
    }

    /// User-facing Chinese copy without exposing internal protocol codes.
    var userFacingMessage: String {
        switch self {
        case .notConnected: return "尚未连接到电脑，请检查连接后重试。"
        case .timeout: return "请求超时，请稍后重试。"
        case .invalidResponse: return "服务器返回了无法识别的数据，请稍后重试。"
        case .server(let code, let message):
            switch code {
            case "background_required": return "该会话是电脑上的交互式会话，需要先转为后台会话后再接管。"
            case "not_found": return "未找到活跃的 Claude 会话，可能已在电脑上结束。"
            case "managed_session": return "该会话由应用管理，请直接在聊天页继续。"
            case "session_closed": return "会话已结束，请返回历史会话重新打开。"
            case "bad_request": return message
            default: return message
            }
        default:
            return errorDescription ?? localizedDescription
        }
    }

    static func userMessage(for error: Error) -> String {
        if let hostError = error as? HostError { return hostError.userFacingMessage }
        return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

enum ConnectionState: Equatable {
    case disconnected
    case connecting
    case connected
    case reconnecting(Int)
    case failed(String)

    var isConnected: Bool { self == .connected }

    var isLive: Bool {
        switch self {
        case .connecting, .connected, .reconnecting: return true
        case .disconnected, .failed: return false
        }
    }

    var label: String {
        switch self {
        case .disconnected: return "未连接"
        case .connecting: return "连接中…"
        case .connected: return "已连接"
        case .reconnecting(let n): return "重连中（第 \(n) 次）…"
        case .failed(let message): return "连接失败：\(message)"
        }
    }
}

@MainActor
final class HostClient: NSObject, ObservableObject {
    @Published private(set) var state: ConnectionState = .disconnected

    let urlString: String
    let token: String
    var onEvent: (([String: Any]) -> Void)?
    var onStateChange: ((ConnectionState) -> Void)?

    private var session: URLSession!
    private var task: URLSessionWebSocketTask?
    private var pending: [String: CheckedContinuation<JSONBox, Error>] = [:]
    private var requestCounter = 0
    private var reconnectAttempt = 0
    private var shouldRun = false
    private var listenTask: Task<Void, Never>?
    private var pingTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?

    init(urlString: String, token: String) {
        self.urlString = urlString
        self.token = token
        super.init()
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 60
        self.session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    func start() {
        shouldRun = true
        reconnectAttempt = 0
        openSocket()
    }

    func stop() {
        shouldRun = false
        reconnectTask?.cancel()
        listenTask?.cancel()
        pingTask?.cancel()
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        failAllPending(HostError.notConnected)
        setState(.disconnected)
    }

    private func setState(_ newState: ConnectionState) {
        guard state != newState else { return }
        state = newState
        onStateChange?(newState)
    }

    private func openSocket() {
        guard shouldRun else { return }
        guard let url = URL(string: urlString) else {
            setState(.failed("服务器地址无效"))
            return
        }
        var request = URLRequest(url: url)
        request.addValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let newTask = session.webSocketTask(with: request)
        task = newTask
        setState(reconnectAttempt == 0 ? .connecting : .reconnecting(reconnectAttempt))
        newTask.resume()
        listen(on: newTask)
        startPing()
    }

    private func listen(on ws: URLSessionWebSocketTask) {
        listenTask?.cancel()
        listenTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    let message = try await ws.receive()
                    guard let self else { return }
                    if let text = Self.string(from: message) {
                        self.handleText(text)
                    }
                } catch {
                    break
                }
            }
        }
    }

    private func startPing() {
        pingTask?.cancel()
        pingTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard let self, let ws = self.task, self.state == .connected else { continue }
                ws.sendPing { _ in }
            }
        }
    }

    private nonisolated static func string(from message: URLSessionWebSocketTask.Message) -> String? {
        switch message {
        case .string(let text): return text
        case .data(let data): return String(data: data, encoding: .utf8)
        @unknown default: return nil
        }
    }

    private func handleText(_ text: String) {
        guard let data = text.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return }

        if let id = dict["id"] as? String, let ok = dict["ok"] as? Bool {
            guard let continuation = pending.removeValue(forKey: id) else { return }
            if ok {
                continuation.resume(returning: JSONBox(value: dict["data"] as? [String: Any] ?? [:]))
            } else {
                let err = dict["error"] as? [String: Any]
                let code = err?["code"] as? String ?? "error"
                let message = err?["message"] as? String ?? "请求失败"
                continuation.resume(throwing: HostError.server(code: code, message: message))
            }
            return
        }
        if dict["event"] is String {
            onEvent?(dict)
        }
    }

    func request(_ type: String, _ params: [String: Any] = [:], timeout: Double = 30) async throws -> [String: Any] {
        guard let ws = task, state == .connected else { throw HostError.notConnected }
        requestCounter += 1
        let id = "r\(requestCounter)-\(Int(Date().timeIntervalSince1970))"
        var payload = params
        payload["id"] = id
        payload["type"] = type
        let data = try JSONSerialization.data(withJSONObject: payload)
        guard let text = String(data: data, encoding: .utf8) else { throw HostError.invalidResponse }

        let box = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<JSONBox, Error>) in
            pending[id] = continuation
            ws.send(.string(text)) { [weak self] error in
                guard let error else { return }
                Task { @MainActor [weak self] in
                    if let self, let cont = self.pending.removeValue(forKey: id) {
                        cont.resume(throwing: HostError.server(code: "send", message: error.localizedDescription))
                    }
                }
            }
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                if let self, let cont = self.pending.removeValue(forKey: id) {
                    cont.resume(throwing: HostError.timeout)
                }
            }
        }
        return box.value
    }

    private func failAllPending(_ error: Error) {
        let continuations = pending.values
        pending.removeAll()
        for continuation in continuations {
            continuation.resume(throwing: error)
        }
    }

    private func scheduleReconnect(reason: String) {
        guard shouldRun else { return }
        if state == .failed(reason) { return }
        reconnectAttempt += 1
        setState(.reconnecting(reconnectAttempt))
        failAllPending(HostError.notConnected)
        let delay = min(pow(2.0, Double(min(reconnectAttempt, 4))) * 0.5, 8.0)
        reconnectTask?.cancel()
        reconnectTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, self.shouldRun else { return }
            self.openSocket()
        }
    }
}

extension HostClient: URLSessionWebSocketDelegate, URLSessionTaskDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didOpenWithProtocol protocol: String?
    ) {
        Task { @MainActor [weak self] in
            guard let self, self.task === webSocketTask else { return }
            self.reconnectAttempt = 0
            self.setState(.connected)
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
        reason: Data?
    ) {
        Task { @MainActor [weak self] in
            guard let self, self.task === webSocketTask else { return }
            self.scheduleReconnect(reason: "closed")
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        Task { @MainActor [weak self] in
            guard let self, let wsTask = task as? URLSessionWebSocketTask, self.task === wsTask else { return }
            if let error {
                let nsError = error as NSError
                // -1011 = bad server response (e.g. 401 from WebSocket upgrade)
                if nsError.code == -1011 || nsError.localizedDescription.contains("401") {
                    self.shouldRun = false
                    self.failAllPending(HostError.authFailed)
                    self.setState(.failed("身份验证失败，请重新配对"))
                    return
                }
            }
            self.scheduleReconnect(reason: "completed")
        }
    }
}

// MARK: - Pairing

/// Sendable snapshot of the one-shot pairing response so the task group can cross isolation boundaries.
private struct PairEnvelope: Sendable {
    let ok: Bool
    let token: String?
    let workspace: String?
    let errorCode: String?
    let errorMessage: String?

    init(text: String) throws {
        guard let data = text.data(using: .utf8),
              let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { throw HostError.invalidResponse }
        if let err = dict["error"] as? [String: Any] {
            self.ok = false
            self.token = nil
            self.workspace = nil
            self.errorCode = err["code"] as? String ?? "error"
            self.errorMessage = err["message"] as? String ?? "配对失败"
            return
        }
        guard (dict["ok"] as? Bool) == true,
              let responseData = dict["data"] as? [String: Any],
              let token = responseData["token"] as? String
        else { throw HostError.invalidResponse }
        self.ok = true
        self.token = token
        self.workspace = responseData["workspace"] as? String
        self.errorCode = nil
        self.errorMessage = nil
    }
}

extension HostClient {
    static func pair(pairingString: String, deviceName: String, deviceId: String) async throws -> Machine {
        let payload = try PairingPayload.parse(pairingString)
        guard let url = URL(string: payload.url) else { throw HostError.invalidURL }

        let config = URLSessionConfiguration.ephemeral
        let session = URLSession(configuration: config)
        let ws = session.webSocketTask(with: url)
        ws.resume()
        defer {
            ws.cancel(with: .normalClosure, reason: nil)
            session.invalidateAndCancel()
        }

        let id = "pair-1"
        let body: [String: Any] = [
            "id": id,
            "type": "pair",
            "code": payload.code,
            "deviceName": deviceName,
            "deviceId": deviceId,
        ]
        let data = try JSONSerialization.data(withJSONObject: body)
        guard let text = String(data: data, encoding: .utf8) else { throw HostError.invalidResponse }
        try await ws.send(.string(text))

        let response: PairEnvelope = try await withThrowingTaskGroup(of: PairEnvelope.self) { group in
            group.addTask {
                let message = try await ws.receive()
                guard let text = Self.string(from: message) else { throw HostError.invalidResponse }
                return try PairEnvelope(text: text)
            }
            group.addTask {
                try await Task.sleep(nanoseconds: 20_000_000_000)
                throw HostError.timeout
            }
            guard let first = try await group.next() else { throw HostError.invalidResponse }
            group.cancelAll()
            return first
        }

        if let code = response.errorCode {
            throw HostError.server(code: code, message: response.errorMessage ?? "配对失败")
        }
        guard response.ok, let token = response.token else {
            throw HostError.invalidResponse
        }
        let workspace = response.workspace ?? payload.workspace
        return Machine(
            deviceId: deviceId,
            name: payload.machine,
            url: payload.url,
            workspace: workspace,
            token: token,
            lastConnectedAt: Date().timeIntervalSince1970
        )
    }
}
