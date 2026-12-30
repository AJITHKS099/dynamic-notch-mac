import AppKit
import CryptoKit
import NotchCore
import Security

/// Looks for a newer release on GitHub once a day, and puts it in this copy's place while nobody is using the Mac.
/// Only a release signed with the same certificate as this copy is taken.
@MainActor final class Updater: ObservableObject {
    enum State: Equatable { case idle, looking, current, fetching(String), ready(String), failed(String) }
    @Published private(set) var state = State.idle
    private static let feed = URL(string: "https://api.github.com/repos/AJITHKS099/dynamic-notch-mac/releases/latest")!
    private static let asset = "Dynamic-Notch-Mac.zip"
    private var next = Date().addingTimeInterval(30)
    private var fresh: URL?
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    /// What the last update left behind.
    static func tidy() {
        let t = FileManager.default.temporaryDirectory
        for n in (try? FileManager.default.contentsOfDirectory(atPath: t.path)) ?? [] where n.hasPrefix("notch-update-") { try? FileManager.default.removeItem(at: t.appendingPathComponent(n)) }
    }

    struct Trouble: Error { let words: String; init(_ w: String) { words = w } }

    /// Once a second. `idle` says that it would disturb nobody now.
    func tick(auto: Bool, idle: @autoclosure () -> Bool) {
        guard auto else { return }
        if case .ready = state { if idle() { install() }; return }
        if Date() >= next { look() }
    }
    func look(thenInstall: Bool = false) {
        switch state { case .looking, .fetching: return; default: break }
        state = .looking
        next = Date().addingTimeInterval(24 * 3600)
        Task {
            do {
                guard let v = try await fetch() else { state = .current; return }
                state = .ready(v)
                Diary.shared.note("update \(v) is ready")
                if thenInstall { install() }
            } catch {
                // Not a day, in case only the connection was down.
                next = Date().addingTimeInterval(3600)
                state = .failed((error as? Trouble)?.words ?? "No connection to GitHub")
                Diary.shared.note("update failed: \((error as? Trouble)?.words ?? error.localizedDescription)")
            }
        }
    }

    /// The new version, checked and unpacked, or nil when there is none.
    private func fetch() async throws -> String? {
        var feed = Self.feed
        // For tests on this Mac. What comes from there has to pass the same checks.
        if let t = ProcessInfo.processInfo.environment["NOTCH_FEED"].flatMap(URL.init(string:)), t.host == "127.0.0.1" { feed = t }
        var r = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        r.setValue("DynamicNotch", forHTTPHeaderField: "User-Agent")
        let (d, a) = try await URLSession.shared.data(for: r)
        let code = (a as? HTTPURLResponse)?.statusCode ?? 0
        // Nothing but drafts and pre-releases so far.
        if code == 404 { return nil }
        guard code == 200, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let tag = j["tag_name"] as? String else { throw Trouble("GitHub gave no answer (\(code))") }
        let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard isNewer(v, than: Self.version) else { return nil }
        guard let own = Self.requirement() else { throw Trouble("Version \(v) is out. This copy has no lasting signature, so it cannot update itself.") }
        guard let f = (j["assets"] as? [[String: Any]])?.first(where: { $0["name"] as? String == Self.asset }), let s = f["browser_download_url"] as? String, let u = URL(string: s),
              u.scheme == "https" && u.host == "github.com" || u.host == "127.0.0.1" && feed.host == "127.0.0.1" else { throw Trouble("Version \(v) has no file for this Mac") }
        state = .fetching(v)
        let (zip, b) = try await URLSession.shared.download(from: u)
        defer { try? FileManager.default.removeItem(at: zip) }
        guard (b as? HTTPURLResponse)?.statusCode == 200 else { throw Trouble("The download did not work") }
        let sum = (f["digest"] as? String)?.replacingOccurrences(of: "sha256:", with: "")
        let new = try await Task.detached { try Self.unpack(zip, sum: sum, version: v, requirement: own) }.value
        if let o = fresh { try? FileManager.default.removeItem(at: o.deletingLastPathComponent()) }
        fresh = new
        return v
    }
    nonisolated private static func unpack(_ zip: URL, sum: String?, version: String, requirement: SecRequirement) throws -> URL {
        if let s = sum {
            let h = SHA256.hash(data: try Data(contentsOf: zip, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
            guard h == s.lowercased() else { throw Trouble("The download was damaged") }
        }
        let box = FileManager.default.temporaryDirectory.appendingPathComponent("notch-update-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: box, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let p = Process()
            (p.executableURL, p.arguments) = (URL(fileURLWithPath: "/usr/bin/ditto"), ["-x", "-k", zip.path, box.path])
            try p.run()
            p.waitUntilExit()
            let app = box.appendingPathComponent("Dynamic Notch.app")
            guard p.terminationStatus == 0, let i = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) else { throw Trouble("The download cannot be opened") }
            // What it says of itself has to be what was announced: an old version under a new name stays out.
            guard i["CFBundleShortVersionString"] as? String == version else { throw Trouble("The download is not version \(version)") }
            var code: SecStaticCode?
            guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let c = code,
                  SecStaticCodeCheckValidity(c, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate), requirement) == errSecSuccess else { throw Trouble("Version \(version) is not signed by the same hand, so it was not installed") }
            return app
        } catch {
            try? FileManager.default.removeItem(at: box)
            throw error
        }
    }
    /// What a new version has to fulfil: this app's name, signed with this app's certificate. Nil for a build without one.
    private static func requirement() -> SecRequirement? {
        var me: SecCode?, still: SecStaticCode?, info: CFDictionary?, r: SecRequirement?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let m = me, SecCodeCopyStaticCode(m, [], &still) == errSecSuccess, let s = still,
              SecCodeCopySigningInformation(s, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let certificates = (info as? [String: Any])?[kSecCodeInfoCertificates as String] as? [Any], !certificates.isEmpty,
              SecCodeCopyDesignatedRequirement(s, [], &r) == errSecSuccess else { return nil }
        return r
    }

    /// Changes places with the running copy and opens the new one.
    func install() {
        guard case .ready(let v) = state, let new = fresh else { return }
        let here = Bundle.main.bundleURL
        do {
            _ = try FileManager.default.replaceItemAt(here, withItemAt: new)
        } catch {
            state = .failed("Version \(v) could not be put in place: \(error.localizedDescription)")
            Diary.shared.note("update not in place: \(error)")
            next = Date().addingTimeInterval(24 * 3600)
            return
        }
        // Waits for this copy to be gone, since only one may run.
        let p = Process()
        (p.executableURL, p.arguments) = (URL(fileURLWithPath: "/bin/sh"), ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open \"$2\"", "sh", "\(ProcessInfo.processInfo.processIdentifier)", here.path])
        try? p.run()
        NSApp.terminate(nil)
    }
}
