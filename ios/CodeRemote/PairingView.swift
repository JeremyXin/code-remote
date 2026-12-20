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
                    .foregroundStyle(.secondary)
                Button {
                    if let text = UIPasteboard.general.string {
                        pairingText = text
                    }
                } label: {
                    Label("从剪贴板粘贴", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                TextEditor(text: $pairingText)
                    .font(.system(.footnote, design: .monospaced))
                    .frame(minHeight: 140)
                    .padding(8)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color(.separator), lineWidth: 0.5)
                    )
                    .scrollDismissesKeyboard(.interactively)
                    .accessibilityIdentifier("pairingCodeEditor")
                if let error = model.errorMessage {
                    PairingErrorBanner(message: error)
                }
                Spacer()
            }
            .padding(20)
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
                .foregroundStyle(.orange)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "terminal.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(
                        LinearGradient(colors: [Color.accentColor, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: Color.accentColor.opacity(0.28), radius: 8, x: 0, y: 4)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Code Remote")
                        .font(.largeTitle.bold())
                    Text("在手机上控制电脑的 Claude 会话与终端")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, 8)
        }
    }

    private var connectCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("连接一台电脑")
                .font(.headline)
            Text("在电脑上运行 `coderemote start`，然后扫描终端里的二维码，或粘贴配对码。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button {
                showScanner = true
            } label: {
                Label("扫描二维码配对", systemImage: "qrcode.viewfinder")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.isPairing)
            .accessibilityIdentifier("scanQrButton")

            Button {
                showPasteSheet = true
            } label: {
                Label("粘贴配对码", systemImage: "doc.on.clipboard")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.bordered)
            .disabled(model.isPairing)
            .accessibilityIdentifier("pasteCodeButton")

            if model.isPairing {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("正在配对…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var savedMachinesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("已配对的电脑")
                .font(.headline)
            VStack(spacing: 0) {
                ForEach(Array(model.machines.enumerated()), id: \.element.id) { index, machine in
                    HStack(spacing: 12) {
                        Image(systemName: "desktopcomputer")
                            .font(.title3)
                            .foregroundStyle(.blue)
                            .frame(width: 40, height: 40)
                            .background(Color.blue.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(machine.displayName)
                                .font(.body.weight(.medium))
                            Text(machine.workspace.isEmpty ? machine.url : "\(machine.workspace) · \(URL(string: machine.url)?.host ?? "")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button("连接") {
                            model.errorMessage = nil
                            model.connect(machine)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("connectSavedMachine-\(index)")
                    }
                    .padding(12)
                    if index < model.machines.count - 1 {
                        Divider().padding(.leading, 64)
                    }
                }
            }
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var howItWorks: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("使用步骤")
                .font(.headline)
            stepRow("1", "在电脑项目目录运行 `coderemote start`")
            stepRow("2", "扫描终端打印的二维码（或复制 PAIRING 行粘贴）")
            stepRow("3", "在手机上新建/继续 Claude 会话，或打开终端")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func stepRow(_ number: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(.caption.bold())
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.blue))
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}
