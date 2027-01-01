import AppKit
import AVFoundation
import CoreImage.CIFilterBuiltins
import CoreMediaIO
import Network
import NotchCore
import SwiftUI

@MainActor final class Media: ObservableObject {
    struct Now: Equatable {
        var title = "", artist = "", bundle: String?, app: String?, duration = 0.0, elapsed = 0.0, at = Date(), playing = false
        /// Whether the player itself can skip.
        var next = true, previous = true
        /// Plays beside the player that macOS names, such as music after a voice message. macOS hands every command to
        /// that other one, so there is nothing to press here until this one is started again in its own app.
        var far = false
        func position(_ t: Date) -> Double { (elapsed + (playing ? t.timeIntervalSince(at) : 0)).clamped(0, max(duration, 0.01)) }
    }
    @Published var now: Now? { didSet { keys() } }
    /// Just paused: the song stays beside the notch a moment longer, with a sign.
    @Published private(set) var resting = false
    private var rested: DispatchWorkItem?
    private func rest(_ on: Bool) {
        rested?.cancel()
        if on != resting { resting = on }
        guard on else { return }
        let w = DispatchWorkItem { [weak self] in self?.resting = false }
        rested = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2, execute: w)
    }
    /// The last thing macOS heard was only a message.
    private var stray = false { didSet { keys() } }
    private func keys() { let far = stray || now?.far == true; Self.lock.lock(); Self.stuck = far ? (true, true, true) : now.map { ($0.duration > 0 && !$0.next, $0.duration > 0 && !$0.previous, false) } ?? (false, false, false); Self.lock.unlock() }
    nonisolated(unsafe) private static var stuck = (next: false, previous: false, play: false)
    nonisolated private static let lock = NSLock()
    /// Whether the player turns this key away, so that the app has to help. Asked on the key thread.
    nonisolated static func helps(_ forward: Bool) -> Bool { lock.lock(); defer { lock.unlock() }; return forward ? stuck.next : stuck.previous }
    /// Whether macOS would give the play key to a message.
    nonisolated static var helpsPlay: Bool { lock.lock(); defer { lock.unlock() }; return stuck.play }
    /// Presses a button of a player that macOS does not name. Says whether that worked.
    var remote: (PlayerCommand, String, @escaping @MainActor (Bool) -> Void) -> Void = Remote.press
    var failed: (String) -> Void = { _ in }
    @Published var art: NSImage?
    @Published var tint = Color(red: 0.93, green: 0.35, blue: 0.5)
    @Published var lines: [LyricLine] = []
    @Published var works = true
    /// The lines as they were found, and how far the person moved them.
    private(set) var base: [LyricLine] = []
    @Published private(set) var shift = 0.0
    /// No version of the lyrics had the length of what plays.
    @Published var loose = false
    /// The next click on a line says that it begins now.
    @Published var syncing = false
    let syncs = Syncs()
    /// Words without times, when there are no better ones.
    @Published var plain = ""
    @Published var search = ""
    private var artId: String?
    private var process: Process?, input: FileHandle?, buffer = Data()
    private var asked = ""

    func start() {
        guard process == nil, let lib = Bundle.main.url(forResource: "nowplaying", withExtension: "dylib") else { works = process != nil; return }
        let p = Process(), out = Pipe(), inn = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = ["-MDynaLoader", "-e", "my $h = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error(); my $s = DynaLoader::dl_find_symbol($h, 'notch_media') or die; DynaLoader::dl_install_xsub('main::go', $s); go();", lib.path]
        (p.standardOutput, p.standardInput, p.standardError) = (out, inn, FileHandle.nullDevice)
        out.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            DispatchQueue.main.async { self.take(d) }
        }
        p.terminationHandler = { x in
            DispatchQueue.main.async {
                Diary.shared.note("music reader ended (\(x.terminationStatus))")
                (self.process, self.input, self.works) = (nil, nil, false)
            }
        }
        do { try p.run(); (process, input) = (p, inn.fileHandleForWriting) } catch { works = false }
    }
    func stop() { process?.terminate() }
    private func take(_ d: Data) {
        buffer.append(d)
        while let i = buffer.firstIndex(of: 10) {
            let line = buffer[buffer.startIndex..<i]
            buffer = Data(buffer[(i + 1)...])
            guard let j = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            read(j)
        }
    }
    /// A messenger made the sound of a new message: its name and bundle.
    var chimed: (String, String) -> Void = { _, _ in }
    func read(_ j: [String: Any]) {
        if j["chime"] != nil {
            if let n = messenger(name: j["name"] as? String ?? "", site: j["site"] as? String ?? "") { chimed(n, j["bundle"] as? String ?? "") }
            return
        }
        stray = j["far"] as? Bool == true
        guard let t = j["title"] as? String, !t.isEmpty else {
            rest(false)
            (now, art, artId, lines, asked, plain, search) = (nil, nil, nil, [], "", "", "")
            return
        }
        let from = j["bundle"] as? String
        let names = songNames(title: t, artist: j["artist"] as? String ?? "", browser: Self.browsers.contains { from?.lowercased().contains($0) == true })
        var n = Now(title: names.title, artist: names.artist, bundle: from)
        n.duration = j["duration"] as? Double ?? 0
        n.elapsed = j["elapsed"] as? Double ?? 0
        n.at = (j["at"] as? Double).map(Date.init(timeIntervalSince1970:)) ?? Date()
        n.playing = j["playing"] as? Bool ?? false
        if !n.playing { n.at = Date() }
        n.app = j["app"] as? String ?? from
        n.far = j["far"] as? Bool ?? false
        (n.next, n.previous) = (j["next"] as? Bool ?? true, j["previous"] as? Bool ?? true)
        if n.playing || n.title != now?.title { rest(false) } else if now?.playing == true { rest(true) }
        now = n
        let id = j["artId"] as? String
        if let a = j["art"] as? String, let d = Data(base64Encoded: a), let i = NSImage(data: d) { (art, artId, tint) = (i, id, Self.tint(i)) }
        else if id != artId { (art, artId) = (nil, nil) }
        words(n, raw: t)
    }
    static let browsers = ["brave", "chrome", "chromium", "safari", "firefox", "edgemac", "opera", "vivaldi", "webkit", "thebrowser", "helium", "zen"]
    private func far(_ c: PlayerCommand) -> Bool {
        guard stray || now?.far == true else { return false }
        if let b = now?.app { remote(c, b) { [weak self] ok in if !ok { self?.failed(b) } } }
        return true
    }
    func command(_ n: Int) { if let c = PlayerCommand(rawValue: n), far(c) { return }; try? input?.write(contentsOf: Data("c\(n)\n".utf8)) }
    /// A page that cannot skip is sent to its end, where its own autoplay goes on.
    func next() { if far(.next) { return }; if let n = now, !n.next, n.duration > 0 { seek(max(n.duration - 0.3, 0)); if !n.playing { command(0) } } else { command(4) } }
    func previous() { if far(.previous) { return }; if let n = now, !n.previous, n.duration > 0 { seek(0) } else { command(5) } }
    func seek(_ to: Double) {
        if now?.far == true { return }
        try? input?.write(contentsOf: Data("s\(to)\n".utf8))
        now?.elapsed = to
        now?.at = Date()
    }
    /// The words come from lrclib.net, which gets the title, artist and length.
    private func words(_ n: Now, raw: String) {
        guard n.duration > 0 else { return }
        // The length counts too: right after a change a browser still tells that of the song before.
        let key = Syncs.key(n.title, n.artist, n.duration)
        guard key != asked else { return }
        (asked, base, lines, plain, shift, loose, syncing, search) = (key, [], [], "", 0, false, false, "Looking for the lyrics…")
        if let s = syncs.latest(n.title, n.artist, n.duration) {
            (base, search) = (s.lines, "")
            move(s.shift)
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            guard self.asked == key else { return }
            do {
                let r = try await Self.lyrics(SongSearch(raw: raw, title: n.title, artist: n.artist), n.duration)
                guard self.asked == key else { return }
                (self.base, self.lines, self.plain, self.loose) = (r.timed, r.timed, r.plain, r.loose)
                self.search = r.timed.isEmpty && r.plain.isEmpty ? "No lyrics found" : ""
            } catch {
                guard self.asked == key else { return }
                self.search = "The lyrics could not be loaded"
                // Tries again at the next sign from the player.
                DispatchQueue.main.asyncAfter(deadline: .now() + 15) { if self.asked == key { self.asked = ""; if let n = self.now { self.words(n, raw: raw) } } }
            }
        }
    }
    private func move(_ by: Double) {
        shift = by
        lines = base.map { LyricLine(at: $0.at + by, text: $0.text) }
    }
    /// The person says that this line begins right now. All others move with it, and the song remembers.
    func sync(line k: Int, at t: Date = Date()) {
        syncing = false
        guard let n = now, base.indices.contains(k) else { return }
        // A hand is a little later than the ear.
        move(n.position(t) - 0.25 - base[k].at)
        loose = false
        syncs.add(Sync(song: Syncs.key(n.title, n.artist, n.duration), title: n.title, artist: n.artist, shift: shift, lines: base))
    }
    /// Takes one entry out of the log. The song goes back to the one before, or to the lyrics as they were found.
    func forget(_ s: Sync) {
        syncs.remove(s)
        guard let n = now, asked == Syncs.key(n.title, n.artist, n.duration), s.title == n.title, s.artist == n.artist else { return }
        move(syncs.latest(n.title, n.artist, n.duration)?.shift ?? 0)
    }
    static func ask(_ q: [String: String]) async throws -> [[String: Any]] {
        var u = URLComponents(string: "https://lrclib.net/api/search")!
        u.queryItems = q.map { URLQueryItem(name: $0.key, value: $0.value) }
        for last in [false, true] {
            if let (d, r) = try? await URLSession.shared.data(from: u.url!), (r as? HTTPURLResponse)?.statusCode == 200, let a = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] { return a }
            // The site is busy at times.
            if !last { try await Task.sleep(for: .seconds(1.5)) }
        }
        throw URLError(.badServerResponse)
    }
    static func lyrics(_ s: SongSearch, _ length: Double) async throws -> (timed: [LyricLine], plain: String, loose: Bool) {
        // All at once, since the site takes its time. One answer is enough to go on.
        func all(_ asks: [String]) async -> [[String: Any]]? {
            await withTaskGroup(of: [[String: Any]]?.self) { g in
                for q in asks { g.addTask { try? await ask(["q": q]) } }
                var out: [[String: Any]]?
                for await r in g { if let r { out = (out ?? []) + r } }
                return out
            }
        }
        let found = await all(s.asks), r = s.choose(found ?? [], length: length)
        if !r.timed.isEmpty { return r }
        // Spelled differently there, perhaps. The film's other songs show it.
        let more = await all(s.wider)
        if found == nil, more == nil { throw URLError(.cannotLoadFromNetwork) }
        return s.choose((found ?? []) + (more ?? []), length: length)
    }
    static func tint(_ i: NSImage) -> Color {
        guard let t = i.tiffRepresentation, let c = CIImage(data: t) else { return .pink }
        let f = CIFilter.areaAverage()
        (f.inputImage, f.extent) = (c, c.extent)
        var p = [UInt8](repeating: 0, count: 4)
        guard let o = f.outputImage else { return .pink }
        CIContext().render(o, toBitmap: &p, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        let n = NSColor(red: CGFloat(p[0]) / 255, green: CGFloat(p[1]) / 255, blue: CGFloat(p[2]) / 255, alpha: 1)
        // Bright enough to read on black.
        return Color(hue: n.hueComponent, saturation: min(n.saturationComponent * 1.4, 0.75), brightness: max(n.brightnessComponent, 0.85))
    }
}

