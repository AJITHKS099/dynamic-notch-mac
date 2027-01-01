import Foundation

public enum ClipKind: String, Codable { case text, link, colour, files, image }

public func classify(_ s: String) -> ClipKind {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.range(of: "^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$", options: .regularExpression) != nil { return .colour }
    if t.range(of: "^(https?://|www\\.)[^\\s]+$", options: .regularExpression) != nil { return .link }
    return .text
}

/// The icons a web page names for itself, the best first.
public func siteIcons(_ html: String, base: URL) -> [URL] {
    let ns = html as NSString, all = NSRange(location: 0, length: ns.length)
    guard let links = try? NSRegularExpression(pattern: "<link\\b[^>]*>", options: .caseInsensitive) else { return [] }
    var found: [(URL, Int)] = []
    for m in links.matches(in: html, range: all) {
        let tag = ns.substring(with: m.range)
        func value(_ k: String) -> String? {
            guard let re = try? NSRegularExpression(pattern: "\\s\(k)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))", options: .caseInsensitive),
                  let x = re.firstMatch(in: tag, range: NSRange(location: 0, length: (tag as NSString).length)) else { return nil }
            return (1...3).map { x.range(at: $0) }.first { $0.location != NSNotFound }.map { (tag as NSString).substring(with: $0) }
        }
        let rel = (value("rel") ?? "").lowercased()
        // A mask icon is only an outline.
        guard rel.contains("icon"), !rel.contains("mask-icon"), let h = value("href"), !h.hasPrefix("data:"),
              let u = URL(string: h.replacingOccurrences(of: "&amp;", with: "&"), relativeTo: base)?.absoluteURL, ["http", "https"].contains(u.scheme) else { continue }
        let size = value("sizes").flatMap { Int($0.lowercased().prefix { $0.isNumber }) }
        found.append((u, size.map { min($0, 256) } ?? (rel.contains("apple-touch") || rel.contains("fluid") ? 180 : u.pathExtension == "svg" ? 100 : 16)))
    }
    return found.enumerated().sorted { ($1.element.1, $0.offset) < ($0.element.1, $1.offset) }.map(\.element.0)
}

/// How far a line that is too long has moved on, 0 to 1. It keeps pace with the singing and rests at both ends.
public func sungPart(line: LyricLine, next: Double?, at: Double) -> Double {
    // Before a long pause the words are over well ahead of the next line.
    let whole = min((next ?? .infinity) - line.at, 2 + Double(line.text.count) * 0.12)
    guard whole > 0 else { return 0 }
    return (((at - line.at) / whole - 0.12) / 0.7).clamped(0, 1)
}

public struct LyricLine: Equatable, Codable {
    public var at: Double
    public var text: String
    public init(at: Double, text: String) { (self.at, self.text) = (at, text) }
}
/// Timed lyrics as lrclib gives them, in order.
public func parseLRC(_ s: String) -> [LyricLine] {
    let re = try! NSRegularExpression(pattern: "\\[(\\d+):(\\d+(?:\\.\\d+)?)\\]")
    var out: [LyricLine] = []
    for line in s.components(separatedBy: .newlines) {
        let ns = line as NSString
        let m = re.matches(in: line, range: NSRange(location: 0, length: ns.length))
        guard let last = m.last else { continue }
        let text = ns.substring(from: last.range.upperBound).trimmingCharacters(in: .whitespaces)
        for x in m {
            out.append(LyricLine(at: Double(ns.substring(with: x.range(at: 1)))! * 60 + Double(ns.substring(with: x.range(at: 2)))!, text: text))
        }
    }
    return out.sorted { $0.at < $1.at }
}
/// "Song (Official Video)" is looked up as "Song".
public func plainTitle(_ t: String) -> String {
    let s = t.replacingOccurrences(of: "\\s*[\\(\\[][^\\)\\]]*(official|video|audio|lyric|from |remaster|visuali[sz]er|HD|4K|feat\\.?|ft\\.?)[^\\)\\]]*[\\)\\]]", with: "", options: [.regularExpression, .caseInsensitive])
        // "Bindaas Full Video Song" is "Bindaas".
        .replacingOccurrences(of: "(?<=[^\\s|])(\\s+(full|official|lyrical|lyrics?|video|audio|4k|hd))+(\\s+songs?(\\s+(hd|4k|8k|uhd))*)?\\s*(?=$|\\|)", with: " ", options: [.regularExpression, .caseInsensitive])
        .replacingOccurrences(of: "\\s+[-–—]\\s*$", with: "", options: .regularExpression)
    return s.trimmingCharacters(in: .whitespaces).isEmpty ? t : s.trimmingCharacters(in: .whitespaces)
}

