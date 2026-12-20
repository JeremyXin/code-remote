import SwiftUI
import WebKit

@MainActor
final class TerminalController: ObservableObject {
    let sessionId: String
    @Published var exited = false
    @Published var attached = false
    @Published var errorMessage: String?
    @Published var info: TerminalInfo?
    @Published var keyboardVisible = false

    weak var webView: WKWebView?
    weak var inputField: UITextField?
    private var subId: UUID?
    private var lastSeq = 0
    private var pageLoaded = false
    private var attaching = false
    private var buffered: [[String: Any]] = []

    init(sessionId: String) {
        self.sessionId = sessionId
    }

    func start(model: AppModel) {
        guard subId == nil else { return }
        subId = model.subscribe { [weak self] event in
            self?.handleIncoming(event)
        }
    }

    func stop(model: AppModel) {
        if let subId {
            model.unsubscribe(subId)
            self.subId = nil
        }
        inputField?.resignFirstResponder()
    }

    func focusInput() {
        inputField?.becomeFirstResponder()
    }

    func dismissKeyboard() {
        inputField?.resignFirstResponder()
    }

    func pageReady(model: AppModel) {
        pageLoaded = true
        Task { await attach(model: model) }
    }

    func attach(model: AppModel) async {
        guard !attaching, !attached else { return }
        attaching = true
        defer { attaching = false }
        do {
            let response = try await model.request("terminal.attach", ["sessionId": sessionId], timeout: 15)
            if let infoDict = response["info"] as? [String: Any] {
                info = JSONHelper.decode(TerminalInfo.self, from: infoDict)
            }
            if let chunks = response["chunks"] as? [[String: Any]] {
                for chunk in chunks {
                    if let seq = chunk["seq"] as? Int, seq > lastSeq {
                        lastSeq = seq
                    }
                    if let data = chunk["data"] as? String {
                        write(data)
                    }
                }
            }
            if let info, !info.alive {
                exited = true
            }
            attached = true
            let queued = buffered
            buffered = []
            for item in queued {
                processOutput(item)
            }
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func reconnect(model: AppModel) async {
        attached = false
        pageLoaded = true
        await attach(model: model)
    }

    private func handleIncoming(_ event: [String: Any]) {
        guard let name = event["event"] as? String,
              let data = event["data"] as? [String: Any],
              (data["sessionId"] as? String) == sessionId
        else { return }

        switch name {
        case "terminal.output":
            if !attached || !pageLoaded {
                buffered.append(data)
            } else {
                processOutput(data)
            }
        case "terminal.exit":
            exited = true
            if let info {
                self.info = TerminalInfo(
                    sessionId: info.sessionId,
                    cwd: info.cwd,
                    title: info.title,
                    alive: false,
                    createdAt: info.createdAt,
                    cols: info.cols,
                    rows: info.rows
                )
            }
        default:
            break
        }
    }

    private func processOutput(_ data: [String: Any]) {
        guard let seq = data["seq"] as? Int, seq > lastSeq else { return }
        lastSeq = seq
        if let b64 = data["data"] as? String {
            write(b64)
        }
    }

    private func write(_ base64: String) {
        guard pageLoaded, let webView else { return }
        webView.evaluateJavaScript("window.crTerm && window.crTerm.writeB64('\(base64)');", completionHandler: nil)
    }
}

struct TerminalView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("settings.showKeyBar") private var showKeyBar = true

    let title: String
    @StateObject private var controller: TerminalController
    @State private var showManager = false
    @State private var showInfo = false

    private let terminalBackground = Color(red: 0.05, green: 0.07, blue: 0.09)

    init(sessionId: String, title: String) {
        self.title = title
        _controller = StateObject(wrappedValue: TerminalController(sessionId: sessionId))
    }

    var body: some View {
        VStack(spacing: 0) {
            if controller.exited {
                HStack(spacing: 6) {
                    Image(systemName: "power")
                        .foregroundStyle(.secondary)
                    Text("终端会话已退出")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(.secondarySystemBackground))
            }
            if let error = controller.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(8)
            }
            TerminalWebView(
                controller: controller,
                onInput: { text in
                    send(text)
                },
                onResize: { cols, rows in
                    resize(cols: cols, rows: rows)
                },
                onReady: {
                    controller.pageReady(model: model)
                },
                onKeyboardVisibilityChange: { visible in
                    controller.keyboardVisible = visible
                }
            )
            .background(terminalBackground)
            if showKeyBar {
                keyBar
            } else if controller.keyboardVisible {
                dismissOnlyBar
            }
        }
        .background(terminalBackground)
        .navigationTitle(title.isEmpty ? "终端" : title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        controller.dismissKeyboard()
                        showManager = true
                    } label: {
                        Label("管理终端会话…", systemImage: "list.bullet.rectangle")
                    }
                    .accessibilityIdentifier("manageTerminalsMenuItem")

                    Button {
                        controller.dismissKeyboard()
                        showInfo = true
                    } label: {
                        Label("终端信息", systemImage: "info.circle")
                    }
                    .accessibilityIdentifier("terminalInfoMenuItem")

                    Button {
                        controller.dismissKeyboard()
                        refit()
                    } label: {
                        Label("重置尺寸", systemImage: "arrow.clockwise")
                    }

                    Divider()

                    Button(role: .destructive) {
                        killAndDismiss()
                    } label: {
                        Label("结束终端会话", systemImage: "xmark.circle")
                    }
                    .accessibilityIdentifier("killTerminalButton")
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityIdentifier("terminalMenuButton")
            }
        }
        .navigationDestination(isPresented: $showManager) {
            TerminalManagerView()
                .environmentObject(model)
        }
        .sheet(isPresented: $showInfo) {
            TerminalInfoSheet(controller: controller, title: title)
                .presentationDetents([.medium])
        }
        .onAppear {
            controller.start(model: model)
        }
        .onDisappear {
            controller.stop(model: model)
        }
    }

    // MARK: - Bars

    private var keyBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if controller.keyboardVisible {
                    Button {
                        controller.dismissKeyboard()
                    } label: {
                        Image(systemName: "keyboard.chevron.compact.down")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dismissKeyboardButton")
                }
                keyButton("esc", "\u{1b}")
                keyButton("tab", "\t")
                keyButton("^C", "\u{03}")
                keyButton("^D", "\u{04}")
                keyButton("↑", "\u{1b}[A")
                keyButton("↓", "\u{1b}[B")
                keyButton("←", "\u{1b}[D")
                keyButton("→", "\u{1b}[C")
                keyButton("|", "|")
                keyButton("~", "~")
                keyButton("-", "-")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
        }
        .background(Color(red: 0.09, green: 0.11, blue: 0.13))
    }

    private var dismissOnlyBar: some View {
        HStack {
            Spacer()
            Button {
                controller.dismissKeyboard()
            } label: {
                Label("收起键盘", systemImage: "keyboard.chevron.compact.down")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.12))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("dismissKeyboardButton")
            Spacer()
        }
        .padding(.vertical, 6)
        .background(Color(red: 0.09, green: 0.11, blue: 0.13))
    }

    private func keyButton(_ label: String, _ text: String) -> some View {
        Button {
            send(text)
        } label: {
            Text(label)
                .font(.system(.footnote, design: .monospaced).weight(.medium))
                .foregroundStyle(.white.opacity(0.92))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("key-\(label)")
    }

    // MARK: - Actions

    private func send(_ text: String) {
        let b64 = Data(text.utf8).base64EncodedString()
        Task {
            _ = try? await model.request("terminal.input", ["sessionId": controller.sessionId, "data": b64], timeout: 10)
        }
    }

    private func resize(cols: Int, rows: Int) {
        Task {
            _ = try? await model.request("terminal.resize", ["sessionId": controller.sessionId, "cols": cols, "rows": rows], timeout: 10)
        }
    }

    private func refit() {
        Task {
            _ = try? await model.request("terminal.resize", ["sessionId": controller.sessionId, "cols": 80, "rows": 24])
            if let webView = controller.webView {
                webView.evaluateJavaScript("window.crTerm && window.crTerm.fit();", completionHandler: nil)
            }
        }
    }

    private func killAndDismiss() {
        controller.dismissKeyboard()
        Task {
            _ = try? await model.request("terminal.kill", ["sessionId": controller.sessionId], timeout: 10)
            await model.refreshSessions()
            dismiss()
        }
    }
}