@MainActor final class Clips: ObservableObject {
    weak var model: Model?
    private var seen = NSPasteboard.general.changeCount
    private var timer: Timer?
    init(sample: Bool) { if !sample { timer = every(0.7) { [weak self] in self?.look() } } }
    private func look() {
        let p = NSPasteboard.general
        guard p.changeCount != seen, let m = model else { return }
        seen = p.changeCount
        let types = p.types?.map(\.rawValue) ?? []
        // Password managers mark what must not be kept.
        guard !types.contains(where: { $0.contains("ConcealedType") || $0.contains("TransientType") || $0.contains("AutoGeneratedType") }) else { return }
        if let u = p.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !u.isEmpty { add(Clip(kind: .files, files: u), m) }
        else if let s = p.string(forType: .string), !s.isEmpty { if s.utf8.count < 500_000 { add(Clip(kind: classify(s), text: s), m) } }
        else if let i = NSImage(pasteboard: p), let t = i.tiffRepresentation, let d = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]), d.count < 30_000_000 {
            let name = "clip-\(UUID().uuidString).png"
            if (try? d.write(to: Store.dir.appendingPathComponent(name))) != nil { add(Clip(kind: .image, image: name), m) }
        }
    }
    /// A screenshot stays the file it is, so that it can be dragged out under its own name.
    func keep(shot u: URL) {
        guard let m = model, !m.config.clips.contains(where: { $0.kind == .image && $0.files.first?.path == u.path }) else { return }
        m.config.clips.insert(Clip(kind: .image, files: [u]), at: 0)
        while m.config.clips.count > 60 { remove(m.config.clips.last!, m) }
    }
    /// Screenshots that were deleted in Finder leave the list too.
    func prune() {
        guard let m = model, !m.sample else { return }
        let gone = m.config.clips.filter { $0.kind == .image && $0.image == nil && !($0.files.first.map { FileManager.default.fileExists(atPath: $0.path) } ?? false) }
        if !gone.isEmpty { m.config.clips.removeAll { c in gone.contains { $0.id == c.id } } }
    }
    private func add(_ c: Clip, _ m: Model) {
        m.config.clips.removeAll { $0.kind == c.kind && $0.text == c.text && $0.files == c.files && $0.image == nil && c.image == nil }
        m.config.clips.insert(c, at: 0)
        while m.config.clips.count > 60 { remove(m.config.clips.last!, m) }
    }
    static func file(_ c: Clip) -> URL? { c.image.map { Store.dir.appendingPathComponent($0) } ?? (c.kind == .image ? c.files.first : nil) }
    func remove(_ c: Clip, _ m: Model) {
        // Only the app's own copy. A screenshot on the desktop is the person's.
        if let n = c.image { try? FileManager.default.removeItem(at: Store.dir.appendingPathComponent(n)) }
        m.config.clips.removeAll { $0.id == c.id }
    }
    func copy(_ c: Clip) {
        let p = NSPasteboard.general
        p.clearContents()
        switch c.kind {
        case .files: p.writeObjects(c.files as [NSURL])
        case .image: if let f = Self.file(c), let i = NSImage(contentsOf: f) { p.writeObjects([i]) }
        default: p.setString(c.text, forType: .string)
        }
        seen = p.changeCount
    }
    /// What another app gets when the card is dropped there.
    static func parcel(_ c: Clip) -> [NSPasteboardWriting] {
        switch c.kind {
        case .files: return c.files.filter { FileManager.default.fileExists(atPath: $0.path) }.map { $0 as NSURL }
        case .image: return file(c).flatMap { FileManager.default.fileExists(atPath: $0.path) ? [$0 as NSURL] : nil } ?? []
        // As text and not as an address, so that it can go into any text field.
        default: return c.text.isEmpty ? [] : [c.text as NSString]
        }
    }
}

