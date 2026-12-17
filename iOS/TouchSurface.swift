import SwiftUI
import UIKit

/// One finger moves, two scroll. Tap = click, two-finger tap = right click, tap then hold-and-move = drag.
final class TouchSurfaceView: UIView {
    var send: (Message) -> Void = { _ in }
    var onTouch: (Bool) -> Void = { _ in }
    var speed: CGFloat = 1.5

    private enum Mode { case undecided, move, scroll, drag }
    private var mode = Mode.undecided
    private var active = Set<UITouch>()
    private var maxTouches = 0
    private var travel: CGFloat = 0
    private var began: TimeInterval = 0
    private var lastTime: TimeInterval = 0
    private var lastTap: TimeInterval = 0
    private var dragArmed = false
    private var velocity = CGPoint.zero
    private var link: CADisplayLink?
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    private let slop: CGFloat = 4
    private let tapTravel: CGFloat = 10
    private let tapTime: TimeInterval = 0.25

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        isAccessibilityElement = true
        accessibilityLabel = "Trackpad"
        accessibilityTraits = .allowsDirectInteraction
    }

    required init?(coder: NSCoder) { fatalError() }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { stopInertia() }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        stopInertia()
        let now = event?.timestamp ?? 0
        if active.isEmpty {
            mode = .undecided
            maxTouches = 0
            travel = 0
            began = now
            velocity = .zero
            dragArmed = now - lastTap < 0.3
            onTouch(true)
            haptic.prepare()
        }
        active.formUnion(touches)
        maxTouches = max(maxTouches, active.count)
        if active.count >= 2, mode != .drag { mode = .scroll }
        lastTime = now
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        let moved = touches.intersection(active)
        guard !moved.isEmpty else { return }
        var dx: CGFloat = 0, dy: CGFloat = 0
        for t in moved {
            let a = t.previousLocation(in: self), b = t.location(in: self)
            dx += b.x - a.x
            dy += b.y - a.y
        }
        dx /= CGFloat(active.count)
        dy /= CGFloat(active.count)
        travel += hypot(dx, dy)
        guard travel > slop else { return }

        let now = event?.timestamp ?? lastTime
        let dt = max(now - lastTime, 1.0 / 240)
        lastTime = now

        if mode == .undecided {
            mode = dragArmed ? .drag : .move
            if mode == .drag { send(Message(.leftDown)); haptic.impactOccurred() }
        }
        switch mode {
        case .move, .drag:
            let gain = speed * (0.7 + min(hypot(dx, dy) / CGFloat(dt) / 700, 2))
            send(Message(.move, dx * gain, dy * gain))
        case .scroll:
            guard active.count == 2 else { return } // a lifting finger must not jerk the page
            let k: CGFloat = 1.6
            send(Message(.scroll, dx * k, dy * k))
            velocity.x = velocity.x * 0.6 + dx * k / CGFloat(dt) * 0.4
            velocity.y = velocity.y * 0.6 + dy * k / CGFloat(dt) * 0.4
        case .undecided: break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { finish(touches, event, cancelled: false) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { finish(touches, event, cancelled: true) }

    private func finish(_ touches: Set<UITouch>, _ event: UIEvent?, cancelled: Bool) {
        active.subtract(touches)
        guard active.isEmpty else { return }
        onTouch(false)
        let now = event?.timestamp ?? 0
        if mode == .drag { return send(Message(.leftUp)) }
        guard !cancelled else { return }
        if now - began < tapTime, travel < tapTravel, mode != .move {
            if maxTouches == 1 { send(Message(.click)); lastTap = now; haptic.impactOccurred() }
            if maxTouches == 2 { send(Message(.rightClick)); haptic.impactOccurred() }
        } else if mode == .scroll, now - lastTime < 0.08, hypot(velocity.x, velocity.y) > 120 {
            let l = CADisplayLink(target: self, selector: #selector(coast))
            l.add(to: .main, forMode: .common)
            link = l
        }
    }

    @objc private func coast(_ l: CADisplayLink) {
        let dt = CGFloat(l.targetTimestamp - l.timestamp)
        send(Message(.scroll, velocity.x * dt, velocity.y * dt))
        let decay = pow(0.05, dt) // keeps 5 % of the speed after one second
        velocity.x *= decay
        velocity.y *= decay
        if hypot(velocity.x, velocity.y) < 20 { stopInertia() }
    }

    private func stopInertia() { link?.invalidate(); link = nil }
}

struct TouchSurface: UIViewRepresentable {
    let speed: CGFloat
    @Binding var touching: Bool
    let send: (Message) -> Void

    func makeUIView(context: Context) -> TouchSurfaceView { TouchSurfaceView() }
    func updateUIView(_ v: TouchSurfaceView, context: Context) {
        v.speed = speed
        v.send = send
        v.onTouch = { touching = $0 }
    }
}
