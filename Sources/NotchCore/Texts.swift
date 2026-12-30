import Foundation

public enum ClipKind: String, Codable { case text, link, colour, files, image }

public func classify(_ s: String) -> ClipKind {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.range(of: "^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$", options: .regularExpression) != nil { return .colour }
    if t.range(of: "^(https?://|www\\.)[^\\s]+$", options: .regularExpression) != nil { return .link }
    return .text
}

public struct LyricLine: Equatable {
    public var at: Double
    public var text: String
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
    let s = t.replacingOccurrences(of: "\\s*[\\(\\[][^\\)\\]]*(official|video|audio|lyric|remaster|visuali[sz]er|HD|4K|feat\\.?|ft\\.?)[^\\)\\]]*[\\)\\]]", with: "", options: [.regularExpression, .caseInsensitive])
    return s.trimmingCharacters(in: .whitespaces).isEmpty ? t : s.trimmingCharacters(in: .whitespaces)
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
    public var id: String, codex: Bool, mood: Mood, title: String, project: String, detail: String, since: Date, pid: Int32?
    public init(id: String, codex: Bool, mood: Mood, title: String, project: String, detail: String, since: Date, pid: Int32?) {
        (self.id, self.codex, self.mood, self.title, self.project, self.detail, self.since, self.pid) = (id, codex, mood, title, project, detail, since, pid)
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
            Agent(id: id, codex: false, mood: m, title: title, project: project, detail: d, since: t, pid: (v["pid"] as? NSNumber)?.int32Value)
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
