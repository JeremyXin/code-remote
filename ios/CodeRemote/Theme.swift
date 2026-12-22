import SwiftUI
import UIKit

/// Centralized MONOLITH design tokens (adaptive Light & Dark appearances).
/// Monochrome Swiss precision with a single warm terracotta brand accent matching the PULSE icon.
enum Theme {
    private static func dynamic(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }

    private static func hex(_ value: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((value >> 16) & 0xFF) / 255.0,
            green: CGFloat((value >> 8) & 0xFF) / 255.0,
            blue: CGFloat(value & 0xFF) / 255.0,
            alpha: 1.0
        )
    }

    // Surfaces
    static let canvas = dynamic(light: hex(0xFAFAFA), dark: hex(0x09090B))
    static let surface = dynamic(light: hex(0xFFFFFF), dark: hex(0x131316))
    static let surfaceSecondary = dynamic(light: hex(0xF3F3F5), dark: hex(0x1C1C21))
    static let border = dynamic(light: hex(0xE4E4E7), dark: hex(0x26262C))
    static let borderStrong = dynamic(light: hex(0xD4D4D8), dark: hex(0x363640))

    // Typography & Monochrome Ink
    static let ink = dynamic(light: hex(0x0A0A0C), dark: hex(0xFAFAFA))
    static let inkSecondary = dynamic(light: hex(0x62626B), dark: hex(0x9898A3))
    static let inkTertiary = dynamic(light: hex(0xA1A1AA), dark: hex(0x5A5A65))

    // Primary Black<->White Inversion CTA
    static let primaryFill = dynamic(light: hex(0x0E0E10), dark: hex(0xFAFAFA))
    static let primaryLabel = dynamic(light: hex(0xFFFFFF), dark: hex(0x09090B))

    // Brand Accent (Warm Terracotta — matching PULSE icon dot)
    static let accent = dynamic(light: hex(0xC85934), dark: hex(0xE06D46))
    static let accentSoft = dynamic(light: hex(0xFAECE6), dark: hex(0x2D1D17))

    // Semantic Status (strictly for real signals)
    static let live = dynamic(light: hex(0x15803D), dark: hex(0x22C55E))
    static let liveSoft = dynamic(light: hex(0xE8F6EE), dark: hex(0x12291C))
    static let warn = dynamic(light: hex(0xB45309), dark: hex(0xF59E0B))
    static let warnSoft = dynamic(light: hex(0xFEF6E7), dark: hex(0x2A2110))
    static let danger = dynamic(light: hex(0xDC2626), dark: hex(0xEF4444))
    static let code = dynamic(light: hex(0x157F3D), dark: hex(0x6EE7B7))

    // Always-Dark Terminal Stage & Hardware Keycaps
    static let terminalBg = Color(red: 0.047, green: 0.051, blue: 0.063)
    static let terminalChrome = Color(red: 0.078, green: 0.086, blue: 0.102)
    static let terminalPanel = Color(red: 0.067, green: 0.074, blue: 0.088)
    static let keycapTop = Color(red: 0.155, green: 0.168, blue: 0.195)
    static let keycapBottom = Color(red: 0.112, green: 0.122, blue: 0.145)
    static let keycapRim = Color.white.opacity(0.11)
}

/// Renders the bundled PULSE brand mark image with an authentic iOS squircle silhouette.
struct BrandMarkView: View {
    var size: CGFloat = 56
    var cornerRadius: CGFloat? = nil

    private var radius: CGFloat {
        cornerRadius ?? (size * 0.235)
    }

    var body: some View {
        Group {
            if UIImage(named: "BrandIcon") != nil {
                Image("BrandIcon")
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color(red: 0.078, green: 0.078, blue: 0.086)
                    Image(systemName: "terminal.fill")
                        .font(.system(size: size * 0.44, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
    }
}

/// Tactile primary CTA button: matte black in Light Mode, crisp ivory in Dark Mode,
/// with instant pointer-down press feedback (`apple-design` §1).
struct MonolithPrimaryButtonStyle: ButtonStyle {
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.primaryLabel)
            .padding(.horizontal, compact ? 14 : 18)
            .padding(.vertical, compact ? 9 : 13)
            .background(Theme.primaryFill, in: RoundedRectangle(cornerRadius: compact ? 10 : 13, style: .continuous))
            .opacity(configuration.isPressed ? 0.86 : 1.0)
            .scaleEffect(configuration.isPressed ? 0.975 : 1.0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// Tactile hairline secondary button with subtle press scale.
struct MonolithSecondaryButtonStyle: ButtonStyle {
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, compact ? 12 : 18)
            .padding(.vertical, compact ? 8 : 12)
            .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: compact ? 10 : 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 10 : 13, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 0.8)
            )
            .opacity(configuration.isPressed ? 0.78 : 1.0)
            .scaleEffect(configuration.isPressed ? 0.975 : 1.0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// Monochrome rounded-square icon badge used across Settings and secondary rows.
struct MonochromeIconBadge: View {
    let systemName: String
    var highlighted: Bool = false

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(highlighted ? Theme.accent : Theme.ink)
            .frame(width: 30, height: 30)
            .background(highlighted ? Theme.accentSoft : Theme.surfaceSecondary)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