/// The song and who sings it. Videos in a browser are called "Artist - Song (Official Video)" by "ArtistVEVO".
public func songNames(title: String, artist: String, browser: Bool) -> (title: String, artist: String) {
    func bare(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
    func first(_ s: String) -> String { plainTitle(s.components(separatedBy: " | ")[0]) }
    // Film songs put the film and its people behind bars: "Malare Video Song | Premam | Nivin Pauly".
    let head = browser ? title.components(separatedBy: CharacterSet(charactersIn: "|｜")).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? title : title
    let t = plainTitle(head)
    var a = artist.replacingOccurrences(of: "(\\s*-\\s*Topic|\\s*VEVO)$", with: "", options: [.regularExpression, .caseInsensitive]).trimmingCharacters(in: .whitespaces)
    // VEVO writes "KatyPerry" as one word.
    if a != artist, !a.contains(" ") { a = a.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression) }
    guard let r = t.range(of: "\\s+[-–—|]\\s+", options: .regularExpression) else { return (t, a) }
    let left = String(t[..<r.lowerBound]).trimmingCharacters(in: .whitespaces), right = String(t[r.upperBound...]).trimmingCharacters(in: .whitespaces)
    let (l, k, w) = (bare(left), bare(right), bare(a))
    guard !l.isEmpty, !k.isEmpty else { return (t, a) }
    if !w.isEmpty, l.contains(w) || (w.contains(l) && l.count > 2) { return (first(right), left) }
    if !w.isEmpty, k.hasPrefix(w) { return (left, a) }
    // "Song - Remastered 2011" is a song with a note, not an artist with a song.
    if browser {
        if SongSearch.bare(right).isEmpty { return (left, a) }
        // "Kesariya - Brahmastra" by a film label is a song and its film, "JAILER - Hukum Lyric Video" the other way round.
        let video = "(?i)\\b(video|songs?|lyrics?|lyrical)\\b", cut = head.range(of: "\\s+[-–—]\\s+", options: .regularExpression)
        let (one, two) = cut.map { (String(head[..<$0.lowerBound]), String(head[$0.upperBound...])) } ?? (left, right)
        let first = one.range(of: video, options: .regularExpression) != nil, second = two.range(of: video, options: .regularExpression) != nil
        let film = a.range(of: "(?i)t-series|sony music (india|south)|think music|saregama|zee music|tips official|sun tv|aditya music|geetha arts|yrf|muzik247|goodwill|satyam|wunderbar|eros now", options: .regularExpression) != nil
        if !second, film || first { return (SongSearch.bare(left), a) }
    }
    if right.range(of: "remaster|remix|version|edit\\b|live\\b|mono\\b|stereo|acoustic|instrumental", options: [.regularExpression, .caseInsensitive]) != nil { return (left, a) }
    // A video by a label: what stands before the dash is the artist.
    return browser && !t[r].contains("|") ? (first(right), left) : (browser ? first(t) : t, a)
}

/// Follows what macOS notes about Focus: which ones are on, then that it changed.
public struct FocusLog {
    private var now = false
    public init() {}
    /// Takes one line of `log stream --style ndjson`. The new state when it changed.
    public mutating func read(_ line: String) -> Bool? {
        guard let d = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], let m = d["eventMessage"] as? String else { return nil }
        if m.hasPrefix("Calculate DND state for snapshot") { now = m.contains("\"") }
        return m.hasPrefix("State was updated: reason=") ? now : nil
    }
}

