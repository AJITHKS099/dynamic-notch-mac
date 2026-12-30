import AppKit
import NotchCore

/// What went on lately, for "Copy details" in Settings. Kept in memory only.
final class Diary: @unchecked Sendable {
    static let shared = Diary()
    private let lock = NSLock()
    private var lines: [String] = []
    func note(_ s: String) {
        lock.lock(); defer { lock.unlock() }
        let t = Date().formatted(.dateTime.hour().minute().second())
        lines.append("\(t) \(s)")
        if lines.count > 60 { lines.removeFirst() }
        if CommandLine.arguments.contains("--loud") { print(s); fflush(stdout) }
    }
    var text: String { lock.lock(); defer { lock.unlock() }; return lines.joined(separator: "\n") }
}

/// Sees volume and brightness keys before macOS does. A key taken here never reaches macOS, so its own display
/// does not appear. Of all other keys it only looks at the ones that change desktops and at Control-Option-M.
final class KeyTap: @unchecked Sendable {
    static let shared = KeyTap()
    enum Sign { case swipe(Swipe), shortcut }
    var onKey: @MainActor (MediaKey, Bool) -> Void = { _, _ in }
    var onSign: @MainActor (Sign) -> Void = { _ in }
    var onMuteAll: @MainActor () -> Void = {}
    /// Whether the app can do what the key asks for. If not, macOS gets the key.
    var takes: (MediaKey) -> Bool = { _ in false }
    private var tap: CFMachPort?
    private var taken: Set<MediaKey> = []
    private(set) var running = false

    static func allowed(ask: Bool) -> Bool {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": ask] as CFDictionary)
    }

    func start() -> Bool {
        guard tap == nil else { return true }
        let mask: CGEventMask = 1 << 10 | 1 << 14 | 1 << 29 | 1 << 30
        let made = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, me in
            Unmanaged<KeyTap>.fromOpaque(me!).takeUnretainedValue().see(type.rawValue, event) ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let t = made else { return false }
        tap = t
        running = true
        // Its own thread, so that a busy moment in the app never holds up a key.
        let th = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes)
            CGEvent.tapEnable(tap: t, enable: true)
            CFRunLoopRun()
        }
        th.qualityOfService = .userInteractive
        th.name = "keys"
        th.start()
        Diary.shared.note("key tap on")
        return true
    }

    /// True to keep the event from everyone else.
    private func see(_ type: UInt32, _ e: CGEvent) -> Bool {
        switch type {
        case 14:
            guard let n = NSEvent(cgEvent: e), n.subtype.rawValue == 8, let (which, down) = MediaKey.decode(data1: n.data1) else { return false }
            return key(which, down, n.modifierFlags)
        case 10:
            let code = Int(e.getIntegerValueField(.keyboardEventKeycode))
            let f = NSEvent.ModifierFlags(rawValue: UInt(e.flags.rawValue))
            if let k = MediaKey.decode(keyCode: code) { return key(k, true, f) }
            if Swipe.isShortcut(keyCode: code, control: f.contains(.control), others: !f.isDisjoint(with: [.command, .option, .shift])) { sign(.shortcut) }
            if code == 46, f.contains([.control, .option]), f.isDisjoint(with: [.command, .shift]) {
                DispatchQueue.main.async { self.onMuteAll() }
                return true
            }
            return false
        case 29, 30:
            let v = { (n: UInt32) in e.getIntegerValueField(CGEventField(rawValue: n)!) }
            if let s = Swipe.decode(hidType: v(110), motion: v(123), phase: v(132)) { sign(.swipe(s)) }
            return false
        default:
            // macOS switches a tap off when it was slow once.
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            Diary.shared.note("key tap was off (\(type)), on again")
            return false
        }
    }
    private func key(_ k: MediaKey, _ down: Bool, _ f: NSEvent.ModifierFlags) -> Bool {
        // Option alone opens the matching page of System Settings, which is macOS' business.
        if down { if !f.contains([.option]) || f.contains(.shift), takes(k) { taken.insert(k) } else { taken.remove(k) } }
        guard taken.contains(k) else { return false }
        if down {
            let fine = f.contains([.option, .shift])
            DispatchQueue.main.async { self.onKey(k, fine) }
        }
        return true
    }
    private func sign(_ s: Sign) { DispatchQueue.main.async { self.onSign(s) } }
}
