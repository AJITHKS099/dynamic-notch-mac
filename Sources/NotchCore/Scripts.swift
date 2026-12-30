import Foundation

/// The writing a text mostly uses.
public enum Script: Equatable {
    case latin, malayalam, tamil, devanagari, telugu, kannada, gujarati, gurmukhi, bengali, other
    static let blocks: [(ClosedRange<UInt32>, Script)] = [(0x0900...0x097F, .devanagari), (0x0980...0x09FF, .bengali), (0x0A00...0x0A7F, .gurmukhi), (0x0A80...0x0AFF, .gujarati), (0x0B80...0x0BFF, .tamil), (0x0C00...0x0C7F, .telugu), (0x0C80...0x0CFF, .kannada), (0x0D00...0x0D7F, .malayalam)]
    static func of(_ u: Unicode.Scalar) -> Script? {
        if u.isASCII { return u.properties.isAlphabetic ? .latin : nil }
        if let b = blocks.first(where: { $0.0.contains(u.value) }) { return b.1 }
        return u.properties.isAlphabetic ? (u.value < 0x250 ? .latin : .other) : nil
    }
    public static func main(_ s: String) -> Script {
        var n: [(Script, Int)] = []
        for u in s.unicodeScalars { if let k = of(u) { if let i = n.firstIndex(where: { $0.0 == k }) { n[i].1 += 1 } else { n.append((k, 1)) } } }
        return n.max { $0.1 < $1.1 }?.0 ?? .latin
    }
    /// Malayalam is read as it is. The other Indian scripts are shown in English letters.
    public var romanised: Bool { ![.latin, .malayalam, .other].contains(self) }
}

/// Indian scripts in English letters, spelled the way people type them: "दम मारो दम" is "dum maro dum".
public func romanise(_ s: String) -> String {
    var out = "", word: [Unicode.Scalar] = [], kind: Script?
    func flush() {
        guard let k = kind, !word.isEmpty else { return }
        out += k == .tamil ? tamil(word) : northern(word, k)
        (word, kind) = ([], nil)
    }
    for u in s.unicodeScalars {
        let joiner = u.value == 0x200C || u.value == 0x200D
        if joiner, kind != nil { continue }
        if u.value == 0x0964 || u.value == 0x0965 { flush(); out += "."; continue }
        if let b = Script.blocks.first(where: { $0.0.contains(u.value) }), b.1.romanised {
            if kind != b.1 { flush() }
            kind = b.1
            word.append(u)
        } else { flush(); out.unicodeScalars.append(u) }
    }
    flush()
    return out
}

private let consonants: [UInt32: String] = [
    0x15: "k", 0x16: "kh", 0x17: "g", 0x18: "gh", 0x19: "n", 0x1A: "ch", 0x1B: "chh", 0x1C: "j", 0x1D: "jh", 0x1E: "n", 0x1F: "t", 0x20: "th", 0x21: "d", 0x22: "dh", 0x23: "n",
    0x24: "t", 0x25: "th", 0x26: "d", 0x27: "dh", 0x28: "n", 0x29: "n", 0x2A: "p", 0x2B: "ph", 0x2C: "b", 0x2D: "bh", 0x2E: "m", 0x2F: "y", 0x30: "r", 0x31: "r", 0x32: "l", 0x33: "l", 0x34: "zh",
    0x35: "v", 0x36: "sh", 0x37: "sh", 0x38: "s", 0x39: "h", 0x58: "q", 0x59: "kh", 0x5A: "gh", 0x5B: "z", 0x5C: "d", 0x5D: "dh", 0x5E: "f", 0x5F: "y",
]
/// Long ones in capitals, since their spelling depends on where they stand.
private let vowels: [UInt32: String] = [0x05: "a", 0x06: "A", 0x07: "i", 0x08: "I", 0x09: "u", 0x0A: "U", 0x0B: "ri", 0x0D: "e", 0x0E: "e", 0x0F: "e", 0x10: "ai", 0x11: "o", 0x12: "o", 0x13: "o", 0x14: "au"]
private let signs: [UInt32: String] = [0x3E: "A", 0x3F: "i", 0x40: "I", 0x41: "u", 0x42: "U", 0x43: "ri", 0x45: "e", 0x46: "e", 0x47: "e", 0x48: "ai", 0x49: "o", 0x4A: "o", 0x4B: "o", 0x4C: "au"]
/// Little words that everybody spells in one way.
private let usual: [String: String] = ["दम": "dum", "हम": "hum", "में": "mein", "मैं": "main", "यह": "yeh", "वह": "woh", "वो": "wo", "नहीं": "nahin", "है": "hai", "हैं": "hain", "कि": "ki", "न": "na", "व": "va", "ग़म": "gham", "और": "aur", "सब": "sab", "अच्छा": "accha", "क्यों": "kyun", "क्यूँ": "kyun", "यहाँ": "yahan", "वहाँ": "wahan", "कहाँ": "kahan", "जहाँ": "jahan", "ज़रा": "zara", "हमें": "humein", "हमको": "humko", "हमने": "humne"]

