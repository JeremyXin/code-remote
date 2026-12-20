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
        case .sessions: return "bubble.left.and.bubble.right.fill"
        case .terminals: return "terminal.fill"
        case .settings: return "gearshape.fill"
        }
    }

    var accessibilityIdentifier: String { "tabBar-\(rawValue)" }
}

/// Floating translucent tab bar (material + matched-geometry capsule selection).
struct FloatingTabBar: View {
    @Binding var selection: MainTab
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 4) {
            ForEach(MainTab.allCases) { tab in
                Button {
                    withAnimation(.snappy(duration: 0.28, extraBounce: 0)) {
                        selection = tab
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 17, weight: .semibold))
                            .symbolRenderingMode(.hierarchical)
                        Text(tab.title)
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .foregroundStyle(selection == tab ? Color.accentColor : Color.secondary)
                    .background {
                        if selection == tab {
                            Capsule(style: .continuous)
                                .fill(Color.accentColor.opacity(0.14))
                                .matchedGeometryEffect(id: "floatingTabSelection", in: namespace)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(tab.accessibilityIdentifier)
            }
        }
        .padding(6)
        .frame(maxWidth: 300)
        .background(.ultraThinMaterial, in: Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .shadow(color: Color.black.opacity(0.16), radius: 18, x: 0, y: 8)
        .padding(.horizontal, 24)
        .padding(.bottom, 4)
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
