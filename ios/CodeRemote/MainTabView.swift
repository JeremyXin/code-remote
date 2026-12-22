import SwiftUI

enum MainTab: String, CaseIterable, Identifiable {
    case sessions
    case terminals
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sessions: return "会话"
        case .terminals: return "终端"
        case .settings: return "设置"
        }
    }

    var icon: String {
        switch self {
        case .sessions: return "bubble.left.and.bubble.right"
        case .terminals: return "terminal"
        case .settings: return "gearshape"
        }
    }

    var selectedIcon: String {
        switch self {
        case .sessions: return "bubble.left.and.bubble.right.fill"
        case .terminals: return "terminal.fill"
        case .settings: return "gearshape.fill"
        }
    }

    var accessibilityIdentifier: String { "tabBar-\(rawValue)" }
}

/// Split Liquid Glass dock: translucent 3-tab capsule with matched-geometry selection,
/// optionally paired with a detached circular floating primary action button on the right.
struct FloatingTabBar: View {
    @Binding var selection: MainTab
    var actionIcon: String = "plus"
    var actionLabel: String = "新建"
    var actionIdentifier: String? = nil
    var onAction: (() -> Void)? = nil

    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach(MainTab.allCases) { tab in
                    let isSelected = selection == tab
                    Button {
                        withAnimation(.snappy(duration: 0.26, extraBounce: 0)) {
                            selection = tab
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: isSelected ? tab.selectedIcon : tab.icon)
                                .font(.system(size: 16, weight: isSelected ? .semibold : .medium))
                            Text(tab.title)
                                .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .foregroundStyle(isSelected ? Theme.ink : Theme.inkSecondary)
                        .background {
                            if isSelected {
                                Capsule(style: .continuous)
                                    .fill(Theme.surfaceSecondary)
                                    .matchedGeometryEffect(id: "floatingTabSelection", in: namespace)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(tab.accessibilityIdentifier)
                }
            }
            .padding(5)
            .frame(maxWidth: onAction == nil ? 290 : 256)
            .background(.ultraThinMaterial, in: Capsule(style: .continuous))
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.6)
            )
            .shadow(color: Color.black.opacity(0.14), radius: 16, x: 0, y: 8)

            if let onAction {
                Button(action: onAction) {
                    Image(systemName: actionIcon)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 56, height: 56)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(
                            Circle()
                                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.6)
                        )
                        .shadow(color: Color.black.opacity(0.14), radius: 16, x: 0, y: 8)
                }
                .buttonStyle(DockCircleButtonStyle())
                .accessibilityLabel(actionLabel)
                .modifier(OptionalAccessibilityIdentifier(id: actionIdentifier))
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 6)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

private struct DockCircleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1.0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

private struct OptionalAccessibilityIdentifier: ViewModifier {
    let id: String?
    func body(content: Content) -> some View {
        if let id {
            content.accessibilityIdentifier(id)
        } else {
            content
        }
    }
}

struct MainTabView: View {
    @State private var selection: MainTab = .sessions

    var body: some View {
        Group {
            switch selection {
            case .sessions:
                SessionListView(selectedTab: $selection)
            case .terminals:
                TerminalTabView(selectedTab: $selection)
            case .settings:
                SettingsView(selectedTab: $selection)
            }
        }
    }
}