/// How far the resting notch may reach on each side before it covers words in the menu bar.
/// `items` are the menus and icons there, as macOS lays them out from the left.
public func menuGaps(_ items: [CGRect], notch: CGRect) -> (left: CGFloat, right: CGFloat) {
    let real = items.filter { $0.width > 0 && $0.width < 600 }
    let left = real.filter { $0.midX < notch.midX }.map(\.maxX).max() ?? 0
    let right = real.filter { $0.midX > notch.midX }.map(\.minX).min() ?? .greatestFiniteMagnitude
    return (max(notch.minX - left - 6, 0), max(right - notch.maxX - 6, 0))
}

public struct Reminder: Codable, Equatable, Identifiable {
    public enum Again: Codable, Equatable { case never, daily, weekdays, weekly }
    public var id = UUID()
    public var text: String
    public var at: Date
    public var again: Again

    public init(text: String, at: Date, again: Again) { (self.text, self.at, self.again) = (text, at, again) }

    /// Moves a repeating one past `now`. False when it is over for good.
    public mutating func next(after now: Date, _ cal: Calendar = .current) -> Bool {
        guard again != .never else { return false }
        repeat {
            at = cal.date(byAdding: .day, value: again == .weekly ? 7 : 1, to: at)!
        } while at <= now || (again == .weekdays && cal.isDateInWeekend(at))
        return true
    }

    /// Understands "call mum at 6 pm", "tea in 5 min", "standup every weekday at 9:30". Nil without a time.
    public static func parse(_ raw: String, now: Date, _ cal: Calendar = .current) -> Reminder? {
        var s = " " + raw.trimmingCharacters(in: .whitespacesAndNewlines) + " "
        func take(_ p: String) -> [String]? {
            guard let re = try? NSRegularExpression(pattern: p, options: .caseInsensitive),
                  let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
            let g = (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } ?? "" }
            s.replaceSubrange(Range(m.range, in: s)!, with: " ")
            return g
        }
        func made(_ at: Date, _ again: Again) -> Reminder {
            _ = take("^\\s*remind me (to )?")
            let t = s.split(separator: " ").joined(separator: " ")
            return Reminder(text: t.isEmpty ? "Reminder" : t, at: at, again: again)
        }
        if let g = take("\\sin (a|an|half an|\\d+(?:\\.\\d+)?) ?(minutes?|mins?|m|hours?|hrs?|h|days?)(?=\\s)") {
            let n = g[1].lowercased() == "half an" ? 0.5 : Double(g[1]) ?? 1
            let unit = g[2].lowercased()
            let secs = n * (unit.hasPrefix("h") ? 3600 : unit.hasPrefix("d") ? 86400 : 60)
            return secs > 0 ? made(now.addingTimeInterval(secs), .never) : nil
        }
        let names = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        let dayRe = "(sun|mon|tues?|wednes|wed|thurs?|thu|fri|satur|sat)(?:day)?"
        func index(_ d: String) -> Int { names.firstIndex { d.lowercased().hasPrefix($0) }! + 1 }
        var again = Again.never
        var day: Int?
        var date: Int?
        if take("\\severy ?day(?=\\s)") != nil { again = .daily }
        else if take("\\severy weekday(?=\\s)") != nil { again = .weekdays }
        else if let g = take("\\severy \(dayRe)(?=\\s)") { (again, day) = (.weekly, index(g[1])) }
        else if take("\\stomorrow(?=\\s)") != nil { date = 1 }
        else if take("\\stoday(?=\\s)") != nil { date = 0 }
        else if let g = take("\\s(?:on )?\(dayRe)(?=\\s)") { day = index(g[1]) }