/// Devanagari and the scripts whose blocks are laid out like it.
private func northern(_ w: [Unicode.Scalar], _ k: Script) -> String {
    let base: UInt32 = [.devanagari: 0x0900, .bengali: 0x0980, .gurmukhi: 0x0A00, .gujarati: 0x0A80, .telugu: 0x0C00, .kannada: 0x0C80][k] ?? 0x0900
    if k == .devanagari {
        var t = String.UnicodeScalarView(); t.append(contentsOf: w)
        if let u = usual[String(t).precomposedStringWithCanonicalMapping] ?? usual.first(where: { $0.key.decomposedStringWithCanonicalMapping == String(t).decomposedStringWithCanonicalMapping })?.value { return u }
    }
    struct Piece { var c: String, v: String, own: Bool }   // `own`: the vowel that is spoken without being written
    var p: [Piece] = []
    var tail = ""
    for u in w {
        let n = u.value - base
        if let c = consonants[n] { p.append(Piece(c: c, v: "a", own: true)) }
        else if let v = vowels[n] { p.append(Piece(c: "", v: v, own: false)) }
        else if let v = signs[n], !p.isEmpty { p[p.count - 1].v = v; p[p.count - 1].own = false }
        else if n == 0x4D, !p.isEmpty { p[p.count - 1].v = ""; p[p.count - 1].own = false }
        else if n == 0x3C, !p.isEmpty {
            // The dot below: sounds from Persian, and the flapped r.
            let i = p.count - 1
            p[i].c = ["k": "q", "j": "z", "ph": "f", "d": "d", "dh": "dh", "g": "g"][p[i].c] ?? p[i].c
        }
        else if n == 0x01 || n == 0x02 || (k == .gurmukhi && n == 0x70) { p.append(Piece(c: "N", v: "", own: false)) }
        else if n == 0x03 { p.append(Piece(c: "h", v: "", own: false)) }
        else if (0x66...0x6F).contains(n) { tail += "\(n - 0x66)" }
        else if k == .gurmukhi, n == 0x71 { p.append(Piece(c: "D", v: "", own: false)) }
    }
    // Hindi and its neighbours leave many of the unwritten vowels out: "धड़कन" is "dhadkan". Telugu and Kannada speak them all.
    if ![.telugu, .kannada].contains(k), p.count > 1 {
        if p[p.count - 1].own, p[p.count - 2].v != "" || p.count > 2 { p[p.count - 1].v = "" }
        for i in stride(from: p.count - 2, to: 0, by: -1) where p[i].own && !p[i].c.isEmpty && p[i].c != "N" {
            let before = p[i - 1], after = p[i + 1]
            if !before.v.isEmpty, !after.v.isEmpty, !after.c.isEmpty { p[i].v = "" }
        }
    }
    var out = ""
    for (i, x) in p.enumerated() {
        let last = i == p.count - 1
        if x.c == "N" { out += !last && ["p", "b", "m"].contains(String(p[i + 1].c.prefix(1))) ? "m" : "n" }
        else if x.c == "D" { if !last { out += String(p[i + 1].c.prefix(1)) } }
        else {
            // "Achha" and not "achhchha".
            if x.v.isEmpty, !last, p[i + 1].c == x.c + "h" { out += String(x.c.prefix(1)); continue }
            out += last && x.c == "chh" && x.v.isEmpty ? "ch" : x.c
        }
        // A long vowel is written double at the beginning and before one last consonant: "aaj", "pyaar", but "maro".
        let shut = i + 2 == p.count && p[i + 1].v.isEmpty && p[i + 1].c != "N"
        switch x.v {
        case "A": out += (i == 0 && x.c.isEmpty) || shut ? "aa" : "a"
        case "I": out += shut ? "ee" : "i"
        case "U": out += shut ? "oo" : "u"
        default: out += x.v
        }
    }
    return out.replacingOccurrences(of: "jn", with: "gy") + tail
}