struct Weather: Equatable {
    var place = "", now = 0.0, high = 0.0, low = 0.0, code = 0, day = true
    var words: String {
        switch code {
        case 0: day ? "Sunny" : "Clear"
        case 1, 2: "Partly cloudy"
        case 3: "Cloudy"
        case 45, 48: "Fog"
        case 51...67, 80...82: "Rain"
        case 71...77, 85, 86: "Snow"
        case 95...99: "Storm"
        default: "Weather"
        }
    }
    var wet: Bool { words == "Rain" || words == "Storm" }
}

@MainActor final class Widgets: ObservableObject {
    weak var model: Model?
    @Published var weather: Weather?
    @Published var trouble: String?
    @Published var stats = Stats()
    @Published var power = Power.read()
    @Published var timerEnd: Date?
    private let reader = StatsReader()
    private var fetched: (city: String, at: Date)?

    func readPower() {
        let p = Power.read()
        if p != power { power = p }
    }
    /// Once a second while the panel is open.
    func tick(stats wanted: Bool) {
        if wanted { stats = reader.read() }
        readPower()
        let city = model?.config.city ?? ""
        if !city.isEmpty, fetched?.city != city || Date().timeIntervalSince(fetched!.at) > 1200 {
            fetched = (city, Date())
            Task { await fetch(city) }
        }
    }
    /// Places and weather come from open-meteo.com, which gets the city's name.
    private func fetch(_ city: String) async {
        func json(_ s: String, _ q: [String: String]) async throws -> [String: Any] {
            var u = URLComponents(string: s)!
            u.queryItems = q.map { URLQueryItem(name: $0.key, value: $0.value) }
            let (d, _) = try await URLSession.shared.data(from: u.url!)
            return try JSONSerialization.jsonObject(with: d) as? [String: Any] ?? [:]
        }
        do {
            let g = try await json("https://geocoding-api.open-meteo.com/v1/search", ["name": city, "count": "1"])
            guard let p = (g["results"] as? [[String: Any]])?.first, let la = p["latitude"] as? Double, let lo = p["longitude"] as? Double else { trouble = "No place called \(city)"; weather = nil; return }
            let w = try await json("https://api.open-meteo.com/v1/forecast", ["latitude": "\(la)", "longitude": "\(lo)", "current": "temperature_2m,weather_code,is_day", "daily": "temperature_2m_max,temperature_2m_min", "timezone": "auto", "forecast_days": "1"])
            guard let c = w["current"] as? [String: Any], let d = w["daily"] as? [String: Any], let t = c["temperature_2m"] as? Double else { throw URLError(.cannotParseResponse) }
            weather = Weather(place: p["name"] as? String ?? city, now: t, high: (d["temperature_2m_max"] as? [Double])?.first ?? t, low: (d["temperature_2m_min"] as? [Double])?.first ?? t, code: c["weather_code"] as? Int ?? 0, day: c["is_day"] as? Int == 1)
            trouble = nil
        } catch { trouble = "No connection"; fetched?.at = Date().addingTimeInterval(-1100) }
    }
}

