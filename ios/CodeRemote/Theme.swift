import SwiftUI
import UIKit

/// Route B (Pure Crisp Utility) + Geist / Geist Mono design tokens.
/// Adaptive Light & Dark appearances: pure white edge-to-edge lists (`canvas`) paired with
/// native iOS grouped contrast (`groupedCanvas` = #F2F2F7 / #000000) for Settings and sheets.
enum Theme {
    private static func dynamic(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }

    private static func hex(_ value: UInt32, alpha: CGFloat = 1.0) -> UIColor {
        UIColor(
            red: CGFloat((value >> 16) & 0xFF) / 255.0,
            green: CGFloat((value >> 8) & 0xFF) / 255.0,
            blue: CGFloat(value & 0xFF) / 255.0,
            alpha: alpha
        )
    }

    // MARK: - Surfaces
    /// Pure edge-to-edge list & chat background (#FFFFFF / #0B0B0D)
    static let canvas = dynamic(light: hex(0xFFFFFF), dark: hex(0x0B0B0D))
    /// Native iOS grouped canvas for Settings & sheets (#F2F2F7 / #000000)
    static let groupedCanvas = dynamic(light: hex(0xF2F2F7), dark: hex(0x000000))
    /// Elevated card surface (#FFFFFF / #16161A)
    static let surface = dynamic(light: hex(0xFFFFFF), dark: hex(0x16161A))
    /// Subtle pill / tool line / active dock fill (#F4F4F6 / #1D1D22)
    static let surfaceSecondary = dynamic(light: hex(0xF4F4F6), dark: hex(0x1D1D22))
    /// Hairline separator (#EFEFF2 / #232329)
    static let border = dynamic(light: hex(0xEFEFF2), dark: hex(0x232329))
    /// Stronger control stroke (#DCDCE2 / #32323B)
    static let borderStrong = dynamic(light: hex(0xDCDCE2), dark: hex(0x32323B))

    // MARK: - Monochrome Ink
    static let ink = dynamic(light: hex(0x111113), dark: hex(0xF3F3F6))
    static let inkSecondary = dynamic(light: hex(0x6E6E77), dark: hex(0x8E8E98))
    static let inkTertiary = dynamic(light: hex(0xA8A8B2), dark: hex(0x575761))

    // MARK: - Primary Black<->White Inversion CTA
    static let primaryFill = dynamic(light: hex(0x111113), dark: hex(0xF5F5F7))
    static let primaryLabel = dynamic(light: hex(0xFFFFFF), dark: hex(0x0B0B0D))

    // MARK: - Brand Accent (Reserved sparingly; Route B stays crisp monochrome)
    static let accent = dynamic(light: hex(0xC85934), dark: hex(0xE06D46))
    static let accentSoft = dynamic(light: hex(0xFAECE6), dark: hex(0x2D1D17))

    // MARK: - Semantic Status (strictly for real signals)
    static let live = dynamic(light: hex(0x16A34A), dark: hex(0x22C55E))
    static let liveSoft = dynamic(light: hex(0xE8F6EE), dark: hex(0x12291C))
    static let warn = dynamic(light: hex(0xC27803), dark: hex(0xF59E0B))
    static let warnSoft = dynamic(light: hex(0xFDF6E7), dark: hex(0xF59E0B, alpha: 0.14))
    static let danger = dynamic(light: hex(0xDC2626), dark: hex(0xEF4444))
    static let code = dynamic(light: hex(0x157F3D), dark: hex(0x6EE7B7))

    // MARK: - Always-Dark Terminal Stage & Hardware Keycaps
    static let terminalBg = Color(red: 0.047, green: 0.051, blue: 0.063)
    static let terminalChrome = Color(red: 0.078, green: 0.086, blue: 0.102)
    static let terminalPanel = Color(red: 0.067, green: 0.074, blue: 0.088)
    static let keycapTop = Color(red: 0.155, green: 0.168, blue: 0.195)
    static let keycapBottom = Color(red: 0.112, green: 0.122, blue: 0.145)
    static let keycapRim = Color.white.opacity(0.11)

    // MARK: - Bundled Geist / Geist Mono Typography (Dynamic Type scaled; Chinese cascades to PingFang SC)
    static let bundledFontNames = [
        "Geist-Regular",
        "Geist-Medium",
        "Geist-SemiBold",
        "GeistMono-Regular",
        "GeistMono-Medium",
    ]

