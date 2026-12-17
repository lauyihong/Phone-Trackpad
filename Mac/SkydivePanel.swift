import AppKit

/// Address the running Skydive app directly. Never send a global keystroke.
enum SkydivePanel {
    private static let bundleID = "com.openai.sky.dive"

    // Consult only on-screen window metadata, never titles or screen contents.
    static func hasWindow(_ windows: [[String: Any]], pid: pid_t) -> Bool {
        windows.contains { window in
            guard window[kCGWindowOwnerPID as String] as? pid_t == pid,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let width = bounds["Width"] as? Double,
                  let height = bounds["Height"] as? Double else { return false }
            return width > 0 && height > 0 && (window[kCGWindowAlpha as String] as? Double ?? 1) > 0
        }
    }

    @MainActor static func toggle() {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
              let url = app.bundleURL else { return }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        if !app.isHidden, let windows = windows as? [[String: Any]],
           hasWindow(windows, pid: app.processIdentifier) {
            app.hide()
        } else {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }
}
