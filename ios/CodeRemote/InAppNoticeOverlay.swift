import SwiftUI
import UIKit

/// App-wide transient banner shown above every tab when a real-time attention event arrives
/// while the user cannot already see it. Hidden on the session list root and the matching chat.
struct InAppNoticeOverlay: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var attention: AttentionCenter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            if model.state == .connected,
               let banner = attention.banner,
               let content = attention.bannerContent() {
                bannerView(content)
                    .transition(bannerTransition)
                    .id(banner.id)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
            }
            Spacer(minLength: 0)
            if let toast = attention.toast {
                toastView(toast)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 86)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(
            reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.26, extraBounce: 0),
            value: attention.banner?.id
        )
        .animation(.easeOut(duration: 0.15), value: attention.toast?.id)
        .task(id: attention.banner?.id) {
            guard let banner = attention.banner else { return }
            let nanoseconds = UInt64(banner.duration * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanoseconds)
            guard !Task.isCancelled else { return }
            attention.expireBanner(id: banner.id)
        }
        .task(id: attention.toast?.id) {
            guard let toast = attention.toast else { return }
            let nanoseconds = UInt64(AttentionCenter.toastDuration * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanoseconds)
            guard !Task.isCancelled else { return }
            attention.expireToast(id: toast.id)
        }
        .onChange(of: attention.banner?.id) { _, newId in
            guard newId != nil, let content = attention.bannerContent() else { return }
            UIAccessibility.post(notification: .announcement, argument: content.accessibilityLabel)
        }
        .onChange(of: attention.toast?.id) { _, newId in
            guard newId != nil, let toast = attention.toast else { return }
            UIAccessibility.post(notification: .announcement, argument: toast.message)
        }
        .sensoryFeedback(.warning, trigger: attention.haptic) { _, new in
            new?.kind == .warning
        }
        .sensoryFeedback(.impact(weight: .light), trigger: attention.haptic) { _, new in
            new?.kind == .impact
        }
        .sensoryFeedback(.error, trigger: attention.haptic) { _, new in
            new?.kind == .error
        }
    }

    private var bannerTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .move(edge: .top).combined(with: .opacity)
    }

    private func bannerView(_ content: AttentionBannerContent) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(dotColor(content.dotTone))
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)

            Button {
                attention.activateBanner()
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(content.title)
                        .font(Theme.geist(13, weight: .semibold, relativeTo: .subheadline))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if !content.subtitle.isEmpty {
                        Text(content.subtitle)
                            .font(Theme.geist(11, weight: .regular, relativeTo: .caption))
                            .foregroundStyle(Theme.inkSecondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("inAppNoticeBanner")
            .accessibilityLabel(content.accessibilityLabel)

            Button {
                attention.activateBanner()
            } label: {
                Text(content.actionTitle)
                    .font(Theme.subhead(12, weight: .semibold))
                    .foregroundStyle(content.isP0 ? Theme.primaryLabel : Theme.ink)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 34)
                    .background(
                        content.isP0 ? Theme.primaryFill : Theme.canvas,
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(content.isP0 ? Color.clear : Theme.borderStrong, lineWidth: 0.8)
                    )
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(AttentionPressButtonStyle())
            .fixedSize()
            .accessibilityIdentifier("inAppNoticeActionButton")
            .accessibilityLabel(content.actionAccessibilityLabel)

            Button {
                attention.dismissBanner()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.inkSecondary)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("inAppNoticeDismissButton")
            .accessibilityLabel("关闭提示")
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.7)
        )
        .shadow(color: Color.black.opacity(0.18), radius: 15, x: 0, y: 6)
        .simultaneousGesture(
            DragGesture(minimumDistance: 12).onEnded { value in
                if value.translation.height < -16 {
                    attention.dismissBanner()
                }
            }
        )
    }

    private func toastView(_ toast: AttentionToast) -> some View {
        Text(toast.message)
            .font(Theme.caption(12, weight: .medium))
            .foregroundStyle(Theme.primaryLabel)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Theme.primaryFill.opacity(0.94), in: Capsule())
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(toast.message)
    }

    private func dotColor(_ tone: AttentionDotTone) -> Color {
        switch tone {
        case .warn: return Theme.warn
        case .danger: return Theme.danger
        case .ink: return Theme.ink
        }
    }
}