@MainActor final class AgentWatch: ObservableObject {
    @Published var all: [Agent] = []
    var told: (Agent) -> Void = { _ in }
    private var news = AgentNews()
    private var busy = false
    func look() {
        guard !busy else { return }
        busy = true
        DispatchQueue.global(qos: .utility).async {
            let a = Self.find()
            DispatchQueue.main.async { if a != self.all { self.all = a }; self.busy = false; self.news.look(a).forEach(self.told) }
        }
    }
    nonisolated private static func tail(_ u: URL, _ max: UInt64 = 200_000) -> String {
        guard let h = try? FileHandle(forReadingFrom: u) else { return "" }
        defer { try? h.close() }
        let n = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: n > max ? n - max : 0)
        let s = String(decoding: (try? h.readToEnd()) ?? Data(), as: UTF8.self)
        return n > max ? String(s.drop { $0 != "\n" }) : s
    }
    nonisolated static func find() -> [Agent] {
        let home = FileManager.default.homeDirectoryForCurrentUser, fm = FileManager.default, now = Date()
        var out: [Agent] = []
        let sessions = (try? fm.contentsOfDirectory(at: home.appendingPathComponent(".claude/sessions"), includingPropertiesForKeys: nil)) ?? []
        for f in sessions where f.pathExtension == "json" {
            guard let d = try? Data(contentsOf: f), let v = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let id = v["sessionId"] as? String, let pid = (v["pid"] as? NSNumber)?.int32Value, kill(pid, 0) == 0 || errno == EPERM else { continue }
            let slug = (v["cwd"] as? String ?? "").map { $0.isASCII && ($0.isLetter || $0.isNumber) ? String($0) : "-" }.joined()
            if let a = Agents.claude(v, tail: tail(home.appendingPathComponent(".claude/projects/\(slug)/\(id).jsonl")), now: now) { out.append(a) }
        }
        if let e = fm.enumerator(at: home.appendingPathComponent(".codex/sessions"), includingPropertiesForKeys: [.contentModificationDateKey]) {
            for case let f as URL in e where f.pathExtension == "jsonl" {
                guard let m = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, now.timeIntervalSince(m) < 12 * 3600, let (mood, detail) = Agents.codex(tail: tail(f)) else { continue }
                // Work without a sign of life for ten minutes was closed.
                if mood != .done, now.timeIntervalSince(m) > 600 { continue }
                out.append(Agent(id: f.lastPathComponent, kind: .codex, mood: mood, title: "Codex", project: "", detail: detail, since: m, pid: nil))
            }
        }
        for app in ["antigravity", "antigravity-ide", "antigravity-cli"] {
            let brain = home.appendingPathComponent(".gemini/\(app)/brain")
            for d in (try? fm.contentsOfDirectory(at: brain, includingPropertiesForKeys: nil)) ?? [] {
                let f = d.appendingPathComponent(".system_generated/logs/transcript.jsonl")
                guard let m = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, now.timeIntervalSince(m) < 12 * 3600, let (mood, detail) = Agents.antigravity(tail: tail(f)) else { continue }
                if mood != .done, now.timeIntervalSince(m) > 600 { continue }
                out.append(Agent(id: d.lastPathComponent, kind: .antigravity, mood: mood, title: "Antigravity", project: "", detail: detail, since: m, pid: nil))
            }
        }
        return out.sorted { ($0.mood.rawValue, $1.since) < ($1.mood.rawValue, $0.since) }
    }
}

