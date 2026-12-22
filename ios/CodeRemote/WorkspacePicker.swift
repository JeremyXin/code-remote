import SwiftUI

/// Shared working-directory picker for "New Terminal" and "New Claude Session".
/// Shows the selected directory, recent workspaces from the host, manual path entry,
/// and a host-backed directory browser.
struct WorkspacePicker: View {
    @EnvironmentObject var model: AppModel
    @Binding var cwd: String

    let footer: String
    let fieldIdentifier: String

    @State private var recent: [WorkspaceInfo] = []
    @State private var showManualInput = false
    @State private var showBrowser = false
    @State private var showAllRecent = false
    @State private var didLoad = false

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Image(systemName: "folder.fill")
                        .foregroundStyle(Theme.ink)
                    Text(selectedName)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .accessibilityIdentifier("selectedWorkspaceName")
                }
                Text(cwd.isEmpty ? "未选择目录" : cwd)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .accessibilityIdentifier("selectedWorkspacePath")
            }
            .padding(.vertical, 2)

            HStack(spacing: 10) {
                Button {
                    showBrowser = true
                } label: {
                    Label("浏览电脑目录", systemImage: "folder")
                        .font(.footnote.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("browseDirectoryButton")

                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        showManualInput.toggle()
                    }
                } label: {
                    Label("手动输入", systemImage: "keyboard")
                        .font(.footnote.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("manualPathButton")
            }

            if showManualInput {
                TextField("输入目录绝对路径", text: $cwd)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(.footnote, design: .monospaced))
                    .accessibilityIdentifier(fieldIdentifier)
            }

            if !recent.isEmpty {
                Divider()
                Text("常用目录")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                let visible = showAllRecent ? recent : Array(recent.prefix(3))
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, workspace in
                    Button {
                        cwd = workspace.path
                        showManualInput = false
                        hideKeyboard()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "folder")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(workspace.name)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(workspace.path)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            if cwd == workspace.path {
                                Image(systemName: "checkmark")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("workspaceRecentRow-\(index)")
                }
                if recent.count > 3 {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            showAllRecent.toggle()
                        }
                    } label: {
                        Text(showAllRecent ? "收起常用目录" : "展开全部常用目录（\(recent.count)）")
                            .font(.footnote.weight(.medium))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("toggleAllWorkspacesButton")
                }
            }
        } header: {
            Text("工作目录")
        } footer: {
            Text(footer)
        }
        .navigationDestination(isPresented: $showBrowser) {
            DirectoryBrowserView(initialPath: cwd) { selected in
                cwd = selected
                showManualInput = false
                showBrowser = false
            }
            .environmentObject(model)
        }
        .onAppear {
            if cwd.trimmingCharacters(in: .whitespaces).isEmpty, let machine = model.activeMachine {
                cwd = machine.workspace
            }
        }
        .task {
            guard !didLoad else { return }
            didLoad = true
            if let data = try? await model.request("workspace.list"),
               let response = JSONHelper.decode(WorkspacesResponse.self, from: data) {
                recent = response.recent
                if cwd.trimmingCharacters(in: .whitespaces).isEmpty, let first = response.recent.first {
                    cwd = first.path
                }
            }
            if cwd.trimmingCharacters(in: .whitespaces).isEmpty, let machine = model.activeMachine {
                cwd = machine.workspace
            }
        }
    }

    private var selectedName: String {
        let trimmed = cwd.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "选择工作目录" }
        let name = URL(fileURLWithPath: trimmed).lastPathComponent
        return name.isEmpty ? trimmed : name
    }
}

/// Host-backed directory browser used by `WorkspacePicker`.
struct DirectoryBrowserView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    let initialPath: String
    let onSelect: (String) -> Void

    @State private var path = ""
    @State private var parent: String?
    @State private var home = ""
    @State private var entries: [WorkspaceBrowseEntry] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var didLoad = false

    var body: some View {
        List {
                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("directoryBrowserError")
                    }
                }
                Section {
                    if isLoading && entries.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("加载中…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } else if errorMessage == nil && entries.isEmpty {
                        Label("此目录下没有子目录", systemImage: "folder")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(entries) { entry in
                            Button {
                                Task { await load(entry.path) }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "folder.fill")
                                        .foregroundStyle(Theme.ink)
                                    Text(entry.name)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("directoryRow-\(entry.name)")
                        }
                    }
                } header: {
                    Text(path.isEmpty ? "当前目录" : path)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textCase(nil)
                }

                if parent != nil || !home.isEmpty {
                    Section {
                        if let parent {
                            Button {
                                Task { await load(parent) }
                            } label: {
                                Label("上一级", systemImage: "arrow.up")
                            }
                            .accessibilityIdentifier("directoryParentButton")
                        }
                        if !home.isEmpty {
                            Button {
                                Task { await load(home) }
                            } label: {
                                Label("主目录", systemImage: "house")
                            }
                            .accessibilityIdentifier("directoryHomeButton")
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .refreshable { await load(path) }
            .navigationTitle("选择目录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("选择当前目录") {
                        onSelect(path)
                        dismiss()
                    }
                    .disabled(path.isEmpty || isLoading || errorMessage != nil)
                    .accessibilityIdentifier("chooseDirectoryButton")
                }
            }
            .task {
                guard !didLoad else { return }
                didLoad = true
                await load(initialPath)
            }
    }

    private func load(_ target: String) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        var params: [String: Any] = [:]
        if !target.trimmingCharacters(in: .whitespaces).isEmpty {
            params["path"] = target
        }
        do {
            let data = try await model.request("workspace.browse", params, timeout: 15)
            if let response = JSONHelper.decode(WorkspaceBrowseResponse.self, from: data) {
                path = response.path
                parent = response.parent
                home = response.home
                entries = response.entries
            } else {
                errorMessage = "目录数据解析失败"
                entries = []
            }
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            entries = []
        }
    }
}
