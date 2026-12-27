import SwiftUI
import WebKit

struct TerminalHistoryState: Equatable {
    enum Mode: String {
        case normal
        case tui
        case altKeys = "alt-keys"
    }

    enum Edge: String {
        case none
        case top
        case empty
        case offline
        case exited
    }

    var active = false
    var mode: Mode = .normal
    var linesFromBottom = 0
    var scrolling = false
    var edge: Edge = .none

    init(
        active: Bool = false,
        mode: Mode = .normal,
        linesFromBottom: Int = 0,
        scrolling: Bool = false,
        edge: Edge = .none
    ) {
        self.active = active
        self.mode = mode
        self.linesFromBottom = linesFromBottom
        self.scrolling = scrolling
        self.edge = edge
    }

    init(payload: [String: Any]) {
        self.init(
            active: Self.bool(payload["active"]),
            mode: Mode(rawValue: payload["mode"] as? String ?? "normal") ?? .normal,
            linesFromBottom: Self.int(payload["linesFromBottom"]),
            scrolling: Self.bool(payload["scrolling"]),
            edge: Edge(rawValue: payload["edge"] as? String ?? "none") ?? .none
        )
    }

    private static func bool(_ value: Any?) -> Bool {
        if let value = value as? Bool { return value }
        if let value = value as? NSNumber { return value.boolValue }
        return false
    }

    private static func int(_ value: Any?) -> Int {
        if let value = value as? Int { return value }
        if let value = value as? NSNumber { return value.intValue }
        if let value = value as? Double { return Int(value) }
        return 0
    }

    var hudText: String? {
        guard scrolling else { return nil }
        switch edge {
        case .offline: return "已断线，暂无法滚动会话历史"
        case .exited: return "会话已退出，无法继续滚动"
        case .empty: return "暂无更早历史"
        case .top: return "已到最早内容"
        case .none:
            if mode == .normal {
                return linesFromBottom > 0 ? "历史 · 距最新 \(linesFromBottom) 行" : nil
            }
            return "正在浏览历史"
        }
    }

    var hudAccessibilityLabel: String {
        switch edge {
        case .offline: return "连接已断开，暂无法滚动会话历史"
        case .exited: return "会话已退出，无法继续滚动会话历史"
        case .empty: return "当前没有更早的历史内容"
        case .top: return "已到达最早的历史内容"
        case .none:
            if mode == .normal {
                return "正在浏览历史，距离最新还有 \(linesFromBottom) 行"
            }
            return "正在浏览终端历史"
        }
    }
}

@MainActor
final class TerminalController: ObservableObject {
    let sessionId: String
    @Published var exited = false
    @Published var attached = false
    @Published var errorMessage: String?
    @Published var info: TerminalInfo?
    @Published var keyboardVisible = false
    @Published var stickyCtrl = false
    @Published var history = TerminalHistoryState()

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

    func toggleKeyboard() {
        if keyboardVisible {
            dismissKeyboard()
        } else {
            focusInput()
        }
    }

    func toggleStickyCtrl() {
        stickyCtrl.toggle()
    }

    func updateHistory(_ body: [String: Any]) {
        let next = TerminalHistoryState(payload: body)
        if next != history {
            history = next
        }
    }

