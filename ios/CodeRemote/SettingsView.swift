import SwiftUI

struct SettingsRow: View {
    enum Trailing {
        case none
        case chevron
        case checkmark
    }

    let icon: String
    let tint: Color
    let title: String
    var subtitle: String? = nil
    var trailing: Trailing = .none
    var trailingText: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 28, alignment: .center)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let trailingText {
                Text(trailingText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            switch trailing {
            case .none:
                EmptyView()
            case .chevron:
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            case .checkmark:
                Image(systemName: "checkmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
            }
        }
        .contentShape(Rectangle())
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @Binding var selectedTab: MainTab

    @AppStorage("settings.appearance") private var appearance = "system"
    @AppStorage("settings.defaultPermissionMode") private var defaultPermissionMode = "default"
    @AppStorage("settings.showKeyBar") private var showKeyBar = true
    @State private var showAddMachine = false

    var body: some View {
        NavigationStack {
            List {
                brandSection
                connectionSection
                terminalSection
                sessionSection
                appearanceSection
                aboutSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                FloatingTabBar(selection: $selectedTab)
            }
            .sheet(isPresented: $showAddMachine) {
                AddMachineView()
                    .environmentObject(model)
            }
            .task {
                await model.refreshSessions()
            }
        }
    }

    // MARK: - Sections

    private var brandSection: some View {
        Section {
            HStack(spacing: 14) {
                Image(systemName: "terminal.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 60, height: 60)
                    .background(
                        LinearGradient(
                            colors: [Color.accentColor, Color.indigo],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: Color.accentColor.opacity(0.28), radius: 8, x: 0, y: 4)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Code Remote")
                        .font(.title2.bold())
                    Text("在手机上控制电脑的 Claude 会话与终端")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.vertical, 6)
        }
    }

    private var connectionSection: some View {
        Section {
            if model.machines.isEmpty {
                SettingsRow(
                    icon: "desktopcomputer",
                    tint: .secondary,
                    title: "尚未配对电脑",
                    subtitle: "在电脑上运行 coderemote start 后扫码配对"
                )
            } else {
                ForEach(model.machines) { machine in
                    let isCurrent = machine.url == model.activeMachine?.url
                    Button {
                        model.errorMessage = nil
                        model.connect(machine)
                    } label: {
                        SettingsRow(
                            icon: "desktopcomputer",
                            tint: isCurrent ? .blue : .secondary,
                            title: machine.displayName,
                            subtitle: isCurrent
                                ? "\(model.state.label) · \(machine.workspace.isEmpty ? "—" : machine.workspace)"
                                : "\(hostDisplay(machine.url)) · \(machine.workspace.isEmpty ? "—" : machine.workspace)",
                            trailing: isCurrent ? .checkmark : .chevron
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settingsMachineRow-\(machine.displayName)")
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            model.removeMachine(machine)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
                if let machine = model.activeMachine {
                    HStack(spacing: 12) {
                        Button {
                            model.connect(machine)
                        } label: {
                            Label("重新连接", systemImage: "arrow.clockwise")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("settingsReconnectButton")

                        Button(role: .destructive) {
                            model.disconnect()
                        } label: {
                            Label("断开连接", systemImage: "wifi.slash")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("settingsDisconnectButton")
                    }
                }
            }
            Button {
                showAddMachine = true
            } label: {
                SettingsRow(
                    icon: "qrcode.viewfinder",
                    tint: .blue,
                    title: "添加电脑",
                    subtitle: "扫描二维码配对或粘贴配对码",
                    trailing: .chevron
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settingsAddMachineRow")
        } header: {
            Text("连接")
        } footer: {
            if let machine = model.activeMachine {
                Text("地址：\(hostDisplay(machine.url))")
                    .font(.caption2)
            }
        }
    }

    private var terminalSection: some View {
        Section("终端") {
            NavigationLink {
                TerminalManagerView()
                    .environmentObject(model)
            } label: {
                SettingsRow(
                    icon: "clock.arrow.circlepath",
                    tint: .orange,
                    title: "历史终端",
                    subtitle: terminalSubtitle
                )
            }
            .accessibilityIdentifier("settingsTerminalHistoryRow")

            NavigationLink {
                KeyboardSettingsView()
            } label: {
                SettingsRow(
                    icon: "keyboard",
                    tint: .purple,
                    title: "键盘",
                    subtitle: showKeyBar ? "系统标准键盘 · 显示快捷键栏" : "系统标准键盘"
                )
            }
            .accessibilityIdentifier("settingsKeyboardRow")
        }
    }

    private var sessionSection: some View {
        Section("会话") {
            NavigationLink {
                PermissionModeSettingsView()
            } label: {
                SettingsRow(
                    icon: "checkmark.shield",
                    tint: .green,
                    title: "默认权限模式",
                    subtitle: permissionModeLabel(defaultPermissionMode)
                )
            }
            .accessibilityIdentifier("settingsPermissionRow")
        }
    }

    private var appearanceSection: some View {
        Section("外观与行为") {
            NavigationLink {
                AppearanceSettingsView()
            } label: {
                SettingsRow(
                    icon: "circle.lefthalf.filled",
                    tint: .indigo,
                    title: "主题",
                    subtitle: appearanceLabel(appearance)
                )
            }
            .accessibilityIdentifier("settingsAppearanceRow")
        }
    }

    private var aboutSection: some View {
        Section {
            SettingsRow(
                icon: "info.circle",
                tint: .gray,
                title: "版本",
                trailingText: "0.1.0"
            )
            SettingsRow(
                icon: "lock.shield",
                tint: .blue,
                title: "安全模型",
                subtitle: "设备 token 仅存哈希，配对码一次性且可撤销设备"
            )
            Text("Code Remote 通过加密隧道把手机连接到你的电脑。所有会话、代码和命令都在电脑本机运行，不会上传到云端。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } header: {
            Text("关于")
        }
    }

    // MARK: - Helpers

    private var terminalSubtitle: String {
        let live = model.sessionList?.liveTerminals.count ?? 0
        let history = model.sessionList?.historyItems.count ?? 0
        if model.sessionList == nil { return "管理已关闭的终端会话" }
        if history == 0 { return "暂无历史记录 · \(live) 个运行中" }
        return "\(history) 条历史记录 · \(live) 个运行中"
    }

    private func hostDisplay(_ urlString: String) -> String {
        guard let url = URL(string: urlString), let host = url.host else { return urlString }
        return host
    }

    private func permissionModeLabel(_ mode: String) -> String {
        switch mode {
        case "acceptEdits": return "自动接受编辑"
        case "plan": return "仅规划"
        default: return "默认（手机审批）"
        }
    }

    private func appearanceLabel(_ value: String) -> String {
        switch value {
        case "light": return "浅色"
        case "dark": return "深色"
        default: return "跟随系统"
        }
    }
}

// MARK: - Subpages

struct KeyboardSettingsView: View {
    @AppStorage("settings.showKeyBar") private var showKeyBar = true

    var body: some View {
        List {
            Section {
                Toggle("显示快捷键栏", isOn: $showKeyBar)
                    .accessibilityIdentifier("showKeyBarToggle")
            } footer: {
                Text("快捷键栏显示在键盘上方，提供 Esc、Tab、Ctrl-C、Ctrl-D、方向键等终端常用按键。")
            }
            Section("终端键盘") {
                VStack(alignment: .leading, spacing: 8) {
                    Label("点击终端区域即可唤起系统标准键盘", systemImage: "keyboard")
                        .font(.subheadline.weight(.medium))
                    Text("支持 123 / ABC 切换、中英文输入与语音输入；回车键发送换行，退格键发送删除。键盘唤起后终端会自动调整尺寸。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("键盘")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PermissionModeSettingsView: View {
    @AppStorage("settings.defaultPermissionMode") private var defaultPermissionMode = "default"

    private let options: [(id: String, title: String, detail: String, icon: String)] = [
        ("default", "默认（手机审批）", "需要授权的工具调用会推送到手机等待批准", "hand.raised.fill"),
        ("acceptEdits", "自动接受编辑", "文件编辑自动允许，其余危险操作仍需批准", "square.and.pencil"),
        ("plan", "仅规划", "只读分析，不执行修改", "map"),
    ]

    var body: some View {
        List {
            Section {
                ForEach(options, id: \.id) { option in
                    Button {
                        defaultPermissionMode = option.id
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: option.icon)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(.green)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(option.title)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                Text(option.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if defaultPermissionMode == option.id {
                                Image(systemName: "checkmark")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("permissionOption-\(option.id)")
                }
            } footer: {
                Text("新建 Claude 会话时会默认使用这里选择的权限模式；单个会话也可以在创建时单独选择。")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("默认权限模式")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AppearanceSettingsView: View {
    @AppStorage("settings.appearance") private var appearance = "system"

    private let options: [(id: String, title: String, icon: String)] = [
        ("system", "跟随系统", "circle.lefthalf.filled"),
        ("light", "浅色", "sun.max.fill"),
        ("dark", "深色", "moon.fill"),
    ]

    var body: some View {
        List {
            Section {
                ForEach(options, id: \.id) { option in
                    Button {
                        appearance = option.id
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: option.icon)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(.indigo)
                                .frame(width: 28)
                            Text(option.title)
                                .foregroundStyle(.primary)
                            Spacer()
                            if appearance == option.id {
                                Image(systemName: "checkmark")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("appearanceOption-\(option.id)")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("主题")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Add machine

struct AddMachineView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var showScanner = false
    @State private var showPaste = false
    @State private var initialURL: String?
    @State private var didAppear = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        showScanner = true
                    } label: {
                        SettingsRow(
                            icon: "qrcode.viewfinder",
                            tint: .blue,
                            title: "扫描二维码",
                            subtitle: "扫描电脑端终端显示的二维码",
                            trailing: .chevron
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settingsScanQRButton")

                    Button {
                        showPaste = true
                    } label: {
                        SettingsRow(
                            icon: "doc.on.clipboard",
                            tint: .indigo,
                            title: "粘贴配对码",
                            subtitle: "粘贴 PAIRING: 后的整行内容",
                            trailing: .chevron
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settingsPasteCodeButton")
                } header: {
                    Text("添加电脑")
                } footer: {
                    Text("在电脑上运行 coderemote start，然后扫描或粘贴它打印的配对码。配对码仅能使用一次。")
                }

                if model.isPairing {
                    Section {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("正在配对…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if let error = model.errorMessage {
                    Section {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(error)
                                .font(.footnote)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("添加电脑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .sheet(isPresented: $showScanner) {
                ScanPairingSheet()
                    .environmentObject(model)
            }
            .sheet(isPresented: $showPaste) {
                PastePairingSheet()
                    .environmentObject(model)
            }
            .onAppear {
                if !didAppear {
                    didAppear = true
                    initialURL = model.activeMachine?.url
                }
            }
            .onChange(of: model.activeMachine?.url) { _, newValue in
                if didAppear, let newValue, newValue != initialURL, model.state.isLive {
                    dismiss()
                }
            }
        }
    }
}