/// Tamil writes one letter for several sounds. Which one is meant follows from the letters around it.
private func tamil(_ w: [Unicode.Scalar]) -> String {
    struct Piece { var c: UInt32, v: String }
    var p: [Piece] = []
    for u in w {
        let n = u.value - 0x0B80
        if (0x15...0x39).contains(n) { p.append(Piece(c: n, v: "a")) }
        else if n == 0x03 { p.append(Piece(c: n, v: "")) }
        else if let v = vowels[n] { p.append(Piece(c: 0, v: v)) }
        else if let v = signs[n], !p.isEmpty { p[p.count - 1].v = v }
        else if n == 0x4D, !p.isEmpty { p[p.count - 1].v = "" }
    }
    let nasal: Set<UInt32> = [0x19, 0x1E, 0x23, 0x28, 0x29, 0x2E]
    var out = ""
    for (i, x) in p.enumerated() {
        let before = i > 0 ? p[i - 1] : nil, after = i + 1 < p.count ? p[i + 1] : nil
        let first = i == 0, double = before.map { $0.v.isEmpty && $0.c == x.c } ?? false, opens = x.v.isEmpty && after?.c == x.c
        let soft = !first && !double && !opens && (before.map { !$0.v.isEmpty || nasal.contains($0.c) || [0x2F, 0x30, 0x32, 0x33, 0x34].contains($0.c) } ?? false)
        switch x.c {
        case 0: break
        case 0x03: break
        case 0x15: out += soft ? "g" : "k"
        case 0x19: out += "n"
        case 0x1A: out += opens ? "" : double ? "ch" : before?.v.isEmpty == true && before?.c == 0x1E ? "j" : before?.v.isEmpty == true && before?.c == 0x1F ? "ch" : "s"
        case 0x1C: out += "j"
        case 0x1E: out += x.v.isEmpty ? "n" : "gn"
        case 0x1F: out += soft ? "d" : "t"
        case 0x24: out += opens ? "" : double || first ? "th" : soft ? "dh" : "th"
        case 0x2A: out += before?.c == 0x03 ? "f" : soft ? "b" : "p"
        case 0x31: out += opens ? "t" : double ? "r" : before?.v.isEmpty == true && before?.c == 0x29 ? "dr" : "r"
        case 0x23, 0x28, 0x29: out += "n"
        case 0x2E: out += "m"
        case 0x2F: out += "y"
        case 0x30: out += "r"
        case 0x32, 0x33: out += "l"
        case 0x34: out += "zh"
        case 0x35: out += "v"
        case 0x36, 0x37: out += "sh"
        case 0x38: out += "s"
        case 0x39: out += "h"
        default: break
        }
        out += ["A": "aa", "I": "ee", "U": "oo"][x.v] ?? x.v
    }
    return out
}

// MARK: Finding the words

/// What to look for, from a title such as "Malare Full Video Song | Premam | Nivin Pauly | HD".
public struct SongSearch: Equatable {
    public var asks: [String] = []
    /// Wider questions, for when those find nothing: the name alone, the film alone, the first word.
    public var wider: [String] = []
    /// Parts of the title that can be the song. The likeliest comes first.
    var names: [String] = []
    /// What the title tells besides the song: film, singers, actors, composer, such as "MG Sreekumar".
    var facts: [String] = []
    /// The language the title names. Others are then out of the question.
    var hint: Script?
    /// The one its publisher mostly works in, which only weighs.
    var likely: Script?

