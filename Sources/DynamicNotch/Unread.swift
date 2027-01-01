import AppKit

/// How many messages wait in an app: the number on its icon in the Dock. Without one, what came since it was last in front.
@MainActor final class Unread {
    private var came: [String: Int] = [:]
    /// What the Dock says, or what a test says it does.
    var badge: (String) -> Int? = Unread.dock

    func arrived(_ app: String) -> Int { came[app, default: 0] += 1; return count(app) }
    func count(_ app: String) -> Int { badge(app) ?? came[app] ?? 1 }
    func opened(_ app: String) { came[app] = nil }

    /// Needs Accessibility. The Dock answers within a few milliseconds, and is not waited for longer.
    static func dock(_ app: String) -> Int? {
        guard AXIsProcessTrusted(), let p = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier else { return nil }
        func value(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
        let d = AXUIElementCreateApplication(p)
        AXUIElementSetMessagingTimeout(d, 0.1)
        for list in value(d, "AXChildren") as? [AXUIElement] ?? [] {
            for i in value(list, "AXChildren") as? [AXUIElement] ?? [] where value(i, "AXTitle") as? String == app {
                // Some apps show only a dot.
                if let s = value(i, "AXStatusLabel") as? String, let n = Int(s.filter(\.isNumber)), n > 0 { return n }
            }
        }
        return nil
    }
}
