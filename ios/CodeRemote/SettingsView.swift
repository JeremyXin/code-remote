import SwiftUI

struct SettingsRow: View {
    enum Trailing {
        case none
        case chevron
        case checkmark
        case liveDot
    }

    let icon: String
    var highlighted: Bool = false
    let title: String
    var subtitle: String? = nil
    var trailing: Trailing = .none
    var trailingText: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16.5, weight: .regular))
                .foregroundStyle(highlighted ? Theme.ink : Theme.inkSecondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Theme.prose(15))
                    .tracking(-0.15)
                    .foregroundStyle(Theme.ink)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(Theme.caption(12))
                        .foregroundStyle(Theme.inkSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let trailingText {
                Text(trailingText)
                    .font(Theme.subhead(13.5))
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkTertiary)
            }
            switch trailing {
            case .none:
                EmptyView()
            case .chevron:
                Image(systemName: "chevron.right")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.inkTertiary)
            case .checkmark:
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.ink)
            case .liveDot:
                Circle()
                    .fill(Theme.live)
                    .frame(width: 7.5, height: 7.5)
            }
        }
        .contentShape(Rectangle())
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var attention: AttentionCenter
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
            .scrollContentBackground(.hidden)
            .background(Theme.groupedCanvas)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.large)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                FloatingTabBar(selection: $selectedTab, sessionBadge: attention.badge)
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
            HStack(spacing: 13) {
                BrandMarkView(size: 48, cornerRadius: 11)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Code Remote")
                        .font(Theme.geist(16, weight: .semibold, relativeTo: .headline))
                        .tracking(-0.35)
                        .foregroundStyle(Theme.ink)
                    Text(brandStatusLine)
                        .font(Theme.caption(12))
                        .monospacedDigit()
                        .foregroundStyle(Theme.inkSecondary)
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding(.vertical, 4)
            .listRowBackground(Theme.surface)
        }
    }

    private var brandStatusLine: String {
        if let machine = model.activeMachine {
            return "v0.1.0 · \(model.state == .connected ? "已连接" : model.state.label) \(machine.displayName)"
        }
        return "v0.1.0 · 本地优先的远程开发控制端"
    }

    private var connectionSection: some View {
        Section {
            if model.machines.isEmpty {
                SettingsRow(
                    icon: "desktopcomputer",
                    title: "尚未配对电脑",
                    subtitle: "在电脑上运行 coderemote start 后扫码配对"
                )
                .listRowBackground(Theme.surface)
            } else {
                ForEach(model.machines) { machine in
                    let isCurrent = machine.url == model.activeMachine?.url
                    Button {
                        model.errorMessage = nil
                        model.connect(machine)
                    } label: {
                        SettingsRow(
                            icon: "desktopcomputer",
                            highlighted: isCurrent,
                            title: machine.displayName,
                            subtitle: isCurrent
                                ? "\(model.state.label) · \(hostDisplay(machine.url))"
                                : "\(hostDisplay(machine.url)) · \(machine.workspace.isEmpty ? "—" : machine.workspace)",
                            trailing: isCurrent ? (model.state == .connected ? .liveDot : .checkmark) : .chevron
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settingsMachineRow-\(machine.displayName)")
                    .listRowBackground(Theme.surface)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            model.removeMachine(machine)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
                if let machine = model.activeMachine {
                    HStack(spacing: 10) {
                        Button {
                            model.connect(machine)
                        } label: {
                            Label("重新连接", systemImage: "arrow.clockwise")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(MonolithSecondaryButtonStyle(compact: true))
                        .accessibilityIdentifier("settingsReconnectButton")

                        Button(role: .destructive) {
                            model.disconnect()
                        } label: {
                            Label("断开连接", systemImage: "wifi.slash")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(MonolithSecondaryButtonStyle(compact: true))
                        .accessibilityIdentifier("settingsDisconnectButton")
                    }
                    .padding(.vertical, 2)
                    .listRowBackground(Theme.surface)
                }
            }
            Button {
                showAddMachine = true
            } label: {
                SettingsRow(
                    icon: "plus",
                    title: "添加电脑",
                    subtitle: "扫描二维码配对或粘贴配对码",
                    trailing: .chevron
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settingsAddMachineRow")
            .listRowBackground(Theme.surface)
        } header: {
            Text("连接")
                .font(Theme.caption(12, weight: .medium))
                .textCase(nil)
        } footer: {
            if let machine = model.activeMachine {
                Text("地址：\(hostDisplay(machine.url))")
                    .font(Theme.geistMono(11))
            }
        }
    }

    private var terminalSection: some View {
        Section {
            NavigationLink {
                TerminalManagerView()
                    .environmentObject(model)
            } label: {
                SettingsRow(
                    icon: "terminal",
                    title: "历史终端",
                    trailingText: terminalCountBadge
                )
            }
            .accessibilityIdentifier("settingsTerminalHistoryRow")
            .listRowBackground(Theme.surface)

            NavigationLink {
                KeyboardSettingsView()
            } label: {
                SettingsRow(
                    icon: "keyboard",
                    title: "快捷键栏",
                    trailingText: showKeyBar ? "开启" : "关闭"
                )
            }
            .accessibilityIdentifier("settingsKeyboardRow")
            .listRowBackground(Theme.surface)
        } header: {
            Text("终端")
                .font(Theme.caption(12, weight: .medium))
                .textCase(nil)
        }
    }

    private var sessionSection: some View {
        Section {
            NavigationLink {
                PermissionModeSettingsView()
            } label: {
                SettingsRow(
                    icon: "checkmark.shield",
                    title: "默认权限模式",
                    trailingText: permissionModeShortLabel(defaultPermissionMode)
                )
            }
            .accessibilityIdentifier("settingsPermissionRow")
            .listRowBackground(Theme.surface)
        } header: {
            Text("会话")
                .font(Theme.caption(12, weight: .medium))
                .textCase(nil)
        }
    }

    private var appearanceSection: some View {
        Section {
            NavigationLink {
                AppearanceSettingsView()
            } label: {
                SettingsRow(
                    icon: "circle.lefthalf.filled",
                    title: "外观",
                    trailingText: appearanceLabel(appearance)
                )
            }
            .accessibilityIdentifier("settingsAppearanceRow")
            .listRowBackground(Theme.surface)
        } header: {
            Text("外观与行为")
                .font(Theme.caption(12, weight: .medium))
                .textCase(nil)
        }
    }

    private var aboutSection: some View {
        Section {
            SettingsRow(
                icon: "info.circle",
                title: "版本",
                trailingText: "0.1.0"
            )
            .listRowBackground(Theme.surface)
            SettingsRow(
                icon: "lock.shield",
                title: "安全模型",
                subtitle: "设备 token 仅存哈希，配对码一次性且可撤销设备"
            )
            .listRowBackground(Theme.surface)
            Text("Code Remote 通过加密隧道把手机连接到你的电脑。所有会话、代码和命令都在电脑本机运行，不会上传到云端。")
                .font(Theme.subhead(13))
                .foregroundStyle(Theme.inkSecondary)
                .listRowBackground(Theme.surface)
        } header: {
            Text("关于")
                .font(Theme.caption(12, weight: .medium))
                .textCase(nil)
        }
    }

    // MARK: - Helpers

    private var terminalCountBadge: String {
        let history = model.sessionList?.historyItems.count ?? 0
        let live = model.sessionList?.liveTerminals.count ?? 0
        if history > 0 { return "\(history) 条" }
        if live > 0 { return "\(live) 运行中" }
        return "0 条"
    }

    private func hostDisplay(_ urlString: String) -> String {
        guard let url = URL(string: urlString), let host = url.host else { return urlString }
        return host
    }

    private func permissionModeShortLabel(_ mode: String) -> String {
        switch mode {
        case "acceptEdits": return "自动编辑"
        case "plan": return "仅规划"
        default: return "默认"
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
                    .font(Theme.prose(15))
                    .tint(Theme.primaryFill)
                    .accessibilityIdentifier("showKeyBarToggle")
                    .listRowBackground(Theme.surface)
            } footer: {
                Text("快捷键栏显示在键盘上方，提供 ⇧Tab、Esc、Tab、Ctrl 组合键与方向键。")
                    .font(Theme.caption(12))
            }
            Section("终端键盘") {
                VStack(alignment: .leading, spacing: 8) {
                    Label("点击终端区域或键盘按钮即可唤起系统标准键盘", systemImage: "keyboard")
                        .font(Theme.subhead(14, weight: .medium))
                        .foregroundStyle(Theme.ink)
                    Text("支持 123 / ABC 切换、中英文输入与语音输入；回车键发送换行，退格键发送删除。键盘唤起后终端会自动调整尺寸。")
                        .font(Theme.subhead(13))
                        .foregroundStyle(Theme.inkSecondary)
                }
                .padding(.vertical, 4)
                .listRowBackground(Theme.surface)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Theme.groupedCanvas)
        .navigationTitle("键盘")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PermissionModeSettingsView: View {
    @AppStorage("settings.defaultPermissionMode") private var defaultPermissionMode = "default"

    private let options: [(id: String, title: String, detail: String, icon: String)] = [
        ("default", "默认（手机审批）", "需要授权的工具调用会推送到手机等待批准", "hand.raised"),
        ("acceptEdits", "自动接受编辑", "文件编辑自动允许，其余危险操作仍需批准", "square.and.pencil"),
        ("plan", "仅规划", "只读分析，不执行修改", "map"),
    ]

    var body: some View {
        List {
            Section {
                ForEach(options, id: \.id) { option in
                    let isSelected = defaultPermissionMode == option.id
                    Button {
                        defaultPermissionMode = option.id
                    } label: {
                        SettingsRow(
                            icon: option.icon,
                            highlighted: isSelected,
                            title: option.title,
                            subtitle: option.detail,
                            trailing: isSelected ? .checkmark : .none
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("permissionOption-\(option.id)")
                    .listRowBackground(Theme.surface)
                }
            } footer: {
                Text("新建 Claude 会话时会默认使用这里选择的权限模式；单个会话也可以在创建时单独选择。")
                    .font(Theme.caption(12))
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Theme.groupedCanvas)
        .navigationTitle("默认权限模式")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AppearanceSettingsView: View {
    @AppStorage("settings.appearance") private var appearance = "system"

    private let options: [(id: String, title: String, icon: String)] = [
        ("system", "跟随系统", "circle.lefthalf.filled"),
        ("light", "浅色", "sun.max"),
        ("dark", "深色", "moon"),
    ]

    var body: some View {
        List {
            Section {
                ForEach(options, id: \.id) { option in
                    let isSelected = appearance == option.id
                    Button {
                        appearance = option.id
                    } label: {
                        SettingsRow(
                            icon: option.icon,
                            highlighted: isSelected,
                            title: option.title,
                            trailing: isSelected ? .checkmark : .none
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("appearanceOption-\(option.id)")
                    .listRowBackground(Theme.surface)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Theme.groupedCanvas)
        .navigationTitle("外观")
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
                            highlighted: true,
                            title: "扫描二维码",
                            subtitle: "扫描电脑端终端显示的二维码",
                            trailing: .chevron
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settingsScanQRButton")
                    .listRowBackground(Theme.surface)

                    Button {
                        showPaste = true
                    } label: {
                        SettingsRow(
                            icon: "doc.on.clipboard",
                            title: "粘贴配对码",
                            subtitle: "粘贴 PAIRING: 后的整行内容",
                            trailing: .chevron
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settingsPasteCodeButton")
                    .listRowBackground(Theme.surface)
                } header: {
                    Text("添加电脑")
                        .font(Theme.caption(12, weight: .medium))
                        .textCase(nil)
                } footer: {
                    Text("在电脑上运行 coderemote start，然后扫描或粘贴它打印的配对码。配对码仅能使用一次。")
                        .font(Theme.caption(12))
                }

                if model.isPairing {
                    Section {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("正在配对…")
                                .font(Theme.subhead(13))
                                .foregroundStyle(Theme.inkSecondary)
                        }
                        .listRowBackground(Theme.surface)
                    }
                }

                if let error = model.errorMessage {
                    Section {
                        PairingErrorBanner(message: error)
                            .listRowBackground(Theme.surface)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Theme.groupedCanvas)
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