    var raw = ""

    public init(raw: String, title: String, artist: String) {
        let all = raw.lowercased()
        self.raw = all
        let named = [("malayalam", Script.malayalam), ("മലയാള", .malayalam), ("tamil", .tamil), ("telugu", .telugu), ("kannada", .kannada), ("hindi", .devanagari), ("punjabi", .gurmukhi)].filter { all.contains($0.0) }.map(\.1)
        if let n = named.first, named.allSatisfy({ $0 == n }) { hint = n }
        let who = all + " " + artist.lowercased()
        likely = [("sun tv", Script.tamil), ("sun pictures", .tamil), ("aditya music", .telugu), ("geetha arts", .telugu), ("t-series", .devanagari), ("zee music", .devanagari), ("yrf", .devanagari), ("saregama", .devanagari), ("tips official", .devanagari)].first { who.contains($0.0) }?.1
        let parts = raw.replacingOccurrences(of: "^\\(\\d+\\)\\s*", with: "", options: .regularExpression).components(separatedBy: CharacterSet(charactersIn: "|｜")).map(Self.bare).filter { !$0.isEmpty }
        let song = Self.bare(title).isEmpty ? title : Self.bare(title)
        // A label is no artist.
        let label = artist.range(of: "(?i)music|studio|records|\\btv\\b|cinema|audios|series|official|films?\\b|pictures|entertainment|saregama|arts\\b|sounds?\\b|channel", options: .regularExpression) != nil
        // Film, singers, actors, composer: whatever stands behind the bars, beside the dash or in "From ...".
        var others = parts.dropFirst().map { $0 }
        for p in raw.components(separatedBy: CharacterSet(charactersIn: "|｜")).dropFirst() { others += p.components(separatedBy: CharacterSet(charactersIn: ",&/•")).map(Self.bare) }
        if let r = raw.range(of: "(?i)from\\s+[\"“'‘]([^\"”'’]+)", options: .regularExpression) { others.append(Self.bare(raw[r].replacingOccurrences(of: "(?i)^from", with: "", options: .regularExpression))) }
        if let r = raw.range(of: "(?i)\\b(ft|feat|featuring)\\.?\\s+[^\\)\\]|]+", options: .regularExpression) { others += raw[r].replacingOccurrences(of: "(?i)^(ft|feat|featuring)\\.?", with: "", options: .regularExpression).components(separatedBy: CharacterSet(charactersIn: ",&")).map(Self.bare) }
        for h in (raw.components(separatedBy: CharacterSet(charactersIn: "|｜")).first ?? "").components(separatedBy: " - ") { others.append(Self.bare(h)) }
        if !artist.isEmpty, !label { others += [Self.bare(artist)] + artist.components(separatedBy: CharacterSet(charactersIn: ",&•")).map(Self.bare) }
        for o in others {
            if sound(o).count > 2, sound(o) != sound(song), !facts.contains(o) { facts.append(o) }
        }
        var tries = [parts.first.flatMap { Self.split($0).count > Self.split(song).count ? $0 : nil } ?? ""]
        if !artist.isEmpty, !label { tries.append("\(song) \(artist)") }
        // Whole parts first: the film usually comes right after the song.
        for p in parts.dropFirst() where p.count < 40 { tries.append("\(song) \(p)") }
        // Publishers put out one song in several languages.
        if hint == nil, let l = likely, let n = [Script.tamil: "Tamil", .telugu: "Telugu", .devanagari: "Hindi"][l] { tries.insert("\(song) \(n)", at: min(2, tries.count)) }
        for a in tries where !a.isEmpty && !asks.contains(a) && asks.count < 5 { asks.append(a) }
        if asks.isEmpty { asks = [song] }
        // Some put the film first: "Ennu Ninte Moideen | Kannondu Chollanu". So any part may be the song.
        for n in [song] + raw.components(separatedBy: CharacterSet(charactersIn: "|｜")).flatMap({ $0.components(separatedBy: " - ") }).map(Self.bare) where sound(n).count > 2 && !names.contains(n) && !(label && n == Self.bare(artist)) { names.append(n) }
        var wide = [song] + parts.dropFirst().prefix(2)
        if let w = Self.split(song).first, w.count > 5 { wide.append(w) }
        for w in wide where !w.isEmpty && !asks.contains(w) && !wider.contains(w) { wider.append(w) }
    }
    /// Without what only describes the video.
    static func bare(_ s: String) -> String {
        var t = plain(s).replacingOccurrences(of: "[\\(\\[][^\\)\\]]*[\\)\\]]", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?i)\\b(full|official|lyrical|lyrics?|video|audio|songs?|music|hd|uhd|4k|8k|5\\.1|mv|visuali[sz]er|remastered|promo|teaser|title track|theme|with|malayalam|tamil|telugu|hindi|kannada|movie|film)\\b", with: " ", options: .regularExpression)
        return t.components(separatedBy: CharacterSet(charactersIn: " -–—:\"“”'‘’,.#")).filter { !$0.isEmpty }.joined(separator: " ")
    }
    /// "Ain't" is one word.
    static func plain(_ s: String) -> String { s.replacingOccurrences(of: "['’‘`]", with: "", options: .regularExpression) }
    static func split(_ s: String) -> [String] { plain(s).lowercased().folding(options: .diacriticInsensitive, locale: nil).components(separatedBy: CharacterSet.alphanumerics.union(.nonBaseCharacters).inverted).filter { !$0.isEmpty } }

