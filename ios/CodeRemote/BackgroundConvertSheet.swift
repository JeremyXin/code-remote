import SwiftUI

/// Shared command builder and guidance copy for converting interactive Claude sessions
/// into background sessions that both PC terminals and Code Remote can `claude attach` to.
enum ClaudeTerminalGuidance {
    static func backgroundResumeCommand(sessionId: String) -> String {
        let escaped = sessionId.replacingOccurrences(of: "'", with: "'\\''")
        return "claude --bg --resume '\(escaped)'"
    }

    static let stillInteractiveWarning = "尚未检测到后台会话。请确认电脑已退出原窗口并执行命令后重试。"
    static let sessionEndedWarning = "尚未检测到该会话，可能已在电脑上结束。"
}

/// Bottom sheet shown when the user taps 「终端接管」 on an interactive (non-background) PC session.
struct BackgroundConvertSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    let session: ClaudeActiveSession
    let onOpenedTerminal: (String, String) -> Void

    @State private var copied = false
    @State private var checking = false
    @State private var warning: String?
    @State private var copyResetTask: Task<Void, Never>?
    @State private var refreshTask: Task<Void, Never>?

    private var command: String {
        ClaudeTerminalGuidance.backgroundResumeCommand(sessionId: session.sessionId)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    Text("先转为后台会话")
                        .font(Theme.geist(17, weight: .semibold, relativeTo: .headline))
                        .tracking(-0.2)
                        .foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.inkSecondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("closeBackgroundConvertSheetButton")
                    .accessibilityLabel("关闭")
                }
                .padding(.top, 8)

                Text("电脑上的交互式会话无法直接接管。请先退出电脑上的该 Claude 窗口，再执行下方命令。")
                    .font(Theme.subhead(14))
                    .lineSpacing(3)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                    .padding(.bottom, 12)

                stepRow(number: 1, text: "在电脑退出这个 Claude 窗口")
                stepRow(number: 2, text: "在电脑终端执行（原项目目录下）：")

                ScrollView(.horizontal, showsIndicators: true) {
                    Text(command)
                        .font(Theme.geistMono(12.5, relativeTo: .footnote))
                        .foregroundStyle(Theme.ink)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 11)
                        .accessibilityIdentifier("backgroundConvertCommandText")
                }
                .background(Theme.surfaceSecondary)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Theme.border, lineWidth: 0.8)
                )
                .padding(.leading, 29)
                .padding(.top, 6)
                .padding(.bottom, 12)

                Text("执行后点「刷新并接管」；会话出现「后台会话」标记后，手机与电脑都可用 claude attach 实时同步。")
                    .font(Theme.caption(12))
                    .lineSpacing(3)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 12)

                if let warning {
                    Text(warning)
                        .font(Theme.caption(12))
                        .foregroundStyle(Theme.warn)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 10)
                        .accessibilityIdentifier("backgroundConvertWarning")
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 9) { actionButtons }
                    VStack(spacing: 9) { actionButtons }
                }

                Text(copied ? "已复制 · 到电脑终端粘贴执行" : "复制后到电脑终端粘贴执行")
                    .font(Theme.caption(11))
                    .foregroundStyle(Theme.inkTertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .accessibilityIdentifier("backgroundConvertFeedback")
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .background(Theme.canvas)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onDisappear {
            copyResetTask?.cancel()
            refreshTask?.cancel()
            refreshTask = nil
        }
    }

    @ViewBuilder
    private var actionButtons: some View {
        Button {
            copyCommand()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 12.5, weight: .medium))
                Text(copied ? "已复制" : "复制转换命令")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(MonolithPrimaryButtonStyle(compact: false, pill: true))
        .disabled(checking)
        .accessibilityIdentifier("copyBackgroundConvertCommandButton")

        Button {
            refreshAndTakeover()
        } label: {
            HStack(spacing: 6) {
                if checking {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(checking ? "检测中…" : "刷新并接管")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(MonolithSecondaryButtonStyle(compact: false, pill: true))
        .disabled(checking)
        .accessibilityIdentifier("refreshAndTakeoverButton")
    }

    private func stepRow(number: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text("\(number)")
                .font(Theme.geist(10.5, weight: .medium, relativeTo: .footnote))
                .foregroundStyle(Theme.inkSecondary)
                .frame(width: 20, height: 20)
                .background(Theme.surfaceSecondary, in: Circle())
            Text(text)
                .font(Theme.subhead(13.5))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 1)
        }
        .padding(.vertical, 4)
    }

    private func copyCommand() {
        UIPasteboard.general.string = command
        copied = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        copyResetTask?.cancel()
        copyResetTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            copied = false
        }
    }

    private func refreshAndTakeover() {
        guard !checking else { return }
        checking = true
        warning = nil
        refreshTask?.cancel()
        refreshTask = Task { @MainActor in
            defer {
                if !Task.isCancelled { checking = false }
            }
            guard model.state == .connected else {
                warning = "尚未连接到电脑，请检查连接后重试。"
                return
            }
            // Wait briefly if a session.updated refresh is already in flight, so we don't read a stale list.
            for _ in 0..<20 where model.isRefreshing {
                try? await Task.sleep(nanoseconds: 100_000_000)
                if Task.isCancelled { return }
            }
            await model.refreshSessions()
            guard !Task.isCancelled else { return }
            let active = model.sessionList?.claudeActive ?? []
            guard let match = active.first(where: { $0.sessionId == session.sessionId }) else {
                warning = ClaudeTerminalGuidance.sessionEndedWarning
                return
            }
            guard match.isBackground else {
                warning = ClaudeTerminalGuidance.stillInteractiveWarning
                return
            }
            do {
                let opened = try await model.openClaudeSessionInTerminal(sessionId: match.sessionId, fork: false)
                guard !Task.isCancelled else { return }
                checking = false
                dismiss()
                onOpenedTerminal(opened.sessionId, opened.title)
            } catch {
                guard !Task.isCancelled else { return }
                if let hostError = error as? HostError, hostError.serverCode == "background_required" {
                    warning = ClaudeTerminalGuidance.stillInteractiveWarning
                } else {
                    warning = HostError.userMessage(for: error)
                }
            }
        }
    }
}
