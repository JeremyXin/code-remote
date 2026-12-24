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
                    .font(Theme.subhead(13))
                    .foregroundStyle(Theme.inkSecondary)
                Button {
                    if let text = UIPasteboard.general.string {
                        pairingText = text
                    }
                } label: {
                    Label("从剪贴板粘贴", systemImage: "doc.on.doc")
                }
                .buttonStyle(MonolithSecondaryButtonStyle(compact: true, pill: true))
                TextEditor(text: $pairingText)
                    .font(Theme.geistMono(12.5))
                    .frame(minHeight: 140)
                    .padding(10)
                    .scrollContentBackground(.hidden)
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Theme.borderStrong, lineWidth: 0.8)
                    )
                    .scrollDismissesKeyboard(.interactively)
                    .accessibilityIdentifier("pairingCodeEditor")
                if let error = model.errorMessage {
                    PairingErrorBanner(message: error)
                }
                Spacer()
            }
            .padding(20)
            .background(Theme.groupedCanvas.ignoresSafeArea())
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
            Circle()
                .fill(Theme.warn)
                .frame(width: 7, height: 7)
                .padding(.top, 5)
            Text(message)
                .font(Theme.subhead(13))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.warnSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityIdentifier("pairingErrorBanner")
    }
}

@MainActor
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
                VStack(alignment: .leading, spacing: 18) {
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
            .background(Theme.groupedCanvas.ignoresSafeArea())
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
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                BrandWordmarkView(size: 26)
                Spacer()
                BrandMarkView(size: 46, cornerRadius: 11)
            }
            Text("代码、Claude 会话与终端全部留在本机电脑，手机只作加密控制端。")
                .font(Theme.subhead(14))
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 6)
    }

    private var connectCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("连接你的电脑")
                .font(Theme.geist(16, weight: .semibold, relativeTo: .headline))
                .tracking(-0.3)
                .foregroundStyle(Theme.ink)
            Text("在电脑端启动 Host 后，扫描终端里的二维码，或粘贴 `PAIRING:` 链接。")
                .font(Theme.subhead(13))
                .foregroundStyle(Theme.inkSecondary)
            Button {
                showScanner = true
            } label: {
                Label("扫描二维码配对", systemImage: "qrcode.viewfinder")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(MonolithPrimaryButtonStyle(pill: true))
            .disabled(model.isPairing)
            .accessibilityIdentifier("scanQrButton")

            Button {
                showPasteSheet = true
            } label: {
                Label("粘贴配对码", systemImage: "doc.on.clipboard")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(MonolithSecondaryButtonStyle(pill: true))
            .disabled(model.isPairing)
            .accessibilityIdentifier("pasteCodeButton")

            if model.isPairing {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在配对…")
                        .font(Theme.subhead(13))
                        .foregroundStyle(Theme.inkSecondary)
                }
            }
        }
        .padding(16)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var savedMachinesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("已配对的电脑")
                .font(Theme.caption(12, weight: .medium))
                .foregroundStyle(Theme.inkSecondary)
                .padding(.horizontal, 4)
            VStack(spacing: 0) {
                ForEach(Array(model.machines.enumerated()), id: \.element.id) { index, machine in
                    HStack(spacing: 12) {
                        Image(systemName: "desktopcomputer")
                            .font(.system(size: 16, weight: .regular))
                            .foregroundStyle(Theme.inkSecondary)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(machine.displayName)
                                .font(Theme.rowTitle(15))
                                .foregroundStyle(Theme.ink)
                            Text(machine.workspace.isEmpty ? machine.url : "\(machine.workspace) · \(URL(string: machine.url)?.host ?? "")")
                                .font(Theme.geistMono(11.5))
                                .foregroundStyle(Theme.inkSecondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Button("连接") {
                            model.errorMessage = nil
                            model.connect(machine)
                        }
                        .buttonStyle(MonolithSecondaryButtonStyle(compact: true, pill: true))
                        .accessibilityIdentifier("connectSavedMachine-\(index)")
                    }
                    .padding(13)
                    if index < model.machines.count - 1 {
                        Divider().padding(.leading, 49)
                    }
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var howItWorks: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("在电脑上启动 Host")
                .font(Theme.geist(15, weight: .semibold, relativeTo: .headline))
                .tracking(-0.2)
                .foregroundStyle(Theme.ink)
            HStack(spacing: 10) {
                Text(startCommand)
                    .font(Theme.geistMono(12))
                    .foregroundStyle(Theme.ink)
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
                        .font(.caption.weight(.medium))
                        .foregroundStyle(copiedCommand ? Theme.live : Theme.inkSecondary)
                        .frame(width: 28, height: 28)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("复制启动命令")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 11, style: .continuous))

            stepRow("1", "在项目目录下运行上面命令，终端会打印二维码与配对串")
            stepRow("2", "配对码一次性、10 分钟失效，设备 token 仅以 SHA-256 哈希保存")
            stepRow("3", "连接后可随时继续本机 Claude 会话或打开真实 PTY 终端")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func stepRow(_ number: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(Theme.geistMono(11, medium: true))
                .monospacedDigit()
                .foregroundStyle(Theme.inkSecondary)
                .frame(width: 20, height: 20)
                .background(Theme.surfaceSecondary, in: Circle())
            Text(text)
                .font(Theme.subhead(13))
                .foregroundStyle(Theme.inkSecondary)
        }
    }
}