        var h = 9, m = 0, clock = false, loose = false
        if take("\\s(at )?noon(?=\\s)") != nil { (h, clock) = (12, true) }
        else if take("\\stonight(?=\\s)") != nil { (h, clock) = (20, true) }
        else if let g = take("\\s(?:at )?(\\d{1,2})(?::(\\d{2}))? ?([ap])\\.?m\\.?(?=\\s)") {
            guard let x = Int(g[1]), (1...12).contains(x) else { return nil }
            (h, m, clock) = (x % 12 + (g[3].lowercased() == "p" ? 12 : 0), Int(g[2]) ?? 0, true)
        } else if let g = take("\\sat (\\d{1,2})(?::(\\d{2}))?(?=\\s)") ?? take("\\s(\\d{1,2}):(\\d{2})(?=\\s)") {
            (h, m, clock) = (Int(g[1])!, Int(g[2]) ?? 0, true)
            loose = (1...11).contains(h) && g[2].isEmpty
        }
        guard h < 24, m < 60, clock || day != nil || date != nil || again != .never else { return nil }
        // "At 6" is the evening; "at 9" is whichever comes first.
        if loose, h < 7 { h += 12; loose = false }
        func on(_ add: Int, _ hour: Int) -> Date {
            cal.date(bySettingHour: hour, minute: m, second: 0, of: cal.date(byAdding: .day, value: add, to: now)!)!
        }
        if let d = date { return on(d, h) > now ? made(on(d, h), again) : loose && on(d, h + 12) > now ? made(on(d, h + 12), again) : nil }
        for add in 0...8 {
            for hour in loose && day == nil && again == .never ? [h, h + 12] : [h] {
                let t = on(add, hour)
                if t > now, day == nil || cal.component(.weekday, from: t) == day, again != .weekdays || !cal.isDateInWeekend(t) { return made(t, again) }
            }
        }
        return nil
    }
}

public struct Agent: Equatable, Identifiable {
    public enum Mood: Int { case needs, works, done }
    public enum Kind: String, CaseIterable { case claude = "Claude", codex = "Codex", antigravity = "Antigravity" }
    public var id: String, kind: Kind, mood: Mood, title: String, project: String, detail: String, since: Date, pid: Int32?
    public init(id: String, kind: Kind, mood: Mood, title: String, project: String, detail: String, since: Date, pid: Int32?) {
        (self.id, self.kind, self.mood, self.title, self.project, self.detail, self.since, self.pid) = (id, kind, mood, title, project, detail, since, pid)
    }
}
public enum Agents {
    static func json(_ l: Substring) -> [String: Any]? { try? JSONSerialization.jsonObject(with: Data(l.utf8)) as? [String: Any] }
    static func last(_ p: String) -> String { (p as NSString).lastPathComponent }

