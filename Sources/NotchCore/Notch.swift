import CoreGraphics
import Foundation

/// Where the camera notch is, and how large the island is in each state. All in points.
public struct NotchPlace: Equatable {
    public var screen: CGRect
    public var notch: CGSize
    public var real: Bool

    /// `left` and `right` are the free areas beside the notch, as macOS gives them.
    public init(screen: CGRect, topInset: CGFloat, left: CGRect?, right: CGRect?) {
        self.screen = screen
        if topInset > 0, let l = left, let r = right, r.minX > l.maxX {
            notch = CGSize(width: r.minX - l.maxX, height: topInset)
            real = true
        } else {
            // A screen without a notch gets a stand-in of the usual size.
            notch = CGSize(width: 185, height: 32)
            real = false
        }
    }
    public var notchRect: CGRect {
        CGRect(x: screen.midX - notch.width / 2, y: screen.maxY - notch.height, width: notch.width, height: notch.height)
    }
    /// One side piece for the volume and brightness display, in proportion to the notch.
    public var wing: CGFloat { (notch.width * 0.41).rounded().clamped(70, 90) }
    /// Resting: a hair smaller than the notch, so that nothing peeks out around it.
    public var idle: CGSize { CGSize(width: notch.width - 4, height: notch.height - 1) }
    /// Black pieces of this width stay beside the notch.
    public func resting(left: CGFloat, right: CGFloat) -> CGSize { left + right > 0 ? CGSize(width: notch.width + left + right, height: notch.height) : idle }
    public var wide: CGSize { CGSize(width: notch.width + wing * 2, height: notch.height) }
}

public extension Comparable {
    func clamped(_ a: Self, _ b: Self) -> Self { min(max(self, a), b) }
}

public enum MediaKey: Int {
    case volumeUp = 0, volumeDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7
    /// Keyboards send one pair or the other.
    case play = 16, next = 17, previous = 18, fast = 19, rewind = 20
    public var isSkip: Bool { rawValue >= 17 }
    public var isForward: Bool { self == .next || self == .fast }
    public var isVolume: Bool { self == .volumeUp || self == .volumeDown || self == .mute }

    /// The key inside the data of a system event, and whether it goes down.
    public static func decode(data1: Int) -> (key: MediaKey, down: Bool)? {
        guard let k = MediaKey(rawValue: (data1 >> 16) & 0xFFFF) else { return nil }
        return (k, (data1 >> 8) & 0xFF == 0x0A)
    }
    /// Brightness keys can also arrive as ordinary keys.
    public static func decode(keyCode: Int) -> MediaKey? {
        [144: .brightnessUp, 145: .brightnessDown][keyCode]
    }
}

public enum PlayerCommand: Int {
    case play = 2, next = 4, previous = 5
    /// How well the words on a page's button fit: 2 for the player's own, 1 for one that only looks like it. Nil for others.
    public func fits(_ label: String) -> Int? {
        let l = label.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let words = self == .play ? ["play", "pause", "replay"] : self == .next ? ["next", "next video", "next track", "next song", "skip to next"] : ["previous", "previous video", "previous track", "previous song", "skip to previous"]
        // YouTube writes "Pause keyboard shortcut k" or "Pause (k)".
        if words.contains(where: { l.hasPrefix($0 + " keyboard shortcut") || l.hasPrefix($0 + " (") }) { return 2 }
        return words.contains(l) ? 1 : nil
    }
}

/// Things about the Mac whose changes the closed notch shows: a symbol on the left, how it stands on the right.
public struct Signals: Equatable {
    public enum Change: Equatable { case power(Bool), low(Double), saver(Bool), mic(Bool), wifi(Bool), link(Bool), bluetooth(Bool), airdrop(String) }
    /// Nil where it cannot be told.
    public var plugged: Bool?, battery: Double?, saver: Bool, micOff: Bool, wifi: Bool
    /// Whether Wi-Fi has a network, whether Bluetooth is on, and who may send by AirDrop.
    public var link: Bool?, bluetooth: Bool?, airdrop: String?
    public init(plugged: Bool?, battery: Double?, saver: Bool, micOff: Bool, wifi: Bool, link: Bool? = nil, bluetooth: Bool? = nil, airdrop: String? = nil) {
        (self.plugged, self.battery, self.saver, self.micOff, self.wifi) = (plugged, battery, saver, micOff, wifi)
        (self.link, self.bluetooth, self.airdrop) = (link, bluetooth, airdrop)
    }
    public func changes(to n: Signals) -> [Change] {
        var out: [Change] = []
        if wifi != n.wifi { out.append(.wifi(n.wifi)) }
        // Without Wi-Fi there is no network either, and that goes without saying.
        if n.wifi, let a = link, let b = n.link, a != b { out.append(.link(b)) }
        if let a = bluetooth, let b = n.bluetooth, a != b { out.append(.bluetooth(b)) }
        if let a = airdrop, let b = n.airdrop, a != b { out.append(.airdrop(b)) }
        if saver != n.saver { out.append(.saver(n.saver)) }
        if n.plugged == false, let a = battery, let b = n.battery, let at = [0.1, 0.2].first(where: { a > $0 && b <= $0 }) { out.append(.low(at)) }
        if let a = plugged, let b = n.plugged, a != b { out.append(.power(b)) }
        if micOff != n.micOff { out.append(.mic(!n.micOff)) }
        return out
    }
}