/// A small web server for one phone on the same network, up only while its page is open in the panel.
@MainActor final class Phone: ObservableObject {
    @Published var url: String?
    @Published var note = ""
    var running: Bool { listener != nil }
    private var listener: NWListener?
    var got: (URL) -> Void = { _ in }

    static var address: String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var p = list, found: String?
        while let i = p {
            if let a = i.pointee.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), String(cString: i.pointee.ifa_name).hasPrefix("en"), found == nil {
                var b = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(a, socklen_t(a.pointee.sa_len), &b, socklen_t(b.count), nil, 0, NI_NUMERICHOST) == 0 { found = String(cString: b) }
            }
            p = i.pointee.ifa_next
        }
        return found
    }
    func start(_ files: [URL]) {
        stop()
        guard let ip = Self.address, let l = try? NWListener(using: .tcp) else { note = "Connect to a Wi-Fi network first."; return }
        let token = (0..<4).map { _ in String(format: "%08x", UInt32.random(in: 0 ... .max)) }.joined()
        l.stateUpdateHandler = { s in
            DispatchQueue.main.async {
                guard self.listener === l else { return }
                if case .ready = s, let p = l.port { self.url = "http://\(ip):\(p.rawValue)/\(token)"; self.note = "Scan with your phone's camera" }
                if case .failed = s { self.stop(); self.note = "The connection failed." }
            }
        }
        l.newConnectionHandler = { c in
            let done: @Sendable (URL) -> Void = { u in DispatchQueue.main.async { self.note = "Received \(u.lastPathComponent)"; self.got(u) } }
            Visit(c, token, files, done).run()
        }
        (listener, note) = (l, "")
        l.start(queue: .global(qos: .userInitiated))
    }
    func stop() { listener?.cancel(); (listener, url, note) = (nil, nil, "") }
    static func code(_ s: String) -> NSImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(s.utf8)
        guard let o = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)), let c = CIContext().createCGImage(o, from: o.extent) else { return nil }
        return NSImage(cgImage: c, size: o.extent.size)
    }
}

