import AppKit
import NotchCore

/// Reads the banners of other apps as they come and moves them out of sight, so that the notch can show them instead.
/// macOS has no call for this; it goes through Accessibility. The banner itself stays alive beside the screen, so it
/// still ends up in Notification Center. Nothing is kept or sent.
final class NoticeWatch: @unchecked Sendable {
    struct Banner { var app: String, title: String, text: String, element: AXUIElement }
    /// Says whether the notch really shows it.
    var heard: @MainActor (Banner) -> Bool = { _ in false }
    private let lock = NSLock()
    private var wanted = false, begun = false
    /// Whether banners are taken over at this moment. If not, macOS shows them as ever.
    var on: Bool {
        get { lock.lock(); defer { lock.unlock() }; return wanted }
        set {
            lock.lock(); wanted = newValue
            let first = newValue && !begun
            if first { begun = true }
            lock.unlock()
            if first { begin() }
        }
    }
    private static let owner = "com.apple.notificationcenterui"

    private func begin() {
        let t = Thread { [self] in
            // Notification Center can be started anew, and then has to be watched anew.
            while true {
                guard AXIsProcessTrusted(), let a = NSRunningApplication.runningApplications(withBundleIdentifier: Self.owner).first else { Thread.sleep(forTimeInterval: 5); continue }
                let pid = a.processIdentifier, app = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(app, 0.5)
                var o: AXObserver?
                guard AXObserverCreate(pid, { _, _, _, me in Unmanaged<NoticeWatch>.fromOpaque(me!).takeUnretainedValue().came = true }, &o) == .success, let o,
                      AXObserverAddNotification(o, app, kAXWindowCreatedNotification as CFString, Unmanaged.passUnretained(self).toOpaque()) == .success else { Thread.sleep(forTimeInterval: 5); continue }
                CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(o), .defaultMode)
                Diary.shared.note("watching for notifications")
                while kill(pid, 0) == 0 {
                    // Costs nothing until a window opens.
                    CFRunLoopRunInMode(.defaultMode, 30, true)
                    if came { came = false; if on { follow(app) } }
                }
            }
        }
        t.name = "notices"
        t.qualityOfService = .userInteractive
        t.start()
    }
    private var came = false

    private static func value(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
    private static func word(_ e: AXUIElement, _ k: String) -> String { value(e, k) as? String ?? "" }
    private static func kids(_ e: AXUIElement) -> [AXUIElement] { value(e, "AXChildren") as? [AXUIElement] ?? [] }
    private static func place(_ w: AXUIElement, _ p: CGPoint) { var p = p; if let v = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(w, "AXPosition" as CFString, v) } }

    private static func left(_ w: AXUIElement) -> CGFloat {
        var p = CGPoint.zero
        if let v = value(w, "AXPosition"), CFGetTypeID(v) == AXValueGetTypeID() { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
        return p.x
    }
    /// The banners in the window. Nil when it is Notification Center itself, or holds something that waits for an answer.
    private static func banners(_ w: AXUIElement) -> [AXUIElement]? {
        var out: [AXUIElement] = [], hands = false
        func walk(_ e: AXUIElement, _ depth: Int) {
            guard depth < 9, !hands else { return }
            let s = word(e, "AXSubrole")
            if s == "AXNotificationListItems" || s.hasPrefix("AXNotificationCenterAlert") || word(e, "AXIdentifier") == "widget-editor-button" { hands = true; return }
            if s.hasPrefix("AXNotificationCenterBanner") { out.append(e); return }
            kids(e).forEach { walk($0, depth + 1) }
        }
        walk(w, 0)
        return hands ? nil : out
    }
    /// Stays with the window until it is gone. macOS' banner goes out of sight only once its words are read, and comes
    /// back at once if the notch does not say that it shows them.
    private func follow(_ app: AXUIElement) {
        var seen: Set<String> = [], away = false, failed = false, asked: Date?
        let home = CGPoint.zero, far = CGPoint(x: (NSScreen.screens.map(\.frame.maxX).max() ?? 2000) + 300, y: 0), since = Date()
        setShown(0)
        var told = 0
        defer { lock.lock(); held = nil; lock.unlock() }
        while let w = (Self.value(app, "AXWindows") as? [AXUIElement])?.first(where: { Self.word($0, "AXSubrole") == "AXSystemDialog" }) ?? (Date().timeIntervalSince(since) < 0.6 ? app : nil) {
            // The window can be a moment later than its announcement.
            guard w != app else { Thread.sleep(forTimeInterval: 0.02); continue }
            var new: [(String, Banner)] = [], clear = true
            let b = on && !failed ? Self.banners(w) : nil
            for e in b ?? [] {
                var t = ["title": "", "subtitle": "", "body": ""]
                if pretend != .unreadable { for k in Self.kids(e) { let i = Self.word(k, "AXIdentifier"); if t[i] != nil { t[i] = Self.word(k, "AXValue") } } }
                // Something nobody can read here is left for macOS to show.
                if (t["title"]! + t["body"]!).isEmpty { clear = false; continue }
                let key = Self.word(e, "AXIdentifier") + "|" + t["title"]! + "|" + t["subtitle"]! + "|" + t["body"]!
                if !seen.contains(key) { new.append((key, Banner(app: noticeApp(Self.word(e, "AXDescription"), title: t["title"]!), title: t["title"]!, text: [t["subtitle"]!, t["body"]!].filter { !$0.isEmpty }.joined(separator: " · "), element: e))) }
            }
            if let b, !b.isEmpty, clear {
                // macOS puts the window back when a second banner comes, so this looks every time.
                if !away || Self.left(w) < far.x - 1 {
                    Self.place(w, far)
                    away = true
                    lock.lock(); held = w; lock.unlock()
                }
                for (key, n) in new {
                    seen.insert(key)
                    told += 1
                    asked = Date()
                    DispatchQueue.main.async { if self.pretend != .deaf, self.heard(n) { self.setShown(self.shown + 1) } }
                }
                if let a = asked {
                    if shown >= told { asked = nil; lock.lock(); misses = 0; lock.unlock() }
                    else if Date().timeIntervalSince(a) > 0.7 { failed = true; miss("the notch did not show a message") }
                }
            } else if let b, !b.isEmpty, Date().timeIntervalSince(since) > 1, !failed { failed = true; miss("a banner could not be read") }
            if away, failed || b == nil || !clear { Self.place(w, home); away = false; lock.lock(); held = nil; lock.unlock() }
            Thread.sleep(forTimeInterval: away || seen.isEmpty ? 0.03 : 0.15)
        }
    }
    // MARK: When it does not work

    enum Pretend { case nothing, unreadable, deaf }
    /// For the trial: breaks one part, as a new macOS might.
    var pretend = Pretend.nothing
    private var held: AXUIElement?, count = 0, misses = 0
    private var shown: Int { lock.lock(); defer { lock.unlock() }; return count }
    private func setShown(_ n: Int) { lock.lock(); count = n; lock.unlock() }
    /// Three in a row, and macOS shows its banners itself until the app starts again.
    var gaveUp: Bool { lock.lock(); defer { lock.unlock() }; return misses >= 3 }
    func again() { lock.lock(); misses = 0; lock.unlock() }
    private func miss(_ why: String) {
        lock.lock(); misses += 1; let n = misses; lock.unlock()
        Diary.shared.note("\(why), so macOS shows it (\(n))")
    }
    /// Before the app ends, what is out of sight comes back.
    func letGo() {
        on = false
        lock.lock(); let w = held; held = nil; lock.unlock()
        if let w { Self.place(w, .zero) }
    }
    /// The same as a click on the banner.
    static func press(_ b: Banner) -> Bool { AXUIElementPerformAction(b.element, "AXPress" as CFString) == .success }
}

/// Lies over the message below the notch and takes the click. The large window lets all clicks through while it is closed.
final class NoticeButton: NSPanel {
    var click: () -> Void = {}
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        // Wholly clear windows do not get clicks.
        (isOpaque, backgroundColor, hasShadow, isReleasedWhenClosed) = (false, NSColor.black.withAlphaComponent(0.01), false, false)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 4)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        contentView = Pad()
    }
    override var canBecomeKey: Bool { false }
    private final class Pad: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseUp(with e: NSEvent) { (window as? NoticeButton)?.click() }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    }
}
