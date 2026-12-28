import AppKit
import CoreText
import SwiftUI

/// Outfit, for titles and figures. It comes with the app; without it, the system's rounded font takes over.
enum EmberFont {
    private static let available: Bool = {
        guard let folder = Bundle.ember.url(forResource: "Fonts", withExtension: nil) else { return false }
        return ["Outfit-Medium", "Outfit-SemiBold"].allSatisfy {
            CTFontManagerRegisterFontsForURL(folder.appendingPathComponent($0 + ".ttf") as CFURL, .process, nil)
                || NSFont(name: $0, size: 12) != nil
        }
    }()

    static func font(_ size: CGFloat, bold: Bool = false) -> Font {
        available ? .custom(bold ? "Outfit-SemiBold" : "Outfit-Medium", fixedSize: size)
            : .system(size: size, weight: bold ? .semibold : .medium, design: .rounded)
    }
}

extension Font {
    static func ember(_ size: CGFloat, bold: Bool = false) -> Font { EmberFont.font(size, bold: bold) }
}