    static func describe(_ tool: String, _ i: [String: Any]) -> String {
        func s(_ k: String) -> String? { (i[k] as? String).flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } }
        let file = last(s("file_path") ?? s("notebook_path") ?? "a file")
        switch tool {
        case "Edit", "Write", "MultiEdit", "NotebookEdit": return "Editing \(file)"
        case "Read": return "Reading \(file)"
        case "Bash": return s("description") ?? "Running \(s("command")?.split(separator: " ").first.map { last(String($0)) } ?? "a command")"
        case "Grep", "Glob", "ToolSearch": return "Searching"
        case "WebSearch", "WebFetch": return "Looking on the web"
        case "Task", "Agent": return s("description").map { "Helper: \($0)" } ?? "Running a helper"
        default: return "Using \(short(tool))"
        }
    }
    static func short(_ t: String) -> String { (t.components(separatedBy: "__").last ?? t).replacingOccurrences(of: "_", with: " ") }

    /// The last tool since the person's last message.
    static func activity(_ tail: String) -> (String, String)? {
        for l in tail.split(separator: "\n").reversed() {
            guard let d = json(l), let type = d["type"] as? String else { continue }
            let c = (d["message"] as? [String: Any])?["content"] as? [[String: Any]]
            if type == "assistant", let b = c?.last(where: { $0["type"] as? String == "tool_use" }), let n = b["name"] as? String {
                return (n, describe(n, b["input"] as? [String: Any] ?? [:]))
            }
            if type == "user", d["isMeta"] as? Bool != true, !(c?.contains { $0["type"] as? String == "tool_result" } ?? false) { return nil }
        }
        return nil
    }
    public static func claude(_ v: [String: Any], tail: String, now: Date) -> Agent? {
        func ms(_ k: String) -> Date? { (v[k] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) } }
        guard let id = v["sessionId"] as? String, let status = v["status"] as? String, let since = ms("statusUpdatedAt") ?? ms("updatedAt") else { return nil }
        let act = activity(tail), asks = act?.0 == "AskUserQuestion"
        let project = last(v["cwd"] as? String ?? "")
        let title = (v["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? project
        func a(_ m: Agent.Mood, _ d: String, _ t: Date) -> Agent {
            Agent(id: id, kind: .claude, mood: m, title: title, project: project, detail: d, since: t, pid: (v["pid"] as? NSNumber)?.int32Value)
        }
        switch status {
        case "waiting", "blocked":
            let why = v["waitingFor"] as? String ?? ""
            let permit = why.contains("permission") || why.contains("approve")
            return a(.needs, asks || why == "input needed" ? "Has a question for you" : permit ? act.map { "Allow \(short($0.0))?" } ?? "Asks for permission" : "Waiting for you", since)
        case "busy", "working", "shell":
            return asks ? a(.needs, "Has a question for you", since) : a(.works, act?.1 ?? "Thinking", ms("promptedAt") ?? since)
        case "idle", "done":
            guard ms("promptedAt") != nil, now.timeIntervalSince(since) < 12 * 3600 else { return nil }
            return a(.done, "Finished", since)
        default: return nil
        }
    }
    public static func codex(tail: String) -> (Agent.Mood, String)? {
        var detail: (Agent.Mood, String)?
        var answered = false
        for l in tail.split(separator: "\n").reversed() {
            guard let p = json(l)?["payload"] as? [String: Any], let t = p["type"] as? String else { continue }
            switch t {
            case "task_complete": return (.done, "Finished")
            case "turn_aborted": return (.done, "Stopped")
            case "task_started": return detail ?? (.works, "Thinking")
            case "function_call_output", "custom_tool_call_output": answered = true
            case "function_call", "custom_tool_call":
                guard detail == nil else { continue }
                let n = p["name"] as? String ?? ""
                detail = n == "request_user_input" && !answered ? (.needs, "Has a question for you") : (.works, n == "apply_patch" ? "Editing files" : "Running a command")
            default: break
            }
        }
        return nil
    }
}

public extension Agents {
    /// Antigravity's transcript: one step per line. A plain answer without a tool ends its turn.
    static func antigravity(tail: String) -> (Agent.Mood, String)? {
        for l in tail.split(separator: "\n").reversed() {
            guard let d = json(l), let t = d["type"] as? String else { continue }
            if d["source"] as? String == "SYSTEM" { continue }
            if t == "USER_INPUT" { return (.works, "Thinking") }
            if let c = (d["tool_calls"] as? [[String: Any]])?.last {
                let a = (c["args"] as? [String: Any])?["toolAction"] as? String ?? ""
                let words = a.trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
                return (.works, words.isEmpty ? "Using \(short(c["name"] as? String ?? "a tool"))" : words)
            }
            if t == "PLANNER_RESPONSE" { return (.done, "Finished") }
            switch t {
            case "RUN_COMMAND": return (.works, "Running a command")
            case "CODE_ACTION": return (.works, "Editing files")
            case "VIEW_FILE", "LIST_DIRECTORY": return (.works, "Reading files")
            case "GREP_SEARCH": return (.works, "Searching")
            default: return (.works, "Working")
            }
        }
        return nil
    }
}