/// One request from the phone.
final class Visit: @unchecked Sendable {
    private let c: NWConnection, token: String, files: [URL], done: @Sendable (URL) -> Void
    private var head = Data(), out: FileHandle?, part: URL?, name = "", left = 0
    init(_ c: NWConnection, _ token: String, _ files: [URL], _ done: @escaping @Sendable (URL) -> Void) { (self.c, self.token, self.files, self.done) = (c, token, files, done) }
    func run() {
        c.stateUpdateHandler = { s in
            switch s {
            case .cancelled, .failed: self.drop()
            default: break
            }
        }
        c.start(queue: DispatchQueue(label: "visit"))
        readHead()
    }
    /// An upload that broke off leaves nothing behind.
    private func drop() {
        try? out?.close()
        if let p = part { try? FileManager.default.removeItem(at: p) }
        (out, part) = (nil, nil)
        c.stateUpdateHandler = nil
    }
    private func readHead() {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { d, _, end, e in
            if let d { self.head.append(d) }
            if let r = self.head.range(of: Data("\r\n\r\n".utf8)) { return self.answer(String(decoding: self.head[..<r.lowerBound], as: UTF8.self), Data(self.head[r.upperBound...])) }
            if end || e != nil || self.head.count > 65536 { return self.c.cancel() }
            self.readHead()
        }
    }
    private func answer(_ h: String, _ rest: Data) {
        let lines = h.components(separatedBy: "\r\n")
        switch Route.parse(lines[0], token: token, files: files.count) {
        case .page: reply("200 OK", "text/html; charset=utf-8", Data(page().utf8))
        case .refused: reply("404 Not Found", "text/plain", Data("Not found".utf8))
        case .file(let i):
            guard let f = try? FileHandle(forReadingFrom: files[i]), let n = try? f.seekToEnd() else { return reply("404 Not Found", "text/plain", Data("The file is gone".utf8)) }
            try? f.seek(toOffset: 0)
            let q = files[i].lastPathComponent.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "file"
            c.send(content: Data("HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: \(n)\r\nContent-Disposition: attachment; filename*=UTF-8''\(q)\r\nConnection: close\r\n\r\n".utf8), completion: .contentProcessed { _ in self.pump(f) })
        case .upload(let n):
            let size = lines.dropFirst().first { $0.lowercased().hasPrefix("content-length:") }.flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) }
            guard let size, size > 0, size < 20_000_000_000 else { return reply("411 Length Required", "text/plain", Data("No length".utf8)) }
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("notch-\(UUID().uuidString)")
            FileManager.default.createFile(atPath: tmp.path, contents: nil)
            (name, left, part, out) = (n, size, tmp, try? FileHandle(forWritingTo: tmp))
            take(rest)
        }
    }
    private func take(_ d: Data) {
        let d = d.prefix(left)
        do { try out?.write(contentsOf: d) } catch { return c.cancel() }
        left -= d.count
        if left == 0 {
            try? out?.close()
            guard let p = part, let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return c.cancel() }
            let to = free(dir, name)
            do { try FileManager.default.moveItem(at: p, to: to) } catch { return c.cancel() }
            (part, out) = (nil, nil)
            done(to)
            return reply("200 OK", "text/plain", Data("ok".utf8))
        }
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { d, _, end, e in
            guard let d, e == nil else { return self.c.cancel() }
            if end, d.count < self.left { return self.c.cancel() }
            self.take(d)
        }
    }
    private func pump(_ f: FileHandle) {
        guard let d = try? f.read(upToCount: 1 << 20), !d.isEmpty else { try? f.close(); return finish() }
        c.send(content: d, completion: .contentProcessed { e in e == nil ? self.pump(f) : self.c.cancel() })
    }
    private func reply(_ status: String, _ type: String, _ body: Data) {
        c.send(content: Data("HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8) + body, completion: .contentProcessed { _ in self.finish() })
    }
    private func finish() { c.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in self.c.cancel() }) }
    private func page() -> String {
        func esc(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: "\"", with: "&quot;") }
        let list = files.enumerated().map { "<a href=\"/\(token)/\($0)\">\(esc($1.lastPathComponent))</a>" }.joined()
        return """
        <!doctype html><meta name=viewport content="width=device-width"><title>Dynamic Notch</title>
        <style>body{font:17px -apple-system,sans-serif;background:#0c0c0c;color:#eee;margin:24px}a,label{display:block;background:#1c1c1e;color:#eee;text-decoration:none;padding:16px;border-radius:14px;margin:10px 0;overflow-wrap:anywhere}label{background:#2b6cd4;text-align:center}input{display:none}</style>
        <h2>Dynamic Notch</h2>\(list)<label>Send files to the Mac<input type=file multiple id=f></label><p id=s></p>
        <script>f.onchange=async()=>{for(const x of f.files){s.textContent='Sending '+x.name;try{const r=await fetch('/\(token)/up?name='+encodeURIComponent(x.name),{method:'POST',body:x});s.textContent=r.ok?x.name+' arrived':'That did not work'}catch(e){s.textContent='That did not work'}}}</script>
        """
    }
}
/// A name that is not taken yet: "a.txt", "a 2.txt".
func free(_ dir: URL, _ name: String) -> URL {
    let n = name as NSString
    var u = dir.appendingPathComponent(name), i = 2
    while FileManager.default.fileExists(atPath: u.path) {
        u = dir.appendingPathComponent(n.pathExtension.isEmpty ? "\(name) \(i)" : "\(n.deletingPathExtension) \(i).\(n.pathExtension)")
        i += 1
    }
    return u
}

