import CoreGraphics
import Testing

@testable import Ember

@Suite struct PaletteTests {
    /// Every text colour, on a card over any part of the sky, in both moods.
    @Test func textCanBeReadOnEveryCard() {
        let texts = [Palette.ink, Palette.muted, Palette.faint, Palette.success, Palette.warning, Palette.danger]
        for sky in Palette.sky + Palette.popoverSky + [Palette.sun] {
            for text in texts {
                #expect(text.light.contrast(with: Palette.card.light.over(sky.light)) >= 4.5, "light \(text) on \(sky)")
                #expect(text.dark.contrast(with: Palette.card.dark.over(sky.dark)) >= 4.5, "dark \(text) on \(sky)")
            }
        }
    }

    @Test func textCanBeReadOnPlainPanelsAndButtons() {
        for text in [Palette.ink, Palette.muted, Palette.faint, Palette.danger] {
            #expect(text.light.contrast(with: Palette.panel.light) >= 4.5)
            #expect(text.dark.contrast(with: Palette.panel.dark) >= 4.5)
        }
        #expect(Palette.buttonText.light.contrast(with: Palette.button.light) >= 7)
        #expect(Palette.buttonText.dark.contrast(with: Palette.button.dark) >= 7)
    }

    @Test func mixingAndContrast() {
        let white = Tone.Shade(hex: 0xFFFFFF), black = Tone.Shade(hex: 0)
        #expect(abs(white.contrast(with: black) - 21) < 0.01)
        #expect(white.contrast(with: white) == 1)
        #expect(Tone.Shade(hex: 0xFFFFFF, alpha: 0.5).over(black) == Tone.Shade(hex: 0x808080))
    }
}

@Suite struct LayoutTests {
    @Test func cardsShareTheWidthLeftByTheGaps() {
        #expect(SplitRow.widths(shares: [2, 1], count: 2, total: 918, breakpoint: 720, spacing: 18) == [600, 300])
        // Stacked: too narrow, or alone.
        #expect(SplitRow.widths(shares: [2, 1], count: 2, total: 700, breakpoint: 720, spacing: 18) == nil)
        #expect(SplitRow.widths(shares: [2, 1], count: 1, total: 900, breakpoint: 720, spacing: 18) == nil)
    }

    @Test func theArcGoesFromLeftToRightOverTheTop() {
        let c = CGPoint(x: 100, y: 100)
        func near(_ a: CGPoint, _ x: CGFloat, _ y: CGFloat) -> Bool { abs(a.x - x) < 0.001 && abs(a.y - y) < 0.001 }
        #expect(near(ArcMath.point(0, center: c, radius: 50), 50, 100))
        #expect(near(ArcMath.point(0.5, center: c, radius: 50), 100, 50))
        #expect(near(ArcMath.point(1, center: c, radius: 50), 150, 100))
        #expect(near(ArcMath.point(3, center: c, radius: 50), 150, 100))  // never past the end
    }
}
