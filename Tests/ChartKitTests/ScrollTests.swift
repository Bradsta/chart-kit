import CoreGraphics
import Testing
@testable import ChartKit

@Suite struct ScrollTests {
    private func trackpad(_ dx: Double, _ dy: Double, began: Bool = false, momentum: Bool = false, inverted: Bool = true) -> ScrollInterpreter.Input {
        .init(dx: dx, dy: dy, isPrecise: true, isInverted: inverted, began: began, isMomentum: momentum)
    }

    @Test func swipeKeepsTheDirectionItStartedIn() {
        var s = ScrollInterpreter()
        #expect(s.movement(for: trackpad(10, 1, began: true)) == CGPoint(x: 10, y: 0))
        #expect(s.movement(for: trackpad(2, 9)) == CGPoint(x: 2, y: 0))
        #expect(s.movement(for: trackpad(1, -9, began: true)) == CGPoint(x: 0, y: -9))
    }

    @Test func momentumScrollsButDoesNotZoom() {
        var s = ScrollInterpreter()
        _ = s.movement(for: trackpad(10, 0, began: true))
        #expect(s.movement(for: trackpad(8, 0, momentum: true)) == CGPoint(x: 8, y: 0))
        _ = s.movement(for: trackpad(0, 10, began: true))
        #expect(s.movement(for: trackpad(0, 8, momentum: true)) == nil)
    }

    @Test func upZoomsInWithEitherScrollDirectionSetting() {
        var s = ScrollInterpreter()
        // The same physical movement reports opposite signs depending on the setting.
        let natural = s.movement(for: .init(dx: 0, dy: -1, isPrecise: false, isInverted: true))
        let classic = s.movement(for: .init(dx: 0, dy: 1, isPrecise: false, isInverted: false))
        #expect(natural == classic)
        #expect((natural?.y ?? 0) < 0)
    }
}
