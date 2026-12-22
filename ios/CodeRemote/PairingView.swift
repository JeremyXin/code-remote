import SwiftUI

struct ScanPairingSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            QRScannerView { code in
                dismiss()
                Task { await model.pair(code) }
            }
            .ignoresSafeArea()
            .navigationTitle("扫描配对二维码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

struct PastePairingSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var pairingText = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("粘贴电脑端 `PAIRING:` 后的整行内容，或 `coderemote://pair?d=...` 链接。")
                    .font(.footnote)
                    .foregroundStyle(Theme.inkSecondary)
                Button {
                    if let text = UIPasteboard.general.string {
                        pairingText = text
                    }
                } label: {
                    Label("从剪贴板粘贴", systemImage: "doc.on.doc")
                }
                .buttonStyle(MonolithSecondaryButtonStyle(compact: true))
                TextEditor(text: $pairingText)
                    .font(.system(.footnote, design: .monospaced))
                    .frame(minHeight: 140)
                    .padding(10)
                    .scrollContentBackground(.hidden)
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Theme.border, lineWidth: 0.8)
                    )
                    .scrollDismissesKeyboard(.interactively)
                    .accessibilityIdentifier("pairingCodeEditor")
                if let error = model.errorMessage {
                    PairingErrorBanner(message: error)
                }
                Spacer()
            }
            .padding(20)
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("粘贴配对码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { hideKeyboard() }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("配对") {
                        let text = pairingText
                        dismiss()
                        Task { await model.pair(text) }
                    }
                    .disabled(pairingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isPairing)
                    .accessibilityIdentifier("confirmPairButton")
                }
            }
        }
    }
}

struct PairingErrorBanner: View {
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.warn)
            Text(message)
                .font(.footnote)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.warnSoft)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Theme.warn.opacity(0.25), lineWidth: 0.8)
        )
        .accessibilityIdentifier("pairingErrorBanner")
    }
}

func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

struct PairingView: View {
    @EnvironmentObject var model: AppModel
    @State private var showScanner = false
    @State private var showPasteSheet = false
    @State private var copiedCommand = false

    private let startCommand = "npm start -- . --tunnel ngrok"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    connectCard
                    if let error = model.errorMessage {
                        PairingErrorBanner(message: error)
                    }
                    if !model.machines.isEmpty {
                        savedMachinesSection
                    }
                    howItWorks
                }
                .padding(20)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showScanner) {
                ScanPairingSheet()
                    .environmentObject(model)
            }
            .sheet(isPresented: $showPasteSheet) {
                PastePairingSheet()
                    .environmentObject(model)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                Text("LOCAL HOST · ZERO CLOUD")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.inkSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Theme.surface)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 0.8))
                Spacer()
                BrandMarkView(size: 52)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("连接你的电脑")
                    .font(.largeTitle.bold())
                    .foregroundStyle(Theme.ink)
                Text("代码、Claude 会话与终端全部留在本机电脑，手机只作加密控制端。")
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 6)
    }

    private var connectCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("配对设备")
                .font(.headline)
                .foregroundStyle(Theme.ink)
            Text("在电脑端启动 Host 后，扫描终端里的二维码，或粘贴 `PAIRING:` 链接。")
                .font(.footnote)
                .foregroundStyle(Theme.inkSecondary)
            Button {
                showScanner = true
            } label: {
                Label("扫描二维码配对", systemImage: "qrcode.viewfinder")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(MonolithPrimaryButtonStyle())
            .disabled(model.isPairing)
            .accessibilityIdentifier("scanQrButton")

            Button {
                showPasteSheet = true
            } label: {
                Label("粘贴配对码", systemImage: "doc.on.clipboard")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(MonolithSecondaryButtonStyle())
            .disabled(model.isPairing)
            .accessibilityIdentifier("pasteCodeButton")

            if model.isPairing {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("正在配对…")
                        .font(.footnote)
                        .foregroundStyle(Theme.inkSecondary)
                }
            }
        }
        .padding(16)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 0.8)
        )
    }

    private var savedMachinesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("已配对的电脑")
                .font(.headline)
                .foregroundStyle(Theme.ink)
            VStack(spacing: 0) {
                ForEach(Array(model.machines.enumerated()), id: \.element.id) { index, machine in
                    HStack(spacing: 12) {
                        MonochromeIconBadge(systemName: "desktopcomputer")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(machine.displayName)
                                .font(.body.weight(.medium))
                                .foregroundStyle(Theme.ink)
                            Text(machine.workspace.isEmpty ? machine.url : "\(machine.workspace) · \(URL(string: machine.url)?.host ?? "")")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(Theme.inkSecondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Button("连接") {
                            model.errorMessage = nil
                            model.connect(machine)
                        }
                        .buttonStyle(MonolithSecondaryButtonStyle(compact: true))
                        .accessibilityIdentifier("connectSavedMachine-\(index)")
                    }
                    .padding(12)
                    if index < model.machines.count - 1 {
                        Divider().padding(.leading, 54)
                    }
                }
            }
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 0.8)
            )
        }
    }

    private var howItWorks: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("在电脑上启动 Host")
                .font(.headline)
                .foregroundStyle(Theme.ink)
            HStack(spacing: 10) {
                Text(startCommand)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Theme.code)
                    .lineLimit(2)
                    .textSelection(.enabled)
                Spacer(minLength: 6)
                Button {
                    UIPasteboard.general.string = startCommand
                    copiedCommand = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copiedCommand = false
                    }
                } label: {
                    Image(systemName: copiedCommand ? "checkmark" : "doc.on.doc")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(copiedCommand ? Theme.live : Theme.inkSecondary)
                        .frame(width: 28, height: 28)
                        .background(Theme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(Theme.border, lineWidth: 0.8)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("复制启动命令")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Theme.surfaceSecondary)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 0.8)
            )

            stepRow("1", "在项目目录下运行上面命令，终端会打印二维码与配对串")
            stepRow("2", "配对码一次性、10 分钟失效，设备 token 仅以 SHA-256 哈希保存")
            stepRow("3", "连接后可随时继续本机 Claude 会话或打开真实 PTY 终端")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 0.8)
        )
    }

    private func stepRow(_ number: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(.system(.caption2, design: .monospaced).bold())
                .foregroundStyle(Theme.ink)
                .frame(width: 20, height: 20)
                .background(Theme.surfaceSecondary, in: Circle())
                .overlay(Circle().strokeBorder(Theme.border, lineWidth: 0.8))
            Text(text)
                .font(.footnote)
                .foregroundStyle(Theme.inkSecondary)
        }
    }
}