    /// The best of what was found, with Hindi and Tamil in English letters. `timed` words come before plain ones.
    /// `loose` says that no version was as long as what plays, so the timing may be off.
    public func choose(_ found: [[String: Any]], length: Double) -> (timed: [LyricLine], plain: String, loose: Bool) {
        struct Hit { var text: String, lines: [LyricLine], script: Script, cost: Double, near: Int, off: Double, rare: Bool }
        func hits(_ key: String) -> [Hit] {
            let timed = key == "syncedLyrics"
            let all = found.compactMap { x -> Hit? in
                guard let t = x[key] as? String, !t.isEmpty, let name = x["trackName"] as? String else { return nil }
                let off = abs((x["duration"] as? Double ?? 0) - length)
                let lines = timed ? parseLRC(t) : []
                // Words after the end belong to a longer recording, whatever length somebody noted.
                if timed { guard let end = lines.last(where: { !$0.text.isEmpty })?.at, off > 5 || end <= length + 2 else { return nil } }
                // Its name has to sound like a part of the title. A second name after a dash, as in "Hukum - Thalaivar Alappara", may be missing there.
                var share = 0.0, mine = ""
                for (i, n) in names.enumerated() { for own in [name] + name.components(separatedBy: " - ") {
                    let v = sameName(Self.bare(own), n) - (i == 0 ? 0 : 0.05)
                    if v > share { (share, mine) = (v, n) }
                } }
                guard share >= 0.7 else { return nil }
                // How many of the other things in the title it knows about.
                let about = "\(x["artistName"] as? String ?? "") \(x["albumName"] as? String ?? "") \(name)", told = Set(Self.split(about)), all = sound(about)
                let near = facts.filter { f in
                    guard f != mine, sound(f) != sound(mine) else { return false }
                    let w = Self.split(f)
                    return (sound(f).count > 4 && all.contains(sound(f))) || (!w.isEmpty && w.filter { told.contains($0) }.count * 2 > w.count)
                }.count
                // A cover or a version without words is not what plays, unless the title says so.
                let other = ["unplugged", "karaoke", "remix", "cover", "lofi", "lo-fi", "reprise", "instrumental", "slowed", "sped"].contains { name.lowercased().contains($0) && !raw.contains($0) }
                let script = Script.main(t.replacingOccurrences(of: "\\[[^\\]]*\\]", with: "", options: .regularExpression))
                if let hint, script != hint, script != .latin { return nil }
                return Hit(text: t, lines: lines, script: script, cost: off + (other ? 15 : 0) + (1 - share) * 20 - Double(min(near, 4)) * 3 + (likely != nil && script != likely && script != .latin && script != .malayalam ? 12 : 0), near: near, off: off, rare: share >= 0.9 && sound(mine).count >= 12 && Self.split(mine).count > 1)
            }
            // Another song can have the same name. Without a word about the film or a singer, only the very same length
            // speaks for it, or a long name that hardly occurs twice. With one, a film's clip may be much shorter than the song.
            let known = all.contains { $0.near > 0 }
            return all.filter { h in h.near > 0 ? h.off <= 180 : !known && h.off <= (h.rare ? 60 : facts.isEmpty ? 6 : 4) }.sorted { $0.cost < $1.cost }
        }
        /// Of the versions that fit the length best, the one whose times most others agree with.
        func steady(_ l: [Hit]) -> Hit? {
            guard let least = l.map(\.off).min() else { return nil }
            let fit = Array(l.filter { $0.off <= least + 1.5 }.prefix(14))
            guard fit.count > 2, !fit[0].lines.isEmpty else { return fit.first }
            let votes = fit.map { a in fit.reduce(0.0) { $0 + agreement(a.lines, $1.lines) } }
            return fit[votes.indices.max { (votes[$0], -Double($0)) < (votes[$1], -Double($1)) }!]
        }
        func pick(_ l: [Hit]) -> (Hit, Bool)? {
            guard let best = l.first else { return nil }
            let near = l.filter { $0.cost <= best.cost + 8 }
            /// Words that are wanted for their writing take over the times of a version that fits better.
            func timed(_ h: Hit) -> (Hit, Bool) {
                guard let fit = steady(near), !h.lines.isEmpty, h.off > fit.off + 1 else { return (h, h.off > 3) }
                guard let by = offset(of: h.lines, to: fit.lines) else { return (h, h.off > 3) }
                var h = h
                h.lines = h.lines.map { LyricLine(at: max($0.at + by, 0), text: $0.text) }
                return (h, fit.off > 3)
            }
            // Malayalam in its own letters whenever somebody wrote it down so.
            if best.script == .latin || best.script == .malayalam, let m = steady(near.filter { $0.script == .malayalam }) { return timed(m) }
            if best.script == .latin { return steady(near.filter { $0.script == .latin }).map(timed) }
            var kind = best.script
            if hint == nil, likely == nil || best.script != likely, best.script != .malayalam {
                // A song can have versions in several languages. The one most people wrote down is the likely one.
                let n = Dictionary(grouping: near.filter { $0.script != .latin }, by: { "\($0.script)" })
                if let most = n.values.max(by: { ($0.count, -$0[0].cost) < ($1.count, -$1[0].cost) }) { kind = most[0].script }
            }
            guard var native = steady(near.filter { $0.script == kind }) else { return nil }
            guard native.script.romanised else { return timed(native) }
            let mine = romanise(native.text)
            // Somebody's own spelling reads better, as long as it is the same words and not another language.
            if let typed = steady(near.filter { $0.script == .latin && alike(mine, $0.text) > 0.45 }) { return timed(typed) }
            native.text = mine
            native.lines = native.lines.map { LyricLine(at: $0.at, text: romanise($0.text)) }
            return timed(native)
        }
        // Nothing but the name speaks for a hit without facts, so the person should have an eye on it.
        if let (h, loose) = pick(hits("syncedLyrics")) { return (h.lines, "", loose || (h.near == 0 && !facts.isEmpty && h.off > 2)) }
        return ([], pick(hits("plainLyrics"))?.0.text ?? "", false)
    }
}

