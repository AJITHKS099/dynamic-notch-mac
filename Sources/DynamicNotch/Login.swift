import Foundation

/// Opens the app when the person signs in. A file for launchd does it: macOS' newer way ties itself to the signature
/// of the build that asked first, and then turns every later build away without a word.
enum Login {
    private static let name = "io.github.ajithks099.dynamicnotch.start"
    static var file: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(name).plist") }
    private static var app: String { Bundle.main.bundlePath }
    /// The copy that is opened, or nil.
    static var target: String? {
        guard let d = try? Data(contentsOf: file), let p = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any] else { return nil }
        return (p["ProgramArguments"] as? [String])?.last
    }
    static var on: Bool { target != nil }
    static func set(_ on: Bool) throws {
        guard on else { if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }; return }
        // Through "open", so that macOS sees the app itself start and its permissions count.
        let p: [String: Any] = ["Label": name, "ProgramArguments": ["/usr/bin/open", app], "RunAtLoad": true, "LimitLoadToSessionType": "Aqua"]
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: p, format: .xml, options: 0).write(to: file, options: .atomic)
    }
    /// The app was moved, such as into Applications.
    static func follow() {
        if let t = target, t != app, !FileManager.default.fileExists(atPath: t) || app.hasPrefix("/Applications/") { try? set(true) }
    }
}
