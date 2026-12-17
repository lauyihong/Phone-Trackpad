import AppKit

// Synthetic window metadata only. Never open, hide or send input to an app.
@main
enum SkydiveTests {
    static func main() {
        func window(_ pid: Int, width: Int = 300, alpha: Double = 1) -> [String: Any] {
            [kCGWindowOwnerPID as String: NSNumber(value: pid),
             kCGWindowAlpha as String: NSNumber(value: alpha),
             kCGWindowBounds as String: ["Width": NSNumber(value: width), "Height": NSNumber(value: 40)]]
        }
        func check(_ windows: [[String: Any]], _ expected: Bool, _ name: String) {
            precondition(SkydivePanel.hasWindow(windows, pid: 42) == expected)
            print("PASS", name)
        }
        check([], false, "no windows")
        check([window(43)], false, "unrelated process")
        check([window(42, width: 0)], false, "empty bounds")
        check([window(42, alpha: 0)], false, "transparent window")
        check([[:], window(43), window(42)], true, "visible Skydive window")
    }
}