    enum GeistWeight {
        case regular, medium, semibold

        var postScriptName: String {
            switch self {
            case .regular: return "Geist-Regular"
            case .medium: return "Geist-Medium"
            case .semibold: return "Geist-SemiBold"
            }
        }
    }

    static func geist(_ size: CGFloat, weight: GeistWeight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        Font.custom(weight.postScriptName, size: size, relativeTo: style)
    }

    static func geistMono(_ size: CGFloat, medium: Bool = false, relativeTo style: Font.TextStyle = .caption2) -> Font {
        Font.custom(medium ? "GeistMono-Medium" : "GeistMono-Regular", size: size, relativeTo: style)
    }

    static func display(_ size: CGFloat = 25, weight: GeistWeight = .semibold) -> Font {
        geist(size, weight: weight, relativeTo: .title2)
    }

    static func rowTitle(_ size: CGFloat = 15.5) -> Font {
        geist(size, weight: .medium, relativeTo: .body)
    }

    static func prose(_ size: CGFloat = 15) -> Font {
        geist(size, weight: .regular, relativeTo: .body)
    }

    static func subhead(_ size: CGFloat = 13, weight: GeistWeight = .regular) -> Font {
        geist(size, weight: weight, relativeTo: .subheadline)
    }

    static func label(_ size: CGFloat = 12, weight: GeistWeight = .medium) -> Font {
        geist(size, weight: weight, relativeTo: .footnote)
    }

    static func caption(_ size: CGFloat = 11.5, weight: GeistWeight = .regular) -> Font {
        geist(size, weight: weight, relativeTo: .caption)
    }
}

/// Dual-weight geometric brand wordmark: **Code** (Semibold ink) + Remote (Regular secondary ink).
struct BrandWordmarkView: View {
    var size: CGFloat = 25

    var body: some View {
        HStack(spacing: 5) {
            Text("Code")
                .font(Theme.display(size, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Text("Remote")
                .font(Theme.display(size, weight: .regular))
                .foregroundStyle(Theme.inkSecondary)
        }
        .tracking(-size * 0.036)
    }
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
    var pill: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let radius: CGFloat = pill ? 999 : (compact ? 10 : 13)
        configuration.label
            .font(Theme.subhead(compact ? 12.5 : 14.5, weight: .semibold))
            .foregroundStyle(Theme.primaryLabel)
            .padding(.horizontal, compact ? 14 : 18)
            .padding(.vertical, compact ? 8 : 13)
            .background(Theme.primaryFill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .opacity(configuration.isPressed ? 0.86 : 1.0)
            .scaleEffect(configuration.isPressed ? 0.975 : 1.0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// Tactile hairline secondary button with subtle press scale.
struct MonolithSecondaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    var pill: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let radius: CGFloat = pill ? 999 : (compact ? 10 : 13)
        configuration.label
            .font(Theme.subhead(compact ? 12.5 : 14.5, weight: .medium))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, compact ? 12 : 18)
            .padding(.vertical, compact ? 8 : 12)
            .background(pill ? Color.clear : Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Theme.borderStrong, lineWidth: 0.8)
            )
            .opacity(configuration.isPressed ? 0.78 : 1.0)
            .scaleEffect(configuration.isPressed ? 0.975 : 1.0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// Minimal icon badge (kept for pairing / machine picker where subtle framing adds structure).
struct MonochromeIconBadge: View {
    let systemName: String
    var highlighted: Bool = false

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(highlighted ? Theme.ink : Theme.inkSecondary)
            .frame(width: 28, height: 28)
            .background(Theme.surfaceSecondary)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// Compact session type stamp used in session lists: 后台会话 / 终端交互 / 应用托管.
struct SessionKindBadge: View {
    let label: String
    let kind: ClaudeSessionKind
    /// Optional surface override so badges placed on `surfaceSecondary` cards can use `canvas`.
    var backgroundColor: Color? = nil

    var body: some View {
        Text(label)
            .font(Theme.geist(10.5, weight: .medium, relativeTo: .footnote))
            .tracking(0.2)
            .foregroundStyle(Theme.inkSecondary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                backgroundColor ?? (kind == .background ? Theme.surfaceSecondary : Color.clear),
                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: 0.8)
            )
    }

    private var borderColor: Color {
        switch kind {
        case .background: return .clear
        case .interactive: return Theme.borderStrong
        case .managed: return Theme.border
        case .unknown: return .clear
        }
    }
}
