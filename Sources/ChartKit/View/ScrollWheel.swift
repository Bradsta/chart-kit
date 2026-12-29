import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Two-finger trackpad swipes and mouse-wheel scrolling on iPad (iPadOS 18 or later) and Mac.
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
        #elseif canImport(AppKit)
        content.background(ScrollWheelMonitor(onScroll: onScroll))
        #else
        content
        #endif
    }
}

/// Turns Mac scroll events into chart movement: sideways scrolls, up and down zooms.
/// A trackpad swipe keeps the direction it started in, so scrolling doesn't zoom by accident.
struct ScrollInterpreter {
    struct Input {
        var dx: Double
        var dy: Double
        /// Trackpads and Magic Mouse send points; a mouse wheel sends notches.
        var isPrecise: Bool
        /// "Natural scrolling" is on.
        var isInverted: Bool
        /// The first event of a swipe.
        var began = false
        /// Sent by the system after the fingers lift.
        var isMomentum = false
    }

    private enum Axis { case horizontal, vertical }
    private var axis: Axis?

    /// Points to move sideways, and points of zoom (negative zooms in). Nil when there's nothing to do.
    mutating func movement(for input: Input) -> CGPoint? {
        if input.began { axis = nil }
        guard input.dx != 0 || input.dy != 0 else { return nil }
        let unit = input.isPrecise ? 1.0 : 12.0
        let direction: Axis = abs(input.dx) > abs(input.dy) ? .horizontal : .vertical
        let current: Axis
        if input.isPrecise {
            current = axis ?? direction
            axis = current
        } else {
            current = direction
        }
        switch current {
        case .horizontal:
            return input.dx == 0 ? nil : CGPoint(x: input.dx * unit, y: 0)
        case .vertical:
            // Zoom stops with the fingers. Up always zooms in, whatever the scrolling direction setting.
            guard !input.isMomentum, input.dy != 0 else { return nil }
            return CGPoint(x: 0, y: (input.isInverted ? input.dy : -input.dy) * unit)
        }
    }
}

#if canImport(AppKit) && !canImport(UIKit)
/// Watches for scroll events over the chart. It never takes clicks, so SwiftUI's gestures keep working.
struct ScrollWheelMonitor: NSViewRepresentable {
    let onScroll: (CGPoint, CGPoint) -> Void

    func makeNSView(context: Context) -> MonitorView { MonitorView() }
    func updateNSView(_ view: MonitorView, context: Context) { view.onScroll = onScroll }
    static func dismantleNSView(_ view: MonitorView, coordinator: ()) { view.stop() }

    final class MonitorView: NSView {
        var onScroll: ((CGPoint, CGPoint) -> Void)?
        private var monitor: Any?
        private var interpreter = ScrollInterpreter()

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) ?? false } ? nil : event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        /// Returns whether the event was over the chart and used.
        private func handle(_ event: NSEvent) -> Bool {
            guard let window, event.window === window, window.attachedSheet == nil else { return false }
            let location = convert(event.locationInWindow, from: nil)
            guard bounds.contains(location) else { return false }
            // A list shown on top of the chart keeps its own scrolling.
            if let content = window.contentView,
               let hit = content.hitTest(content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow),
               let list = hit as? NSScrollView ?? hit.enclosingScrollView, !isDescendant(of: list) { return false }
            let input = ScrollInterpreter.Input(
                dx: event.scrollingDeltaX, dy: event.scrollingDeltaY,
                isPrecise: event.hasPreciseScrollingDeltas, isInverted: event.isDirectionInvertedFromDevice,
                began: event.phase == .began || event.phase == .mayBegin, isMomentum: !event.momentumPhase.isEmpty)
            if let movement = interpreter.movement(for: input) { onScroll?(movement, location) }
            return true
        }
    }
}
#endif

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
