import SwiftUI

/// Session-list "需要关注" card: replaces the old single approval row with priority-ordered
/// P0 (approval / waiting) and P1 (failed / completed) entries, collapsed to 3 rows.
struct AttentionCardView: View {
    let items: [AttentionItem]
    @Binding var expanded: Bool
    let isOffline: Bool
    let busySessionId: String?
    let onMarkAllRead: () -> Void
    let onRowTap: (AttentionItem) -> Void
    let onActionTap: (AttentionItem) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var visibleItems: [AttentionItem] {
        expanded ? items : Array(items.prefix(AttentionCenter.collapsedLimit))
    }

    private var hasP1: Bool {
        items.contains { !$0.isP0 }
    }

    private var hasOverflow: Bool {
        items.count > AttentionCenter.collapsedLimit
    }

    /// Accessibility text sizes switch to the stacked layout: multi-line metadata and the action
    /// button moves below the row body (r1 §4.5 / §7.2).
    private var usesStackedLayout: Bool {
        dynamicTypeSize.isAccessibilitySize
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Rectangle()
                        .fill(Theme.border)
                        .frame(height: 0.75)
                        .padding(.horizontal, 12)
                }
                row(item)
            }
            if hasOverflow {
                Rectangle()
                    .fill(Theme.border)
                    .frame(height: 0.75)
                showAllButton
            }
        }
        .padding(.vertical, 2)
        .background(
            Theme.surfaceSecondary,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 0.75)
        )
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("需要关注")
                .font(Theme.caption(11.5, weight: .semibold))
                .foregroundStyle(Theme.inkSecondary)
                .tracking(0.2)
                .accessibilityIdentifier("attentionCard")
                .accessibilityLabel("需要关注，共 \(items.count) 项")
            Text("\(items.count)")
                .font(Theme.caption(11, weight: .medium))
                .foregroundStyle(Theme.inkTertiary)
                .monospacedDigit()
                .accessibilityHidden(true)
            Spacer(minLength: 8)
            if hasP1 {
                Button {
                    onMarkAllRead()
                } label: {
                    Text("全部已读")
                        .font(Theme.caption(11.5, weight: .medium))
                        .foregroundStyle(Theme.inkSecondary)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("attentionMarkAllReadButton")
                .accessibilityLabel("将已完成和出错的会话标记为已读")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
    }

    private var showAllButton: some View {
        Button {
            let animation: Animation = reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.22, extraBounce: 0)
            withAnimation(animation) {
                expanded.toggle()
            }
        } label: {
            HStack(spacing: 5) {
                Text(expanded ? "收起" : "查看全部 \(items.count) 条")
                    .font(Theme.subhead(12, weight: .medium))
                    .foregroundStyle(Theme.inkSecondary)
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.inkTertiary)
            }
            .frame(maxWidth: .infinity, minHeight: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("attentionShowAllButton")
        .accessibilityLabel(expanded ? "收起需要关注列表" : "查看全部 \(items.count) 条")
    }

    @ViewBuilder
    private func row(_ item: AttentionItem) -> some View {
        if usesStackedLayout {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    statusDot(item)
                        .padding(.top, 7)
                    rowBody(item, wraps: true)
                }
                HStack {
                    Spacer(minLength: 0)
                    actionButton(item)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        } else {
            HStack(alignment: .center, spacing: 8) {
                statusDot(item)
                rowBody(item, wraps: false)
                actionButton(item)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }
    }

    private func statusDot(_ item: AttentionItem) -> some View {
        Circle()
            .fill(dotColor(item))
            .frame(width: 7, height: 7)
            .accessibilityHidden(true)
    }

    private func rowBody(_ item: AttentionItem, wraps: Bool) -> some View {
        Button {
            onRowTap(item)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                titleRow(item, wraps: wraps)
                metadata(item, wraps: wraps)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("attentionRow-\(item.sessionId)")
        .accessibilityLabel(item.rowAccessibilityLabel)
        .disabled(isOffline)
        .opacity(isOffline ? 0.45 : 1)
        .accessibilityHint(isOffline ? "当前离线，重连后可操作" : "")
    }

    @ViewBuilder
    private func titleRow(_ item: AttentionItem, wraps: Bool) -> some View {
        if wraps {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(Theme.rowTitle(13.5))
                    .tracking(-0.1)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let badge = item.sourceBadgeLabel {
                    SessionKindBadge(label: badge, kind: item.kind, backgroundColor: Theme.canvas)
                        .fixedSize()
                }
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(item.title)
                    .font(Theme.rowTitle(13.5))
                    .tracking(-0.1)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                if let badge = item.sourceBadgeLabel {
                    SessionKindBadge(label: badge, kind: item.kind, backgroundColor: Theme.canvas)
                        .fixedSize()
                }
            }
        }
    }

    @ViewBuilder
    private func metadata(_ item: AttentionItem, wraps: Bool) -> some View {
        if wraps {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.reason.reasonText)
                    .font(Theme.caption(11, weight: .medium))
                    .foregroundStyle(reasonTextColor(item.reason))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if !item.directoryName.isEmpty {
                        Text(item.directoryName)
                            .font(Theme.geistMono(10.5))
                            .foregroundStyle(Theme.inkSecondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("·")
                            .font(Theme.caption(11))
                            .foregroundStyle(Theme.inkTertiary)
                    }
                    Text(item.relativeTime())
                        .font(Theme.caption(11))
                        .foregroundStyle(Theme.inkTertiary)
                        .monospacedDigit()
                        .fixedSize()
                }
            }
        } else {
            HStack(spacing: 4) {
                Text(item.reason.reasonText)
                    .font(Theme.caption(11, weight: .medium))
                    .foregroundStyle(reasonTextColor(item.reason))
                if !item.directoryName.isEmpty {
                    Text("·")
                        .font(Theme.caption(11))
                        .foregroundStyle(Theme.inkTertiary)
                    Text(item.directoryName)
                        .font(Theme.geistMono(10.5))
                        .foregroundStyle(Theme.inkSecondary)
                        .lineLimit(1)
                }
                Text("·")
                    .font(Theme.caption(11))
                    .foregroundStyle(Theme.inkTertiary)
                Text(item.relativeTime())
                    .font(Theme.caption(11))
                    .foregroundStyle(Theme.inkTertiary)
                    .monospacedDigit()
                    .fixedSize()
            }
            .lineLimit(1)
        }
    }

    private func actionButton(_ item: AttentionItem) -> some View {
        let busy = busySessionId == item.sessionId
        return Button {
            onActionTap(item)
        } label: {
            Group {
                if busy {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Text(item.reason.actionTitle)
                }
            }
            .font(Theme.subhead(11.5, weight: .semibold))
            .foregroundStyle(item.isP0 ? Theme.primaryLabel : Theme.ink)
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 30)
            .background(
                item.isP0 ? Theme.primaryFill : Theme.canvas,
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(item.isP0 ? Color.clear : Theme.borderStrong, lineWidth: 0.8)
            )
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(AttentionPressButtonStyle())
        .fixedSize()
        .accessibilityIdentifier("attentionAction-\(item.sessionId)")
        .accessibilityLabel(item.actionAccessibilityLabel)
        .disabled(isOffline || busy)
        .opacity(isOffline ? 0.45 : 1)
        .accessibilityHint(isOffline ? "当前离线，重连后可操作" : "")
    }

    private func dotColor(_ item: AttentionItem) -> Color {
        if item.isP0 { return Theme.warn }
        return item.reason.isFailed ? Theme.danger : Theme.ink
    }

    private func reasonTextColor(_ reason: AttentionReason) -> Color {
        switch reason {
        case .approval, .waiting: return Theme.warn
        case .failed: return Theme.danger
        case .completed: return Theme.ink
        }
    }
}

/// Shared tactile press feedback for attention card / banner actions.
struct AttentionPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.86 : 1.0)
            .scaleEffect(configuration.isPressed ? 0.975 : 1.0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
