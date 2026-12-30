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
        case .sessions: return "bubble.left"
        case .terminals: return "terminal"
        case .settings: return "gearshape"
        }
    }

    var selectedIcon: String {
        switch self {
        case .sessions: return "bubble.left.fill"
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
    var sessionBadge: AttentionBadge? = nil
    var onAction: (() -> Void)? = nil

    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 11) {
            HStack(spacing: 4) {
                ForEach(MainTab.allCases) { tab in
                    let isSelected = selection == tab
                    let badge = tab == .sessions ? activeBadge : nil
                    Button {
                        withAnimation(.snappy(duration: 0.26, extraBounce: 0)) {
                            selection = tab
                        }
                    } label: {
                        VStack(spacing: 2.5) {
                            Image(systemName: isSelected ? tab.selectedIcon : tab.icon)
                                .font(.system(size: 15.5, weight: isSelected ? .semibold : .regular))
                                .overlay(alignment: .topTrailing) {
                                    if let badge {
                                        AttentionBadgeView(badge: badge)
                                            .offset(x: 9, y: -6)
                                    }
                                }
                            Text(tab.title)
                                .font(Theme.label(10, weight: isSelected ? .semibold : .medium))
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
                    .accessibilityValue(Text(tab == .sessions ? badgeValue(badge) : ""))
                }
            }
            .padding(4)
            .frame(maxWidth: onAction == nil ? 286 : 256)
            .background(.ultraThinMaterial, in: Capsule(style: .continuous))
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6)
            )
            .shadow(color: Color.black.opacity(0.11), radius: 16, x: 0, y: 8)

            if let onAction {
                Button(action: onAction) {
                    Image(systemName: actionIcon)
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 54, height: 54)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(
                            Circle()
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6)
                        )
                        .shadow(color: Color.black.opacity(0.11), radius: 16, x: 0, y: 8)
                }
                .buttonStyle(DockCircleButtonStyle())
                .accessibilityLabel(actionLabel)
                .modifier(OptionalAccessibilityIdentifier(id: actionIdentifier))
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 6)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private var activeBadge: AttentionBadge? {
        guard let sessionBadge, sessionBadge.count > 0 else { return nil }
        return sessionBadge
    }

    private func badgeValue(_ badge: AttentionBadge?) -> String {
        guard let badge, badge.count > 0 else { return "" }
        return "\(badge.count) 项需要关注"
    }
}

struct AttentionBadgeView: View {
    let badge: AttentionBadge

    var body: some View {
        Text(badge.count > 99 ? "99+" : "\(badge.count)")
            .font(.system(size: 10, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(badge.emphasized ? Color(red: 0x11 / 255, green: 0x11 / 255, blue: 0x13 / 255) : Theme.primaryLabel)
            .padding(.horizontal, 4)
            .frame(minWidth: 16, minHeight: 16)
            .background(badge.emphasized ? Theme.warn : Theme.primaryFill, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(Theme.canvas, lineWidth: 1.5)
            )
            .fixedSize()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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
    @EnvironmentObject var attention: AttentionCenter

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
        .overlay(alignment: .top) {
            InAppNoticeOverlay()
        }
        .onAppear {
            attention.setVisibleTab(selection)
        }
        .onChange(of: selection) { _, newTab in
            attention.setVisibleTab(newTab)
        }
        .onChange(of: attention.navigationRequest) { _, request in
            guard request != nil else { return }
            withAnimation(.snappy(duration: 0.26, extraBounce: 0)) {
                selection = .sessions
            }
        }
    }
}