struct TerminalInfoSheet: View {
    @ObservedObject var controller: TerminalController
    let title: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("会话") {
                    LabeledContent("名称", value: title.isEmpty ? "终端" : title)
                    LabeledContent("会话 ID", value: String(controller.sessionId.prefix(8)) + "…")
                    LabeledContent("状态", value: controller.exited ? "已退出" : "运行中")
                }
                if let info = controller.info {
                    Section("主机信息") {
                        LabeledContent("工作目录", value: info.cwd)
                        LabeledContent("尺寸", value: "\(info.cols) × \(info.rows)")
                        LabeledContent("创建时间", value: formattedDate(info.createdAt))
                    }
                } else {
                    Section {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("正在加载会话信息…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("终端信息")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func formattedDate(_ millis: Double) -> String {
        let date = Date(timeIntervalSince1970: millis / 1000)
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

// MARK: - Web view + native keyboard bridge

/// Invisible native text field that owns the system keyboard (with the 123/ABC switch, IME
/// and dictation). Keystrokes are forwarded to the PTY through `onInput`.
final class TerminalInputField: UITextField {
    var onBackspace: (() -> Void)?

    override func deleteBackward() {
        if markedTextRange != nil {
            super.deleteBackward()
        } else {
            onBackspace?()
        }
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        false
    }
}

struct TerminalWebView: UIViewRepresentable {
    let controller: TerminalController
    let onInput: (String) -> Void
    let onResize: (Int, Int) -> Void
    let onReady: () -> Void
    let onKeyboardVisibilityChange: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onInput: onInput,
            onResize: onResize,
            onReady: onReady,
            onKeyboardVisibilityChange: onKeyboardVisibilityChange
        )
    }

    func makeUIView(context: Context) -> UIView {
        let background = UIColor(red: 0.05, green: 0.07, blue: 0.09, alpha: 1)
        let container = UIView()
        container.backgroundColor = background

        let contentController = WKUserContentController()
        contentController.add(context.coordinator, name: "term")
        let config = WKWebViewConfiguration()
        config.userContentController = contentController
        config.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = background
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.backgroundColor = background
        container.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: container.topAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])

        let field = TerminalInputField(frame: .zero)
        field.translatesAutoresizingMaskIntoConstraints = false
        field.alpha = 0.02
        field.textColor = .clear
        field.tintColor = .clear
        field.backgroundColor = .clear
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.spellCheckingType = .no
        field.smartQuotesType = .no
        field.smartDashesType = .no
        field.smartInsertDeleteType = .no
        field.keyboardAppearance = .dark
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.editingChanged(_:)), for: .editingChanged)
        field.accessibilityIdentifier = "terminalInputField"
        container.addSubview(field)
        NSLayoutConstraint.activate([
            field.widthAnchor.constraint(equalToConstant: 1),
            field.heightAnchor.constraint(equalToConstant: 1),
            field.topAnchor.constraint(equalTo: container.topAnchor),
            field.leadingAnchor.constraint(equalTo: container.leadingAnchor),
        ])

        let coordinator = context.coordinator
        field.onBackspace = { [weak coordinator] in
            coordinator?.handleBackspace()
        }

        coordinator.webView = webView
        coordinator.inputField = field
        controller.webView = webView
        controller.inputField = field

        if let url = Bundle.main.url(forResource: "terminal", withExtension: "html", subdirectory: "web")
            ?? Bundle.main.url(forResource: "terminal", withExtension: "html") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, UITextFieldDelegate {
        let onInput: (String) -> Void
        let onResize: (Int, Int) -> Void
        let onReady: () -> Void
        let onKeyboardVisibilityChange: (Bool) -> Void
        weak var webView: WKWebView?
        weak var inputField: TerminalInputField?

        init(
            onInput: @escaping (String) -> Void,
            onResize: @escaping (Int, Int) -> Void,
            onReady: @escaping () -> Void,
            onKeyboardVisibilityChange: @escaping (Bool) -> Void
        ) {
            self.onInput = onInput
            self.onResize = onResize
            self.onReady = onReady
            self.onKeyboardVisibilityChange = onKeyboardVisibilityChange
        }

        func handleBackspace() {
            onInput("\u{7f}")
        }

        @objc func editingChanged(_ field: UITextField) {
            guard field.markedTextRange == nil else { return }
            let text = field.text ?? ""
            if !text.isEmpty {
                onInput(text)
                field.text = ""
            }
        }

        // UIKit text input delegate

        func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            if textField.markedTextRange != nil {
                // Let IME composition update the hidden field; editingChanged forwards it once committed.
                return true
            }
            if string.isEmpty {
                // Deletion is routed through deleteBackward().
                return false
            }
            return true
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            if textField.markedTextRange != nil { return false }
            onInput("\r")
            return false
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            onKeyboardVisibilityChange(true)
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            onKeyboardVisibilityChange(false)
        }

        // WKScriptMessageHandler

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
            if type == "input", let data = body["data"] as? String {
                onInput(data)
            } else if type == "resize", let cols = body["cols"] as? Int, let rows = body["rows"] as? Int {
                onResize(cols, rows)
            } else if type == "focus" {
                inputField?.becomeFirstResponder()
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            onReady()
        }
    }
}
