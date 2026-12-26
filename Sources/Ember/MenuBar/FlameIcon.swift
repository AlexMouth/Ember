import AppKit

/// Draws the flame of the menu bar.
enum FlameIcon {
    /// Menu-bar flame. `level` nil = template (follows the menu bar's appearance), otherwise
    /// green / orange / red. `remaining` (0...1) adds a small vertical gauge on the right.
    /// `dimmed` fades the whole icon: it comes from an old reading.
    /// `heat` (0...4, see `MenuBarState.heat`) sizes the flame by today's spend; nil draws the usual flame.
    static func image(level: Int?, remaining: Double? = nil, dimmed: Bool = false, heat: Int? = nil) -> NSImage? {
        let icon = drawFlame(level: level, remaining: remaining, heat: heat)
        guard let icon, dimmed else { return icon }
        let img = NSImage(size: icon.size, flipped: false) { rect in
            icon.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 0.5)
            return true
        }
        img.isTemplate = icon.isTemplate
        img.accessibilityDescription = "Ember"
        return img
    }

    /// Point size of the flame for each heat: embers, calm, usual, busy, unusual.
    static let sizes: [CGFloat] = [10, 11.5, 13, 14.5, 16]

    private static func symbol(heat: Int?) -> NSImage? {
        guard let heat else { return NSImage(systemSymbolName: "flame.fill", accessibilityDescription: "Ember") }
        let h = min(max(heat, 0), sizes.count - 1)
        // Nothing spent yet: an outline, like embers waiting.
        let img = NSImage(systemSymbolName: h == 0 ? "flame" : "flame.fill", accessibilityDescription: "Ember")
        let size = img?.withSymbolConfiguration(.init(pointSize: sizes[h], weight: .regular))
        // Always as wide and tall as the biggest flame, bottom aligned: the text next to it does not move.
        guard let size, let big = NSImage(systemSymbolName: "flame.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: sizes.last!, weight: .regular)) else { return size }
        let box = big.size, s = size.size
        let out = NSImage(size: box, flipped: false) { _ in
            size.draw(in: NSRect(x: (box.width - s.width) / 2, y: 0, width: s.width, height: s.height))
            return true
        }
        out.isTemplate = true
        out.accessibilityDescription = "Ember"
        return out
    }

    private static func drawFlame(level: Int?, remaining: Double?, heat: Int?) -> NSImage? {
        guard let base = symbol(heat: heat) else { return nil }
        let color: NSColor? = level.map { [NSColor.systemGreen, .systemOrange, .systemRed][min(max($0, 0), 2)] }
        let flame = color.map { tinted(base, $0) } ?? base
        guard let remaining else {
            flame.isTemplate = color == nil
            return flame
        }
        let fs = base.size, gw: CGFloat = 4, gap: CGFloat = 3
        let h = max(fs.height, 15)
        let img = NSImage(size: NSSize(width: fs.width + gap + gw, height: h), flipped: false) { _ in
            flame.draw(in: NSRect(x: 0, y: (h - fs.height) / 2, width: fs.width, height: fs.height))
            let ink = color ?? .black
            let track = NSRect(x: fs.width + gap, y: 1, width: gw, height: h - 2)
            ink.withAlphaComponent(0.3).setFill()
            NSBezierPath(roundedRect: track, xRadius: gw / 2, yRadius: gw / 2).fill()
            let fill = NSRect(x: track.minX, y: track.minY, width: gw, height: max(gw, track.height * remaining))
            ink.setFill()
            NSBezierPath(roundedRect: fill, xRadius: gw / 2, yRadius: gw / 2).fill()
            return true
        }
        img.isTemplate = color == nil
        img.accessibilityDescription = "Ember"
        return img
    }

    /// `img` painted in `color` (palette colors do not reach an image drawn by hand).
    private static func tinted(_ img: NSImage, _ color: NSColor) -> NSImage {
        let out = NSImage(size: img.size, flipped: false) { rect in
            img.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        out.isTemplate = false
        out.accessibilityDescription = "Ember"
        return out
    }
}