/// How many lines of one version begin when a line of the other does, 0 to 1.
func agreement(_ a: [LyricLine], _ b: [LyricLine], shift: Double = 0) -> Double {
    let x = a.filter { !$0.text.isEmpty }.map { $0.at + shift }, y = b.filter { !$0.text.isEmpty }.map(\.at)
    guard !x.isEmpty, !y.isEmpty else { return 0 }
    var j = 0, n = 0
    for t in x {
        while j + 1 < y.count, abs(y[j + 1] - t) <= abs(y[j] - t) { j += 1 }
        if abs(y[j] - t) <= 0.6 { n += 1 }
    }
    return Double(n) / Double(max(x.count, y.count))
}
/// How far one version has to move to run along with the other. Nil if the two do not fit at any place.
func offset(of a: [LyricLine], to b: [LyricLine]) -> Double? {
    let x = a.filter { !$0.text.isEmpty }.prefix(10), y = b.filter { !$0.text.isEmpty }.prefix(10)
    var best = (0.0, 0.0)
    for s in x { for t in y {
        let by = t.at - s.at
        guard abs(by) <= 40 else { continue }
        let v = agreement(a, b, shift: by)
        if v > best.1 { best = (by, v) }
    } }
    return best.1 >= 0.55 ? best.0 : nil
}