/// Notices when an agent is done or needs the person. What was so at the first look is no news.
public struct AgentNews {
    private var moods: [String: Agent.Mood]?
    public init() {}
    public mutating func look(_ all: [Agent]) -> [Agent] {
        let old = moods
        moods = Dictionary(all.map { ($0.id, $0.mood) }, uniquingKeysWith: { a, _ in a })
        guard let old else { return [] }
        return all.filter { a in
            switch a.mood {
            case .needs: old[a.id] != .needs
            // One that is seen for the first time may have ended long ago.
            case .done: old[a.id] != nil && old[a.id] != .done
            case .works: false
            }
        }
    }
}
public extension Agent {
    var news: String {
        let what = title.isEmpty || title == kind.rawValue ? "" : ": \(title)"
        return (mood == .needs ? "\(kind.rawValue) needs you" : "\(kind.rawValue) has finished") + what
    }
}
/// The battery of a Bluetooth device, from what `system_profiler -json SPBluetoothDataType` says.
/// Of two earbuds the emptier one counts.
public func bluetoothBattery(_ json: Data, device: String) -> Int? {
    guard let top = try? JSONSerialization.jsonObject(with: json) as? [String: Any], let parts = top["SPBluetoothDataType"] as? [[String: Any]] else { return nil }
    for d in parts.flatMap({ $0["device_connected"] as? [[String: Any]] ?? [] }) {
        guard let v = d[device] as? [String: Any] else { continue }
        return ["Main", "Left", "Right"].compactMap { (v["device_batteryLevel" + $0] as? String).flatMap { Int($0.filter(\.isNumber)) } }.min()
    }
    return nil
}