/// Whether an ordinary window lies behind a part of the screen. Slivers and helper windows do not count.
public func isCovered(_ part: CGRect, by windows: [CGRect]) -> Bool {
    windows.contains { w in
        guard w.width > 60, w.height > 60 else { return false }
        let x = w.intersection(part)
        return !x.isNull && x.width > 2 && x.height > 2
    }
}

/// Whether a grey picture shows text, icons or the like. Plain areas, soft shading, the edge of a window and a dividing line do not count.
public func hasContent(_ grey: [UInt8], width: Int) -> Bool {
    guard width > 1, grey.count >= width else { return false }
    // Only steps from left to right: the top edge of a window has none.
    let columns = (1..<width).filter { x in
        stride(from: x, to: grey.count, by: width).contains { abs(Int(grey[$0]) - Int(grey[$0 - 1])) > 20 }
    }
    return columns.count >= 6
}

/// The next level on a scale of 16 steps, or 64 with Option and Shift, like macOS itself.
public func step(_ level: Double, up: Bool, fine: Bool) -> Double {
    let n = fine ? 64.0 : 16.0
    let at = level * n
    let next = up ? (at + 0.01).rounded(.down) + 1 : (at - 0.01).rounded(.up) - 1
    return (next / n).clamped(0, 1)
}

/// What a trackpad gesture meant for the Dock says about changing desktops.
public enum Swipe: Equatable {
    case began, moved, ended
    /// `motion` 1 is sideways between desktops, 2 is up or down for Mission Control.
    public static func decode(hidType: Int64, motion: Int64, phase: Int64) -> Swipe? {
        guard hidType == 23, motion == 1 || motion == 2 else { return nil }
        switch phase {
        case 1: return .began
        case 2: return .moved
        case 4, 8: return .ended
        default: return nil
        }
    }
    /// Control with an arrow moves between desktops, and up or down opens Mission Control.
    public static func isShortcut(keyCode: Int, control: Bool, others: Bool) -> Bool {
        (control && !others && (123...126).contains(keyCode)) || keyCode == 160
    }
}

/// Hidden from the first sign of a swipe until the new desktop has settled.
public struct Vanish {
    public private(set) var until: Double?
    public init() {}
    public var hidden: Bool { until != nil }
    public mutating func sign(_ s: Swipe, now: Double) {
        switch s {
        // Fingers can rest in the middle of a swipe, so this waits long for the end.
        case .began, .moved: until = now + 2
        case .ended: until = now + 0.55
        }
    }
    public mutating func shortcut(now: Double) { until = max(until ?? 0, now + 0.8) }
    public mutating func arrived(now: Double) { until = now + 0.25 }
    /// True at the moment it may come back.
    public mutating func tick(now: Double) -> Bool {
        guard let u = until, now >= u else { return false }
        until = nil
        return true
    }
}

/// Decides when the mouse opens and closes the panel.
public struct Hover {
    public static let openAfter = 0.08, closeAfter = 0.2
    /// Over a fullscreen app the mouse often goes to the top only for the menu bar.
    public static let openAfterFull = 0.25
    private var since: Double?
    public init() {}
    public mutating func tick(open: Bool, inside: Bool, held: Bool, full: Bool = false, now: Double) -> Bool? {
        if open == inside || (open && held) {
            since = nil
            return nil
        }
        let t = since ?? now
        since = t
        guard now - t >= (open ? Self.closeAfter : full ? Self.openAfterFull : Self.openAfter) else { return nil }
        since = nil
        return !open
    }
}
