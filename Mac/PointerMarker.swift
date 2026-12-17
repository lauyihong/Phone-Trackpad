import AppKit

/// A ring around the real system pointer while the phone is in use, for when the system cursor is not drawn.
/// It only reads the position macOS reports: it never moves the pointer, takes clicks or keeps a position of its own.
@MainActor
final class PointerMarker {
    static let shared = PointerMarker()
    static let visibleFor: TimeInterval = 2
    let panel: NSPanel
    private var timer: Timer?
    private var lastUse: TimeInterval = 0

    private init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 36, height: 36),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = Ring()
    }

    func show() {
        lastUse = ProcessInfo.processInfo.systemUptime
        guard timer == nil else { return }
        follow()
        panel.orderFrontRegardless()
        let t = Timer(timeInterval: 1.0 / 120, repeats: true) { _ in
            MainActor.assumeIsolated { PointerMarker.shared.follow() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func follow() {
        if ProcessInfo.processInfo.systemUptime - lastUse > Self.visibleFor {
            timer?.invalidate()
            timer = nil
            panel.orderOut(nil)
            return
        }
        let p = NSEvent.mouseLocation, half = panel.frame.width / 2
        panel.setFrameOrigin(NSPoint(x: p.x - half, y: p.y - half))
    }

    /// Black on white, so it shows on any background. The dot marks the exact click position.
    private final class Ring: NSView {
        override func draw(_ dirtyRect: NSRect) {
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 4, dy: 4))
            NSColor.white.setStroke(); ring.lineWidth = 6; ring.stroke()
            NSColor.black.setStroke(); ring.lineWidth = 3; ring.stroke()
            let c = NSPoint(x: bounds.midX, y: bounds.midY)
            func dot(_ r: CGFloat) { NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)).fill() }
            NSColor.white.setFill(); dot(3.5)
            NSColor.black.setFill(); dot(2)
        }
    }
}
