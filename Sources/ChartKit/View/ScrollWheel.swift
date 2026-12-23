import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Two-finger trackpad swipes and mouse-wheel scrolling on iPad (iPadOS 18 or later).
/// Touches on the screen are ignored, so this never competes with the drag gesture.
struct ScrollWheelModifier: ViewModifier {
    /// Movement since the last call, and the pointer position.
    let onScroll: (CGPoint, CGPoint) -> Void
    let onEnd: (CGPoint) -> Void

    func body(content: Content) -> some View {
        #if canImport(UIKit)
        if #available(iOS 18.0, *) {
            content.gesture(ScrollWheelGesture(onScroll: onScroll, onEnd: onEnd))
        } else {
            content
        }
        #else
        content
        #endif
    }
}

#if canImport(UIKit)
@available(iOS 18.0, *)
struct ScrollWheelGesture: UIGestureRecognizerRepresentable {
    let onScroll: (CGPoint, CGPoint) -> Void
    let onEnd: (CGPoint) -> Void

    final class Coordinator {
        var last = CGPoint.zero
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.allowedScrollTypesMask = .all
        recognizer.allowedTouchTypes = []
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let coordinator = context.coordinator
        switch recognizer.state {
        case .began:
            coordinator.last = .zero
        case .changed:
            let t = recognizer.translation(in: recognizer.view)
            let delta = CGPoint(x: t.x - coordinator.last.x, y: t.y - coordinator.last.y)
            coordinator.last = t
            onScroll(delta, context.converter.localLocation)
        case .ended:
            onEnd(recognizer.velocity(in: recognizer.view))
            coordinator.last = .zero
        default:
            coordinator.last = .zero
        }
    }
}
#endif