    func scrollToBottom() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        webView?.evaluateJavaScript("window.crTerm && window.crTerm.scrollToBottom();", completionHandler: nil)
        UIAccessibility.post(notification: .announcement, argument: "已回到最新内容")
    }

    func notifyKeySent(_ text: String) {
        guard let webView else { return }
        let escaped = Self.jsStringLiteral(text)
        webView.evaluateJavaScript("window.crTerm && window.crTerm.notifyKeySent(\(escaped));", completionHandler: nil)
    }

    nonisolated static func jsStringLiteral(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              let array = String(data: data, encoding: .utf8),
              array.count >= 2
        else { return "\"\"" }
        return String(array.dropFirst().dropLast())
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
                    rows: info.rows,
                    terminalKind: info.terminalKind,
                    claudeSessionId: info.claudeSessionId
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("settings.showKeyBar") private var showKeyBar = true

    let initialTitle: String
    @StateObject private var controller: TerminalController
    @State private var displayTitle: String
    @State private var showManager = false
    @State private var showInfo = false
    @State private var showExtraKeys = false
    @State private var showRename = false
    @State private var renameText = ""

    private let terminalBackground = Theme.terminalBg

    init(sessionId: String, title: String) {
        self.initialTitle = title
        _displayTitle = State(initialValue: title)
        _controller = StateObject(wrappedValue: TerminalController(sessionId: sessionId))
    }

    var body: some View {
        terminalContent
            .background(terminalBackground)
            .navigationTitle(displayTitle.isEmpty ? "终端" : displayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar { terminalToolbar }
            .navigationDestination(isPresented: $showManager) {
                TerminalManagerView()
                    .environmentObject(model)
            }
            .sheet(isPresented: $showInfo) {
                TerminalInfoSheet(controller: controller, title: displayTitle)
                    .presentationDetents([.medium])
            }
            .alert("重命名终端", isPresented: $showRename) {
                TextField("终端名称", text: $renameText)
                    .accessibilityIdentifier("renameTerminalField")
                Button("取消", role: .cancel) {}
                Button("保存") { commitRename() }
                    .disabled(renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } message: {
                Text("名称会同步到终端列表和历史记录。")
            }
            .onAppear {
                controller.start(model: model)
            }
            .onDisappear {
                controller.stop(model: model)
            }
    }

    private var terminalContent: some View {
        VStack(spacing: 0) {
            statusBanners
            terminalWebView
            bottomBars
        }
    }

    @ViewBuilder
    private var statusBanners: some View {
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
    }

    private var terminalWebView: some View {
        TerminalWebView(
            controller: controller,
            isConnected: model.state.isConnected,
            reduceMotion: reduceMotion,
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
        .overlay { terminalOverlay }
        .animation(
            reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.26, dampingFraction: 1.0),
            value: controller.history.active
        )
        .animation(
            reduceMotion ? .easeOut(duration: 0.15) : .easeOut(duration: 0.22),
            value: controller.history.hudText != nil
        )
        .sensoryFeedback(.selection, trigger: controller.history.edge) { _, newValue in
            newValue == .top || newValue == .empty
        }
    }

    private var terminalOverlay: some View {
        ZStack {
            if let hudText = controller.history.hudText {
                VStack {
                    historyHUD(hudText)
                    Spacer()
                }
                .padding(.top, 10)
                .frame(maxWidth: .infinity)
                .allowsHitTesting(false)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
            if controller.history.active {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        backToLatestButton
                    }
                }
                .padding(.trailing, 14)
                .padding(.bottom, 12)
                .transition(
                    reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .scale(scale: 0.94, anchor: .bottomTrailing))
                )
            }
        }
    }

    @ViewBuilder
    private var bottomBars: some View {
        if showKeyBar {
            if showExtraKeys {
                extraKeysPanel
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if controller.stickyCtrl {
                stickyCtrlBanner
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            keyBar
        } else {
            dismissOnlyBar
        }
    }

    @ToolbarContentBuilder
    private var terminalToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button {
                    controller.dismissKeyboard()
                    renameText = displayTitle
                    showRename = true
                } label: {
                    Label("重命名终端…", systemImage: "pencil")
                }
                .accessibilityIdentifier("renameTerminalMenuItem")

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

    // MARK: - Bars

    private var keyBar: some View {
        HStack(spacing: 8) {
            // Always-visible keyboard toggle: shows "pop keyboard up" when hidden, "hide" when visible.
            Button {
                controller.toggleKeyboard()
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    Image(systemName: controller.keyboardVisible ? "keyboard.chevron.compact.down" : "keyboard")
                        .font(.system(size: 15, weight: .semibold))
                    if !controller.keyboardVisible {
                        Image(systemName: "chevron.up.circle.fill")
                            .font(.system(size: 9, weight: .bold))
                            .offset(x: 4, y: 3)
                    }
                }
                .foregroundStyle(controller.keyboardVisible ? Color.white.opacity(0.9) : Theme.accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(minHeight: 33)
                .background(
                    LinearGradient(
                        colors: [Theme.keycapTop, Theme.keycapBottom],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(controller.keyboardVisible ? Theme.keycapRim : Theme.accent.opacity(0.45), lineWidth: 0.8)
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(controller.keyboardVisible ? "dismissKeyboardButton" : "showKeyboardButton")
            .accessibilityLabel(controller.keyboardVisible ? "收起键盘" : "显示键盘")

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    keyButton("⇧tab", "\u{1b}[Z", identifier: "key-⇧tab")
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
            }
            .frame(maxWidth: .infinity)

            // Sticky Ctrl: arms Ctrl for the next character typed on the system keyboard.
            Button {
                controller.toggleStickyCtrl()
            } label: {
                Text("Ctrl")
                    .font(.system(.footnote, design: .monospaced).weight(.semibold))
                    .foregroundStyle(controller.stickyCtrl ? Color.white : Color.white.opacity(0.92))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(minHeight: 33)
                    .background(
                        controller.stickyCtrl
                            ? AnyShapeStyle(Theme.accent)
                            : AnyShapeStyle(LinearGradient(colors: [Theme.keycapTop, Theme.keycapBottom], startPoint: .top, endPoint: .bottom))
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(controller.stickyCtrl ? Color.white.opacity(0.25) : Theme.keycapRim, lineWidth: 0.8)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("ctrlToggleButton")
            .accessibilityLabel(controller.stickyCtrl ? "Ctrl 已按下，等待下一个按键" : "Ctrl 组合键")

            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    showExtraKeys.toggle()
                }
            } label: {
                HStack(spacing: 3) {
                    Text(showExtraKeys ? "收起" : "更多")
                        .font(.system(.footnote, design: .monospaced).weight(.medium))
                    Image(systemName: showExtraKeys ? "chevron.down" : "chevron.up")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(showExtraKeys ? Color.white : Color.white.opacity(0.92))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(minHeight: 33)
                .background(
                    showExtraKeys
                        ? AnyShapeStyle(Color.white.opacity(0.22))
                        : AnyShapeStyle(LinearGradient(colors: [Theme.keycapTop, Theme.keycapBottom], startPoint: .top, endPoint: .bottom))
                )
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Theme.keycapRim, lineWidth: 0.8)
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("extraKeysToggleButton")
            .accessibilityLabel(showExtraKeys ? "收起更多快捷键" : "更多快捷键")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Theme.terminalChrome)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.6)
        }
        .sensoryFeedback(.selection, trigger: controller.stickyCtrl)
        .sensoryFeedback(.selection, trigger: showExtraKeys)
    }

    private var stickyCtrlBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "control")
                .font(.system(size: 12, weight: .semibold))
            Text("Ctrl 已按下 · 按一个键发送组合键（C 中断 / D 退出 / L 清屏）")
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            Button("取消") {
                controller.stickyCtrl = false
            }
            .font(.system(size: 12, weight: .semibold))
            .buttonStyle(.plain)
            .accessibilityIdentifier("cancelCtrlButton")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.accent)
    }

    private var extraKeysPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "command")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                Text("常用快捷键 · 终端区上下滑动可直接翻看历史")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    extraKeyButton("⇧Tab", "切换模式", "\u{1b}[Z", identifier: "key-shiftTab")
                    extraKeyButton("^C", "中断", "\u{03}", identifier: "key-ctrlC")
                    extraKeyButton("^D", "退出/EOF", "\u{04}", identifier: "key-ctrlD")
                    extraKeyButton("^Z", "挂起", "\u{1a}", identifier: "key-ctrlZ")
                    extraKeyButton("^L", "清屏", "\u{0c}", identifier: "key-ctrlL")
                    extraKeyButton("^R", "历史搜索", "\u{12}", identifier: "key-ctrlR")
                    extraKeyButton("^U", "清行", "\u{15}", identifier: "key-ctrlU")
                    extraKeyButton("^W", "删词", "\u{17}", identifier: "key-ctrlW")
                    extraKeyButton("^A", "行首", "\u{01}", identifier: "key-ctrlA")
                    extraKeyButton("^E", "行尾", "\u{05}", identifier: "key-ctrlE")
                    extraKeyButton("Home", "行首", "\u{1b}[H", identifier: "key-Home")
                    extraKeyButton("End", "行尾", "\u{1b}[F", identifier: "key-End")
                    extraKeyButton("PgUp", "上翻页", "\u{1b}[5~", identifier: "key-PgUp")
                    extraKeyButton("PgDn", "下翻页", "\u{1b}[6~", identifier: "key-PgDn")
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.terminalPanel)
    }

    private func extraKeyButton(_ label: String, _ hint: String, _ text: String, identifier: String) -> some View {
        Button {
            send(text)
        } label: {
            VStack(spacing: 2) {
                Text(label)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                Text(hint)
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                LinearGradient(colors: [Theme.keycapTop, Theme.keycapBottom], startPoint: .top, endPoint: .bottom)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Theme.keycapRim, lineWidth: 0.7)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private var dismissOnlyBar: some View {
        HStack {
            Spacer()
            Button {
                controller.toggleKeyboard()
            } label: {
                Label(
                    controller.keyboardVisible ? "收起键盘" : "显示键盘",
                    systemImage: controller.keyboardVisible ? "keyboard.chevron.compact.down" : "keyboard"
                )
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white.opacity(0.9))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.12))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(controller.keyboardVisible ? "dismissKeyboardButton" : "showKeyboardButton")
            Spacer()
        }
        .padding(.vertical, 6)
        .background(Theme.terminalChrome)
    }

    private func keyButton(_ label: String, _ text: String, identifier: String? = nil) -> some View {
        Button {
            send(text)
        } label: {
            Text(label)
                .font(.system(.footnote, design: .monospaced).weight(.medium))
                .foregroundStyle(.white.opacity(0.92))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(minHeight: 33)
                .background(
                    LinearGradient(colors: [Theme.keycapTop, Theme.keycapBottom], startPoint: .top, endPoint: .bottom)
                )
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Theme.keycapRim, lineWidth: 0.7)
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier ?? "key-\(label)")
    }

    // MARK: - History browsing overlays

    private func historyHUD(_ text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "arrow.up.and.down")
                .font(.system(size: 10, weight: .semibold))
                .accessibilityHidden(true)
            Text(text)
                .font(Theme.caption(11.5, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .accessibilityIdentifier("terminalHistoryHUD")
                .accessibilityLabel(controller.history.hudAccessibilityLabel)
        }
        .foregroundStyle(Color.white.opacity(0.82))
        .padding(.horizontal, 11)
        .padding(.vertical, 5)
        .background {
            ZStack {
                Capsule().fill(.ultraThinMaterial)
                Capsule().fill(Color(red: 0.08, green: 0.09, blue: 0.11).opacity(0.82))
            }
            .environment(\.colorScheme, .dark)
        }
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
    }

    private var backToLatestButton: some View {
        Button {
            controller.scrollToBottom()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.down")
                    .font(.system(size: 11, weight: .semibold))
                    .accessibilityHidden(true)
                Text("回到最新")
                    .font(Theme.caption(12.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(Color.white.opacity(0.95))
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .background {
                ZStack {
                    Capsule().fill(.ultraThinMaterial)
                    Capsule().fill(Color(red: 0.11, green: 0.12, blue: 0.15).opacity(0.84))
                }
                .environment(\.colorScheme, .dark)
            }
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8))
            .clipShape(Capsule())
            .shadow(color: Color.black.opacity(0.45), radius: 12, x: 0, y: 5)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Capsule())
        }
        .buttonStyle(TerminalPillButtonStyle())
        .accessibilityIdentifier("terminalBackToLatestButton")
        .accessibilityLabel("回到最新内容")
        .accessibilityHint("滚动回终端底部最新输出")
    }

    // MARK: - Actions

    private func send(_ text: String) {
        let notifiesHistory = text == "\u{1b}[5~" || text == "\u{1b}[6~" || !text.hasPrefix("\u{1b}")
        if notifiesHistory {
            controller.notifyKeySent(text)
        }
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
                _ = try? await webView.evaluateJavaScript("window.crTerm && window.crTerm.fit();")
            }
        }
    }

    private func commitRename() {
        let newTitle = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newTitle.isEmpty else { return }
        showRename = false
        Task {
            do {
                let response = try await model.request(
                    "terminal.rename",
                    ["sessionId": controller.sessionId, "title": newTitle],
                    timeout: 10
                )
                displayTitle = response["title"] as? String ?? newTitle
                await model.refreshSessions()
            } catch {
                controller.errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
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
    var onSpecialKey: ((String) -> Void)?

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

    // Hardware keyboard (Mac Simulator / Bluetooth keyboard) shortcuts commonly used by terminal apps.
    override var keyCommands: [UIKeyCommand]? {
        var commands: [UIKeyCommand] = []
        commands.append(UIKeyCommand(title: "Shift+Tab", action: #selector(handleShiftTab), input: "\t", modifierFlags: .shift))
        commands.append(UIKeyCommand(title: "Esc", action: #selector(handleEscape), input: UIKeyCommand.inputEscape, modifierFlags: []))
        commands.append(UIKeyCommand(title: "Up", action: #selector(handleArrowUp), input: UIKeyCommand.inputUpArrow, modifierFlags: []))
        commands.append(UIKeyCommand(title: "Down", action: #selector(handleArrowDown), input: UIKeyCommand.inputDownArrow, modifierFlags: []))
        commands.append(UIKeyCommand(title: "Left", action: #selector(handleArrowLeft), input: UIKeyCommand.inputLeftArrow, modifierFlags: []))
        commands.append(UIKeyCommand(title: "Right", action: #selector(handleArrowRight), input: UIKeyCommand.inputRightArrow, modifierFlags: []))
        for letter in "acdeklruwz" {
            commands.append(UIKeyCommand(title: "Ctrl+\(letter.uppercased())", action: #selector(handleControlKey(_:)), input: String(letter), modifierFlags: .control))
        }
        return commands
    }

    @objc private func handleShiftTab() { onSpecialKey?("\u{1b}[Z") }
    @objc private func handleEscape() { onSpecialKey?("\u{1b}") }
    @objc private func handleArrowUp() { onSpecialKey?("\u{1b}[A") }
    @objc private func handleArrowDown() { onSpecialKey?("\u{1b}[B") }
    @objc private func handleArrowLeft() { onSpecialKey?("\u{1b}[D") }
    @objc private func handleArrowRight() { onSpecialKey?("\u{1b}[C") }

    @objc private func handleControlKey(_ command: UIKeyCommand) {
        guard let input = command.input?.lowercased(), let scalar = input.unicodeScalars.first else { return }
        if let mapped = TerminalWebView.Coordinator.controlCharacter(for: scalar) {
            onSpecialKey?(mapped)
        }
    }
}

struct TerminalWebView: UIViewRepresentable {
    let controller: TerminalController
    let isConnected: Bool
    let reduceMotion: Bool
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
        field.alpha = 1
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
        field.onSpecialKey = { [weak coordinator] text in
            coordinator?.sendSpecial(text)
        }

        coordinator.controller = controller
        coordinator.webView = webView
        coordinator.inputField = field
        coordinator.setEnvironment(connected: isConnected, reduceMotion: reduceMotion, exited: controller.exited)
        controller.webView = webView
        controller.inputField = field

        if let url = Bundle.main.url(forResource: "terminal", withExtension: "html", subdirectory: "web")
            ?? Bundle.main.url(forResource: "terminal", withExtension: "html") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.setEnvironment(
            connected: isConnected,
            reduceMotion: reduceMotion,
            exited: controller.exited
        )
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, UITextFieldDelegate {
        let onInput: (String) -> Void
        let onResize: (Int, Int) -> Void
        let onReady: () -> Void
        let onKeyboardVisibilityChange: (Bool) -> Void
        weak var controller: TerminalController?
        weak var webView: WKWebView?
        weak var inputField: TerminalInputField?
        private var desiredConnected = true
        private var desiredReduceMotion = false
        private var desiredExited = false
        private var lastSentConnected: Bool?
        private var lastSentReduceMotion: Bool?
        private var lastSentExited: Bool?

        func setEnvironment(connected: Bool, reduceMotion: Bool, exited: Bool) {
            desiredConnected = connected
            desiredReduceMotion = reduceMotion
            desiredExited = exited
            applyEnvironment(force: false)
        }

        func applyEnvironment(force: Bool) {
            guard let webView else { return }
            var calls: [String] = []
            if force || lastSentConnected != desiredConnected {
                lastSentConnected = desiredConnected
                calls.append("setConnected(\(desiredConnected ? "true" : "false"))")
            }
            if force || lastSentReduceMotion != desiredReduceMotion {
                lastSentReduceMotion = desiredReduceMotion
                calls.append("setReduceMotion(\(desiredReduceMotion ? "true" : "false"))")
            }
            if force || lastSentExited != desiredExited {
                lastSentExited = desiredExited
                calls.append("setExited(\(desiredExited ? "true" : "false"))")
            }
            guard !calls.isEmpty else { return }
            let js = "window.crTerm && (" + calls.map { "window.crTerm.\($0)" }.joined(separator: ", ") + ");"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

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

        func sendSpecial(_ sequence: String) {
            onInput(sequence)
        }

        /// Map a single typed character to its control character when sticky Ctrl is armed.
        static func controlCharacter(for scalar: Unicode.Scalar) -> String? {
            let v = scalar.value
            switch v {
            case 0x61...0x7A, 0x41...0x5A: // a-z / A-Z -> Ctrl+A..Ctrl+Z
                guard let ctrl = Unicode.Scalar(v & 0x1F) else { return nil }
                return String(Character(ctrl))
            case 0x40: return "\u{00}" // @
            case 0x5B: return "\u{1B}" // [
            case 0x5C: return "\u{1C}" // backslash
            case 0x5D: return "\u{1D}" // ]
            case 0x5E: return "\u{1E}" // ^
            case 0x5F: return "\u{1F}" // _
            case 0x3F: return "\u{7F}" // ?
            default: return nil
            }
        }

        @objc func editingChanged(_ field: UITextField) {
            guard field.markedTextRange == nil else { return }
            let text = field.text ?? ""
            guard !text.isEmpty else { return }
            field.text = ""
            if controller?.stickyCtrl == true {
                controller?.stickyCtrl = false
                if text.unicodeScalars.count == 1,
                   let scalar = text.unicodeScalars.first,
                   let mapped = Self.controlCharacter(for: scalar) {
                    onInput(mapped)
                    return
                }
            }
            onInput(text)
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
            } else if type == "history" {
                controller?.updateHistory(body)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            applyEnvironment(force: true)
            onReady()
        }
    }
}

private struct TerminalPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.84 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
