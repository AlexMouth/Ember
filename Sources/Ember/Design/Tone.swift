import AppKit
import SwiftUI

/// One colour of the design, in its two moods: Aube in light mode, Crépuscule in dark mode.
struct Tone: Equatable {
    /// 0xRRGGBB and opacity.
    struct Shade: Equatable {
        var hex: UInt32
        var alpha: Double = 1

        var rgb: (r: Double, g: Double, b: Double) {
            (Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
        }

        /// What is seen once this shade lies over `under`.
        func over(_ under: Shade) -> Shade {
            func mix(_ a: Double, _ b: Double) -> UInt32 { UInt32(((a * alpha + b * (1 - alpha)) * 255).rounded()) }
            let a = rgb, b = under.rgb
            return Shade(hex: mix(a.r, b.r) << 16 | mix(a.g, b.g) << 8 | mix(a.b, b.b))
        }

        private var luminance: Double {
            func linear(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(rgb.r) + 0.7152 * linear(rgb.g) + 0.0722 * linear(rgb.b)
        }

        /// Contrast of two opaque shades, from 1 to 21 (WCAG).
        func contrast(with other: Shade) -> Double {
            let a = luminance, b = other.luminance
            return (max(a, b) + 0.05) / (min(a, b) + 0.05)
        }
    }

    var light: Shade
    var dark: Shade
    /// Used instead when the Mac asks for more contrast.
    var strongLight: Shade?
    var strongDark: Shade?

    init(_ light: UInt32, _ dark: UInt32, lightAlpha: Double = 1, darkAlpha: Double = 1, strong: (light: UInt32, dark: UInt32)? = nil) {
        self.light = Shade(hex: light, alpha: lightAlpha)
        self.dark = Shade(hex: dark, alpha: darkAlpha)
        strongLight = strong.map { Shade(hex: $0.light) }
        strongDark = strong.map { Shade(hex: $0.dark) }
    }

    /// Follows the appearance of the view it is drawn in.
    var color: Color {
        Color(nsColor: NSColor(name: nil) { look in
            let match = look.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua])
            let shade: Shade = switch match {
            case .darkAqua: dark
            case .accessibilityHighContrastDarkAqua: strongDark ?? dark
            case .accessibilityHighContrastAqua: strongLight ?? light
            default: light
            }
            let c = shade.rgb
            return NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: shade.alpha)
        })
    }
}

/// Every colour of the app. The tests check that its texts can be read on its surfaces.
enum Palette {
    static let ink = Tone(0x2D2233, 0xFFFFFF, strong: (0x000000, 0xFFFFFF))
    static let muted = Tone(0x6B5C70, 0xC9DBE4, strong: (0x2D2233, 0xFFFFFF))
    static let faint = Tone(0x75667A, 0xB4C9D4, strong: (0x2D2233, 0xFFFFFF))

    /// Behind everything, from the top to the bottom.
    static let sky = [Tone(0xFFE3CC, 0x1B4A68), Tone(0xFFD9D0, 0x2F6A84), Tone(0xF1DBEA, 0xA88A86), Tone(0xD6E4FB, 0xF0A77C)]
    static let sun = Tone(0xFFF6E2, 0xFFCF96)
    static let popoverSky = [Tone(0xFFF1E0, 0x1D4D6B), Tone(0xFFE3DC, 0x2C627C), Tone(0xE9E2F6, 0x5F7383)]
    /// A plain surface that lets nothing through: sheets, search, reduced transparency.
    static let panel = Tone(0xFFF8F3, 0x1C4660)
    static let base = Tone(0xFFE9DC, 0x15394F)

    static let card = Tone(0xFFFFFF, 0x0D3046, lightAlpha: 0.68, darkAlpha: 0.78)
    static let sidebar = Tone(0xFFFFFF, 0x0C2E44, lightAlpha: 0.44, darkAlpha: 0.72)
    static let cardLine = Tone(0xFFFFFF, 0xFFFFFF, lightAlpha: 0.9, darkAlpha: 0.16)
    static let shadow = Tone(0x96545A, 0x05161F, lightAlpha: 0.28, darkAlpha: 0.45)
    /// A surface inside a card, or the row picked in a list.
    static let inner = Tone(0xFFFFFF, 0xFFFFFF, lightAlpha: 0.8, darkAlpha: 0.13)
    static let track = Tone(0x623E5C, 0xFFFFFF, lightAlpha: 0.13, darkAlpha: 0.17)
    static let quiet = Tone(0xB9A5B4, 0xFFFFFF, darkAlpha: 0.34)

    static let button = Tone(0x2D2233, 0xFFE3C2)
    static let buttonText = Tone(0xFFFFFF, 0x3A2212)
    static let softButton = Tone(0xFFE6D9, 0xFFFFFF, darkAlpha: 0.13)

    static let accent = Tone(0xF4713F, 0xFFA26B)
    static let gaugeStart = Tone(0xFFB25A, 0xFFE0A0)
    static let gaugeEnd = Tone(0xF4713F, 0xFFA26B)
    static let hot = Tone(0xF0573F, 0xFF8F5E)

    static let success = Tone(0x17694A, 0xC4F3D9)
    static let successBack = Tone(0xD9F0E3, 0x78E1AF, darkAlpha: 0.2)
    static let warning = Tone(0x9A4A08, 0xFFD9A0)
    static let danger = Tone(0xB3301F, 0xFFBFA6)
    static let alertBack = Tone(0xFFE0D6, 0xFF965A, darkAlpha: 0.22)
    static let info = Tone(0x23699B, 0x9FDCE8)

    static let claude = Tone(0xF4713F, 0xFFA26B)
    static let codex = Tone(0x4A9FD8, 0x6FD3E0)
    static let gemini = Tone(0xA98BE0, 0xF6D98A)
    static let kiro = Tone(0xD873A8, 0xF2A9CB)
    static let cursor = Tone(0x57AE93, 0x8FE0BE)
    static let mistral = Tone(0xE0A335, 0xB9B4F5)
}
