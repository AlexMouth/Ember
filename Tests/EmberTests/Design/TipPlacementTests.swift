import CoreGraphics
import Foundation
import Testing

@testable import Ember

@Suite struct TipPlacementTests {
    let area = CGSize(width: 400, height: 220), tip = CGSize(width: 130, height: 60)

    @Test func sitsRightOfThePointer() {
        #expect(TipPlacement.origin(pointer: CGPoint(x: 100, y: 110), tip: tip, in: area) == CGPoint(x: 114, y: 80))
    }

    @Test func flipsNearTheRightEdge() {
        #expect(TipPlacement.origin(pointer: CGPoint(x: 380, y: 110), tip: tip, in: area) == CGPoint(x: 236, y: 80))
    }

    @Test func neverLeavesTheChart() {
        for x in stride(from: 0.0, through: 400, by: 20) {
            for y in stride(from: 0.0, through: 220, by: 20) {
                let o = TipPlacement.origin(pointer: CGPoint(x: x, y: y), tip: tip, in: area)
                #expect(o.x >= 0 && o.x + tip.width <= area.width && o.y >= 0 && o.y + tip.height <= area.height)
            }
        }
        // Wider than the chart: starts at the left edge.
        #expect(TipPlacement.origin(pointer: CGPoint(x: 50, y: 0), tip: tip, in: CGSize(width: 90, height: 40)) == .zero)
    }

    @Test func staysAtTheTopWhenMotionIsReduced() {
        #expect(TipPlacement.origin(pointer: CGPoint(x: 100, y: 200), tip: tip, in: area, followsY: false).y == 0)
    }
}
