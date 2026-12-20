import SwiftUI

struct NewClaudeSessionView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let onCreate: (String, String, String?) -> Void

    @State private var cwd = ""
    @State private var recentWorkspaces: [WorkspaceInfo] = []
    @State private var prompt = ""
    @State private var permissionMode = "default"
    @State private var isCreating = false
    @State private var errorMessage: String?
    @State private var didLoadDefaults = false

    private let modes: [(id: String, label: String, detail: String)] = [
        ("default", "默认（手机审批）", "需要授权的工具调用会推送到手机等待批准"),
        ("acceptEdits", "自动接受编辑", "文件编辑自动允许，其余危险操作仍需批准"),
        ("plan", "仅规划", "只读分析，不执行修改"),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(recentWorkspaces) { workspace in
                        Button {
                            cwd = workspace.path
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(workspace.name)
                                        .foregroundStyle(.primary)
                                    Text(workspace.path)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                if cwd == workspace.path {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.blue)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    TextField("或输入目录绝对路径", text: $cwd)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.footnote, design: .monospaced))
                        .accessibilityIdentifier("cwdField")
                } header: {
                    Text("工作目录")
                } footer: {
                    Text("Claude 会在这个目录下运行并使用电脑本机已有的登录与配置。")
                }

                Section("首条消息（可选）") {
                    TextEditor(text: $prompt)
                        .frame(minHeight: 90)
                        .font(.body)
                        .accessibilityIdentifier("promptField")
                }

                Section("权限模式") {
                    Picker("权限模式", selection: $permissionMode) {
                        ForEach(modes, id: \.id) { mode in
                            Text(mode.label).tag(mode.id)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    if let mode = modes.first(where: { $0.id == permissionMode }) {
                        Text(mode.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("新建 Claude 会话")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { hideKeyboard() }
                        .accessibilityIdentifier("keyboardDoneButton")
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isCreating {
                        ProgressView()
                    } else {
                        Button("创建") { create() }
                            .disabled(cwd.trimmingCharacters(in: .whitespaces).isEmpty)
                            .accessibilityIdentifier("createClaudeButton")
                    }
                }
            }
            .task {
                guard !didLoadDefaults else { return }
                didLoadDefaults = true
                if let data = try? await model.request("workspace.list"),
                   let response = JSONHelper.decode(WorkspacesResponse.self, from: data) {
                    recentWorkspaces = response.recent
                    if cwd.isEmpty, let first = response.recent.first {
                        cwd = first.path
                    }
                }
                if cwd.isEmpty, let machine = model.activeMachine {
                    cwd = machine.workspace
                }
                if let stored = UserDefaults.standard.string(forKey: "settings.defaultPermissionMode"),
                   modes.contains(where: { $0.id == stored }) {
                    permissionMode = stored
                }
            }
        }
    }

    private func create() {
        guard !isCreating else { return }
        let directory = cwd.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !directory.isEmpty else { return }
        isCreating = true
        errorMessage = nil
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        var params: [String: Any] = ["cwd": directory, "permissionMode": permissionMode]
        if !trimmedPrompt.isEmpty {
            params["prompt"] = trimmedPrompt
        }
        Task {
            do {
                let response = try await model.request("claude.create", params, timeout: 30)
                if let sessionId = response["sessionId"] as? String {
                    onCreate(sessionId, directory, trimmedPrompt.isEmpty ? nil : trimmedPrompt)
                } else {
                    errorMessage = "创建失败：服务器未返回会话 ID"
                }
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            isCreating = false
        }
    }
}

struct NewTerminalSessionView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let onCreate: (String, String) -> Void

    @State private var cwd = ""
    @State private var recentWorkspaces: [WorkspaceInfo] = []
    @State private var isCreating = false
    @State private var errorMessage: String?
    @State private var didLoadDefaults = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(recentWorkspaces) { workspace in
                        Button {
                            cwd = workspace.path
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(workspace.name)
                                        .foregroundStyle(.primary)
                                    Text(workspace.path)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                if cwd == workspace.path {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.blue)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    TextField("或输入目录绝对路径", text: $cwd)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.footnote, design: .monospaced))
                        .accessibilityIdentifier("terminalCwdField")
                } header: {
                    Text("工作目录")
                } footer: {
                    Text("在电脑本机启动一个真实 shell 会话（PTY），断开手机连接后会话仍会保留。")
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("新建终端")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { hideKeyboard() }
                        .accessibilityIdentifier("keyboardDoneButton")
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isCreating {
                        ProgressView()
                    } else {
                        Button("创建") { create() }
                            .disabled(cwd.trimmingCharacters(in: .whitespaces).isEmpty)
                            .accessibilityIdentifier("createTerminalButton")
                    }
                }
            }
            .task {
                guard !didLoadDefaults else { return }
                didLoadDefaults = true
                if let data = try? await model.request("workspace.list"),
                   let response = JSONHelper.decode(WorkspacesResponse.self, from: data) {
                    recentWorkspaces = response.recent
                    if cwd.isEmpty, let first = response.recent.first {
                        cwd = first.path
                    }
                }
            }
        }
    }

    private func create() {
        guard !isCreating else { return }
        let directory = cwd.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !directory.isEmpty else { return }
        isCreating = true
        errorMessage = nil
        Task {
            do {
                let response = try await model.request("terminal.create", [
                    "cwd": directory,
                    "cols": 80,
                    "rows": 24,
                ])
                if let sessionId = response["sessionId"] as? String {
                    onCreate(sessionId, directory)
                } else {
                    errorMessage = "创建失败：服务器未返回会话 ID"
                }
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            isCreating = false
        }
    }
}