@MainActor final class Calls: ObservableObject {
    @Published var mic = false
    @Published var camera = false
    @Published var muted = false
    @Published var preview: AVCaptureSession?
    @Published var denied = false
    func look() {
        (mic, muted) = (Sound.mic.inUse, Sound.mic.isMuted || Sound.mic.level == 0)
        camera = preview == nil && Self.cameraInUse
    }
    private var before = 0.75
    func toggleMute() {
        let m = Sound.mic, on = !(m.isMuted || m.level == 0)
        // Some microphones have no switch, so their level goes to nothing instead.
        if !m.mute(on) {
            if on { before = m.level ?? 0.75 }
            m.set(on ? 0 : max(before, 0.3))
        }
        look()
    }
    func toggleCamera() {
        if let p = preview { DispatchQueue.global().async { p.stopRunning() }; preview = nil; return }
        AVCaptureDevice.requestAccess(for: .video) { ok in
            DispatchQueue.main.async {
                self.denied = !ok
                let s = AVCaptureSession()
                guard ok, let d = AVCaptureDevice.default(for: .video), let i = try? AVCaptureDeviceInput(device: d), s.canAddInput(i) else { return }
                s.addInput(i)
                self.preview = s
                DispatchQueue.global().async { s.startRunning() }
            }
        }
    }
    func close() { if preview != nil { toggleCamera() } }
    private static var cameraInUse: Bool {
        func a(_ s: Int) -> CMIOObjectPropertyAddress { CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(s), mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal), mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)) }
        var list = a(kCMIOHardwarePropertyDevices), n: UInt32 = 0, used: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &list, 0, nil, &n) == 0, n > 0 else { return false }
        var ids = [CMIOObjectID](repeating: 0, count: Int(n) / MemoryLayout<CMIOObjectID>.size)
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &list, 0, nil, n, &used, &ids) == 0 else { return false }
        return ids.contains { d in
            var (p, v, m) = (a(kCMIODevicePropertyDeviceIsRunningSomewhere), UInt32(0), UInt32(0))
            return CMIOObjectGetPropertyData(d, &p, 0, nil, 4, &m, &v) == 0 && v != 0
        }
    }
}
