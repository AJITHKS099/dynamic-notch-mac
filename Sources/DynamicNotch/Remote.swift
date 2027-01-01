import AppKit
import NotchCore

/// Play, next and previous for a player that macOS does not name. macOS hands every media command to the app that made
/// the last sound, even if that was a message. So this uses what the player itself offers: Apple's scripting for
/// Music and Spotify, and the buttons on the page for players on the web, which needs Accessibility.
enum Remote {
    static func press(_ c: PlayerCommand, in bundle: String, done: @escaping @MainActor (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = ["com.apple.Music", "com.spotify.client"].contains(bundle) ? script(c, bundle) : page(c, NSRunningApplication.runningApplications(withBundleIdentifier: bundle).map(\.processIdentifier))
            DispatchQueue.main.async { done(ok) }
        }
    }
    private static func script(_ c: PlayerCommand, _ bundle: String) -> Bool {
        let p = Process()
        (p.executableURL, p.arguments) = (URL(fileURLWithPath: "/usr/bin/osascript"), ["-e", "tell application id \"\(bundle)\" to \(c == .play ? "playpause" : c == .next ? "next track" : "previous track")"])
        (p.standardOutput, p.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice)
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
    private static func value(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }

    /// Not on the main thread: a page can be large.
    static func page(_ c: PlayerCommand, _ pids: [pid_t]) -> Bool {
        for pid in pids {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.5)
            // Chrome and its relatives describe their pages only when asked to.
            AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            for last in [false, true] {
                // A window on another desktop is often missing from the list, but still is the main one.
                var tops = value(app, "AXWindows") as? [AXUIElement] ?? []
                for k in ["AXMainWindow", "AXFocusedWindow"] { if let w = value(app, k), CFGetTypeID(w) == AXUIElementGetTypeID(), !tops.contains(w as! AXUIElement) { tops.append(w as! AXUIElement) } }
                if let b = find(c, tops) { return AXUIElementPerformAction(b, "AXPress" as CFString) == .success }
                if !last { Thread.sleep(forTimeInterval: 0.4) }
            }
        }
        return false
    }
    private static func find(_ c: PlayerCommand, _ tops: [AXUIElement]) -> AXUIElement? {
        var best: (AXUIElement, Int)?, left = 6000
        let end = Date().addingTimeInterval(2)
        func walk(_ e: AXUIElement, _ inPage: Bool, _ depth: Int) {
            guard depth < 60, left > 0, best?.1 != 2, Date() < end else { return }
            left -= 1
            let role = value(e, "AXRole") as? String ?? ""
            if inPage, role == "AXButton" || role == "AXLink" {
                for k in ["AXDescription", "AXTitle"] { if let l = value(e, k) as? String, let r = c.fits(l), r > best?.1 ?? 0 { best = (e, r) } }
                return
            }
            for k in value(e, "AXChildren") as? [AXUIElement] ?? [] { walk(k, inPage || role == "AXWebArea", depth + 1) }
        }
        tops.forEach { walk($0, false, 0) }
        return best?.0
    }
}
