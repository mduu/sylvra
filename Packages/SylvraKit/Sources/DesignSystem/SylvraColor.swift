import AppKit
import SwiftUI

/// Brand color tokens derived from the app icon (see specs/ux.md §3.1).
public enum SylvraColor {
    /// Primary brand color: key actions, active states.
    public static let brandPrimary = dynamic(light: 0x6C48C6, dark: 0xB39AF2)
    /// Secondary surfaces, selected rows, subtle fills.
    public static let brandSecondary = dynamic(light: 0xB39AF2, dark: 0x4B2A8A)
    /// Very light tints, hover backgrounds, empty states.
    public static let brandTint = dynamic(light: 0xEADFFF, dark: 0x2D1857)
    /// Something runs low (e.g. the Claude usage left): needs attention soon.
    public static let statusWarning = dynamic(light: 0xE8891C, dark: 0xF5A23D)
    /// Almost used up or blocked.
    public static let statusCritical = dynamic(light: 0xD93A3A, dark: 0xF06262)
    /// Accent for the focus of attention (use sparingly).
    public static let accentGold = dynamic(light: 0xE2B44F, dark: 0xF7DC86)
    /// A published contract (other systems rely on it): amber, dark enough for small text in light mode.
    public static let publishedContract = dynamic(light: 0x9A5A00, dark: 0xF6BD5F)
    /// Gold glow and specular highlights.
    public static let accentGoldSoft = dynamic(light: 0xFFF1BF, dark: 0xFFF1BF)
    /// Brand backgrounds (splash, empty states, onboarding).
    public static let canvasDeep = dynamic(light: 0x170A33, dark: 0x0B051A)
    /// Terminal background: dark violet in both appearances (slightly lifted in light mode).
    public static let terminalBackground = dynamic(light: 0x1F1240, dark: 0x0B051A)
    /// Terminal text on `terminalBackground`.
    public static let terminalForeground = dynamic(light: 0xF1ECFF, dark: 0xE4DCF7)
    /// Terminal text selection.
    public static let terminalSelection = dynamic(light: 0x4B2A8A, dark: 0x3A2270)

    // MARK: Window surfaces (from the design preview)

    /// Main content background (PR column, window).
    public static let surfacePrimary = dynamic(light: 0xFBFAFE, dark: 0x120A26)
    /// Sidebar and inspector.
    public static let surfaceSidebar = dynamic(light: 0xF5F2FC, dark: 0x140B2A)
    /// Cards and elevated panels on a surface.
    public static let surfaceElevated = dynamic(light: 0xFFFFFF, dark: 0x1C1236)
    /// Selected rows (inbox selection, file selection).
    public static let surfaceSelected = dynamic(light: 0xECE4FB, dark: 0x2A1B4E)
    /// Panel edge handle at rest: white in light mode, a lighter violet that stands out from the dark surfaces.
    public static let handleFill = dynamic(light: 0xFFFFFF, dark: 0x4A3388)
    /// Panel edge handle under the pointer (brighter than at rest in both appearances).
    public static let handleFillHover = dynamic(light: 0xEADFFF, dark: 0x6A4CB8)
    /// Chevron of a hovered panel edge handle.
    public static let handleChevronHover = dynamic(light: 0x6C48C6, dark: 0xF1ECFF)

    // MARK: Diff surface

    /// Background of code in the diff (a calm, slightly violet canvas).
    public static let codeSurface = dynamic(light: 0xFFFFFF, dark: 0x130B26)
    /// Gutter behind line numbers.
    public static let codeGutter = dynamic(light: 0xF6F3FC, dark: 0x0F0820)
    /// Hairlines inside the diff.
    public static let codeHairline = dynamic(light: 0xE6E0F2, dark: 0x2A1F45)
    /// Added lines (fresh teal-green, harmonizes with violet).
    public static let diffAdded = dynamic(light: 0x1E9E6A, dark: 0x4BD39A)
    /// Removed lines (soft coral).
    public static let diffRemoved = dynamic(light: 0xD8435E, dark: 0xF2738A)

    /// Focus: what a pull request needs along with its core (tests, wiring); the core itself is `brandPrimary`.
    public static let focusSupporting = dynamic(light: 0x3B82C4, dark: 0x6FB1EA)
    /// Focus: what merely comes with a pull request (formatting, renames followed through, lockfiles); muted.
    public static let focusNoise = dynamic(light: 0xA9A2BC, dark: 0x6A6283)

    /// What the user writes (questions, comments, inputs): start of the user accent (green), see `UserAccent`.
    public static let userAccentStart = dynamic(light: 0x2BB673, dark: 0x5ED89A)
    /// End of the user accent (turquoise).
    public static let userAccentEnd = dynamic(light: 0x17A2B8, dark: 0x4CC9D9)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return NSColor(hex: isDark ? dark : light)
            }
        )
    }
}

extension NSColor {
    fileprivate convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