/// A name as it sounds, without spaces. Indian names are spelled in many ways: "Pramadhavanam", "Pramadavanam".
func sound(_ s: String) -> String {
    var t = SongSearch.plain(s).lowercased().folding(options: .diacriticInsensitive, locale: nil)
    for (a, b) in [("zh", "z"), ("th", "t"), ("dh", "d"), ("kh", "k"), ("gh", "g"), ("bh", "b"), ("ph", "f"), ("sh", "s"), ("ch", "c"), ("ck", "k"), ("ee", "i"), ("ea", "i"), ("oo", "u"), ("ou", "u"), ("w", "v"), ("y", "i")] { t = t.replacingOccurrences(of: a, with: b) }
    var out = ""
    for c in t where c.isLetter || c.isNumber { if out.last != c { out.append(c) } }
    return out
}
/// Whether two names are the same song's, 0 to 1. One may be only the beginning of the other: "Anuraaga" of "Anuraga Vilochananayi".
func sameName(_ a: String, _ b: String) -> Double {
    let x = Array(sound(a)), y = Array(sound(b))
    guard x.count > 1, y.count > 1 else { return x == y && !x.isEmpty ? 1 : 0 }
    let whole = 1 - Double(steps(x, y)) / Double(max(x.count, y.count))
    let n = min(x.count, y.count), m = max(x.count, y.count)
    guard n >= 5, n < m, Double(n) / Double(m) >= 0.3 else { return whole }
    let start = 1 - Double(steps(Array(x.prefix(n)), Array(y.prefix(n)))) / Double(n)
    return max(whole, start >= 0.85 ? 0.7 + 0.15 * Double(n) / Double(m) : 0)
}
/// Letters to change to get from one to the other.
private func steps(_ a: [Character], _ b: [Character]) -> Int {
    var row = Array(0...b.count)
    for i in a.indices {
        var before = row[0]
        row[0] = i + 1
        for j in b.indices {
            let now = row[j + 1]
            row[j + 1] = min(before + (a[i] == b[j] ? 0 : 1), row[j] + 1, now + 1)
            before = now
        }
    }
    return row[b.count]
}

/// How much two spellings of a text have in common, by their consonants in threes. 0 to 1.
func alike(_ a: String, _ b: String) -> Double {
    func threes(_ s: String) -> Set<String> {
        let t = s.replacingOccurrences(of: "\\[[^\\]]*\\]", with: "", options: .regularExpression).lowercased()
        var k: [Character] = []
        for c in t where c.isASCII && c.isLetter && !"aeiouhyw".contains(c) { let d: Character = c == "z" ? "j" : c == "q" ? "k" : c; if k.last != d { k.append(d) } }
        guard k.count > 2 else { return [] }
        return Set((0...(k.count - 3)).map { String(k[$0..<($0 + 3)]) })
    }
    let (x, y) = (threes(a), threes(b))
    return x.isEmpty || y.isEmpty ? 0 : Double(x.intersection(y).count) / Double(min(x.count, y.count))
}
