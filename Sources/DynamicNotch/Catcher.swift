import AppKit
import NotchCore
import UniformTypeIdentifiers

/// Notices new screenshots, screen recordings and AirDrop arrivals, wherever macOS saves them.
/// Looking costs next to nothing: a folder is only listed when it has changed.
final class Catcher: @unchecked Sendable {
    private let queue = DispatchQueue(label: "catcher", qos: .utility)
    private var seen: [URL: (at: Date, names: Set<String>)] = [:]
    private var maybe: [URL: Date] = [:]
    @MainActor private var busy = false
    @MainActor var got: (URL) -> Void = { _ in }
    /// Folders macOS does not let the app see.
    @MainActor private(set) var denied: [URL] = []

    /// Where Command-Shift-3, 4 and 5 save.
    static var captures: URL {
        let fm = FileManager.default, desktop = fm.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        guard let s = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"), !s.isEmpty else { return desktop }
        let u = URL(fileURLWithPath: (s as NSString).expandingTildeInPath)
        return fm.fileExists(atPath: u.path) ? u : desktop
    }
    static var usual: [URL] { [captures] + FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).filter { $0.path != captures.path } }

    @MainActor func look(_ folders: [URL]) {
        // The first look may wait for the person to answer macOS' question.
        guard !busy else { return }
        busy = true
        queue.async {
            let (new, no) = self.scan(folders)
            DispatchQueue.main.async {
                (self.busy, self.denied) = (false, no)
                new.forEach(self.got)
            }
        }
    }
    private func scan(_ folders: [URL]) -> ([URL], [URL]) {
        let fm = FileManager.default, now = Date()
        var no: [URL] = []
        for f in folders {
            let at = (try? fm.attributesOfItem(atPath: f.path))?[.modificationDate] as? Date ?? .distantPast
            if let s = seen[f], s.at == at { continue }
            guard let list = try? fm.contentsOfDirectory(atPath: f.path) else { no.append(f); continue }
            let names = Set(list.filter { !$0.hasPrefix(".") })
            if let s = seen[f] { for n in names.subtracting(s.names) { maybe[f.appendingPathComponent(n)] = now } }
            seen[f] = (at, names)
        }
        // The marks can arrive a moment after the file.
        var out: [URL] = []
        for (u, since) in maybe {
            if Self.wanted(u) { out.append(u); maybe[u] = nil } else if now.timeIntervalSince(since) > 10 { maybe[u] = nil }
        }
        return (out, no)
    }
    static func wanted(_ u: URL) -> Bool {
        if attribute(u, "com.apple.metadata:kMDItemIsScreenCapture") != nil { return true }
        let own = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "name")
        return isCapture(u.lastPathComponent, own: own) || attribute(u, "com.apple.quarantine").map { fromAirDrop(String(decoding: $0, as: UTF8.self)) } == true
    }
    /// A picture of the screen taken on this Mac, not a recording and nothing that came by AirDrop.
    static func isShot(_ u: URL) -> Bool {
        guard UTType(filenameExtension: u.pathExtension)?.conforms(to: .image) == true || u.pathExtension.lowercased() == "pdf" else { return false }
        if attribute(u, "com.apple.quarantine").map({ fromAirDrop(String(decoding: $0, as: UTF8.self)) }) == true { return false }
        return wanted(u)
    }
    static func isAirDrop(_ u: URL) -> Bool { attribute(u, "com.apple.quarantine").map { fromAirDrop(String(decoding: $0, as: UTF8.self)) } == true }
    private static func attribute(_ u: URL, _ name: String) -> Data? {
        let n = getxattr(u.path, name, nil, 0, 0, 0)
        guard n > 0 else { return nil }
        var d = Data(count: n)
        let r = d.withUnsafeMutableBytes { getxattr(u.path, name, $0.baseAddress, n, 0, 0) }
        return r == n ? d : nil
    }
}

@MainActor enum AirDrop {
    private static var service: NSSharingService?
    static func send(_ files: [URL]) {
        let there = files.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !there.isEmpty, let s = NSSharingService(named: .sendViaAirDrop), s.canPerform(withItems: there) else { return NSSound.beep() }
        service = s
        s.delegate = AirDropWatch.shared
        // Its window would open below the panel.
        (NSApp.delegate as? Island)?.setOpen(false)
        NSApp.activate(ignoringOtherApps: true)
        s.perform(withItems: there)
    }
    /// Finder's AirDrop window, which makes this Mac visible to devices nearby and has the setting for who may send.
    static func receive() {
        (NSApp.delegate as? Island)?.setOpen(false)
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app"))
    }
}