/// A screenshot or screen recording by its name. `own` is the name the person set for them, if any.
public func isCapture(_ name: String, own: String?) -> Bool {
    let kinds = ["png", "jpg", "jpeg", "heic", "tiff", "gif", "pdf", "mov", "mp4"]
    guard kinds.contains((name as NSString).pathExtension.lowercased()) else { return false }
    return (["Screenshot ", "Screen Shot ", "Screen Recording "] + (own.map { $0.isEmpty ? [] : [$0 + " "] } ?? [])).contains { name.hasPrefix($0) }
}
/// macOS notes the program that brought a file in: "flags;time;program;id". AirDrop's is sharingd.
public func fromAirDrop(_ quarantine: String) -> Bool {
    let p = quarantine.split(separator: ";", omittingEmptySubsequences: false)
    return p.count > 2 && p[2] == "sharingd"
}
/// The app behind a banner. Its description is "App, title, subtitle, text".
public func noticeApp(_ about: String, title: String) -> String {
    if !title.isEmpty, let r = about.range(of: ", " + title) { return String(about[..<r.lowerBound]) }
    return about.components(separatedBy: ", ").first ?? ""
}
private let messengers = ["whatsapp", "messages", "telegram", "signal", "messenger"]
/// Whether what `source` plays or says belongs to the app `front`. Web apps made with Chrome and its relatives have a name
/// of their own, but what they play goes by the browser's. Those from Safari are told apart by macOS.
public func isSameApp(_ source: String, as front: String) -> Bool {
    let (s, f) = (source.lowercased(), front.lowercased())
    return !s.isEmpty && (s == f || f.hasPrefix(s + ".app."))
}
/// One notification as Notification Center keeps it: a property list with the request inside.
public struct StoredNotice: Equatable {
    public var title: String, text: String, at: Date
    public init?(_ d: Data) {
        guard let p = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any], let r = p["req"] as? [String: Any] else { return nil }
        // Words that the app has translated come as a list, the key first.
        func words(_ k: String) -> String { (r[k] as? String ?? (r[k] as? [Any])?.first as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        title = words("titl")
        text = [words("subt"), words("body")].filter { !$0.isEmpty }.joined(separator: " · ")
        at = Date(timeIntervalSinceReferenceDate: (p["date"] as? NSNumber)?.doubleValue ?? 0)
        if title.isEmpty, text.isEmpty { return nil }
    }
}
/// The name to show for a messenger that made a sound, by its own name or by its site in a browser. Nil for other apps.
public func messenger(name: String, site: String) -> String? {
    let n = String(String.UnicodeScalarView(name.unicodeScalars.filter { ![0x200E, 0x200F].contains($0.value) })), a = n.lowercased()
    if messengers.contains(where: { a == $0 || a.hasPrefix($0 + " ") }) { return n }
    let parts = site.lowercased().split(separator: ".").map(String.init)
    return messengers.first { parts.contains($0) }.map { $0 == "whatsapp" ? "WhatsApp" : $0.capitalized }
}
/// Who wrote, if the banner is from an app where people write. Nil for all others, and where only the app is named.
public func sender(app: String, title: String) -> String? {
    // Some apps put marks for the direction of writing around their names.
    func plain(_ s: String) -> String { String(String.UnicodeScalarView(s.unicodeScalars.filter { ![0x200E, 0x200F, 0x2068, 0x2069, 0x202A, 0x202C].contains($0.value) })).trimmingCharacters(in: .whitespaces) }
    let a = plain(app).lowercased()
    guard messengers.contains(where: { a == $0 || a.hasPrefix($0 + " ") }) else { return nil }
    // "Anna (3 messages)"
    let t = plain(plain(title).replacingOccurrences(of: "\\s*\\(\\d+[^)]*\\)$", with: "", options: .regularExpression))
    return t.isEmpty || t.lowercased() == a ? nil : t
}
/// "AK" for "Anna Karin Berg"'s first two words. Empty for a telephone number.
public func initials(_ name: String) -> String {
    name.split(whereSeparator: \.isWhitespace).compactMap { $0.first { $0.isLetter } }.prefix(2).map { String($0).uppercased() }.joined()
}
public func samePerson(_ a: String, _ b: String) -> Bool {
    !a.isEmpty && a.compare(b, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) == .orderedSame
}
/// Whether one version comes after another: "0.10" after "0.9". Anything that is not plain numbers never does.
public func isNewer(_ a: String, than b: String) -> Bool {
    func n(_ s: String) -> [Int]? { let p = s.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }; return p.contains { $0 == nil || $0! < 0 } ? nil : p.map { $0! } }
    guard let x = n(a), let y = n(b) else { return false }
    for i in 0..<max(x.count, y.count) { let (p, q) = (i < x.count ? x[i] : 0, i < y.count ? y[i] : 0); if p != q { return p > q } }
    return false
}
/// How far a turn of the wheel or two fingers move a slider. Up and right are more, whichever way scrolling is set.
public func scrollStep(dx: Double, dy: Double, precise: Bool, inverted: Bool) -> Double {
    let up = inverted ? -dy : dy, right = inverted ? dx : -dx
    return (abs(dy) >= abs(dx) ? up : right) * (precise ? 1 / 250 : 1 / 32)
}

/// Requests from a phone. The secret in the address keeps others on the network out.
public enum Route: Equatable {
    case page, file(Int), upload(String), refused
    public static func parse(_ line: String, token: String, files: Int) -> Route {
        let p = line.split(separator: " ")
        guard p.count >= 2, let u = URLComponents(string: String(p[1])) else { return .refused }
        let parts = u.path.split(separator: "/").map(String.init)
        guard parts.first == token else { return .refused }
        if p[0] == "GET", parts.count == 1 { return .page }
        if p[0] == "GET", parts.count == 2, let i = Int(parts[1]), (0..<files).contains(i) { return .file(i) }
        if p[0] == "POST", parts.count == 2, parts[1] == "up" { return .upload(safeName(u.queryItems?.first { $0.name == "name" }?.value ?? "")) }
        return .refused
    }
}
/// A name from outside must not lead to another folder or a hidden file.
public func safeName(_ s: String) -> String {
    let t = (s.replacingOccurrences(of: "\\", with: "/") as NSString).lastPathComponent
        .filter { c in c != "/" && c != ":" && !c.unicodeScalars.contains { $0.value < 32 } }
    let u = String(String(t.drop { $0 == "." || $0 == " " }).prefix(120))
    return u.isEmpty ? "File" : u
}
