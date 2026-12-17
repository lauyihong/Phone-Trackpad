import AppKit

/// Turns messages into mouse events. Needs the Accessibility permission.
final class Pointer {
    private var position = CGPoint.zero
    private var leftIsDown = false
    private var lastClick: (time: TimeInterval, point: CGPoint, count: Int64) = (0, .zero, 0)
    private var scrollRemainder = CGPoint.zero

    func handle(_ m: Message) {
        let x = CGFloat(m.x), y = CGFloat(m.y)
        switch m.kind {
        case .move: move(x, y)
        case .scroll: scroll(x, y)
        case .click:
            release()
            let n = nextClickCount()
            post(.leftMouseDown, .left, n)
            post(.leftMouseUp, .left, n)
        case .rightClick:
            post(.rightMouseDown, .right)
            post(.rightMouseUp, .right)
        case .leftDown:
            guard !leftIsDown else { return }
            leftIsDown = true
            post(.leftMouseDown, .left)
        case .leftUp: release()
        }
        MainActor.assumeIsolated { PointerMarker.shared.show() }
    }

    /// Also called on disconnect, so a button can never stay stuck down.
    func release() {
        guard leftIsDown else { return }
        leftIsDown = false
        post(.leftMouseUp, .left)
    }

    private func sync() {
        guard let actual = CGEvent(source: nil)?.location else { return }
        // Keep our sub-pixel position unless something else moved the pointer.
        if hypot(actual.x - position.x, actual.y - position.y) > 2 { position = actual }
    }

    private func move(_ dx: CGFloat, _ dy: CGFloat) {
        sync()
        let target = clamp(CGPoint(x: position.x + dx, y: position.y + dy))
        let event = CGEvent(mouseEventSource: nil, mouseType: leftIsDown ? .leftMouseDragged : .mouseMoved,
                            mouseCursorPosition: target, mouseButton: .left)
        event?.setIntegerValueField(.mouseEventDeltaX, value: Int64(dx.rounded()))
        event?.setIntegerValueField(.mouseEventDeltaY, value: Int64(dy.rounded()))
        event?.post(tap: .cghidEventTap)
        position = target
    }

    private func clamp(_ p: CGPoint) -> CGPoint {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &count)
        let frames = ids.prefix(Int(count)).map { CGDisplayBounds($0) }
        if frames.contains(where: { $0.contains(p) }) { return p }
        guard let f = frames.first(where: { $0.contains(position) }) ?? frames.first else { return p }
        return CGPoint(x: min(max(p.x, f.minX), f.maxX - 1), y: min(max(p.y, f.minY), f.maxY - 1))
    }

    private func scroll(_ dx: CGFloat, _ dy: CGFloat) {
        scrollRemainder.x += dx
        scrollRemainder.y += dy
        let x = scrollRemainder.x.rounded(.towardZero), y = scrollRemainder.y.rounded(.towardZero)
        guard x != 0 || y != 0 else { return }
        scrollRemainder.x -= x
        scrollRemainder.y -= y
        // Positive values move content with the fingers (natural scrolling).
        CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                wheel1: Int32(y), wheel2: Int32(x), wheel3: 0)?.post(tap: .cghidEventTap)
    }

    private func nextClickCount() -> Int64 {
        sync()
        let now = ProcessInfo.processInfo.systemUptime
        let repeated = now - lastClick.time < NSEvent.doubleClickInterval
            && hypot(position.x - lastClick.point.x, position.y - lastClick.point.y) < 5
        lastClick = (now, position, repeated ? lastClick.count + 1 : 1)
        return lastClick.count
    }

    private func post(_ type: CGEventType, _ button: CGMouseButton, _ clicks: Int64 = 1) {
        sync()
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: position, mouseButton: button)
        event?.setIntegerValueField(.mouseEventClickState, value: clicks)
        event?.post(tap: .cghidEventTap)
    }
}
