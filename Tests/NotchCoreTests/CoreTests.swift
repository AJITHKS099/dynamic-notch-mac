import XCTest
@testable import NotchCore

final class CoreTests: XCTestCase {
    func testNotchFromScreen() {
        let s = CGRect(x: 0, y: 0, width: 1470, height: 956)
        let p = NotchPlace(screen: s, topInset: 32, left: CGRect(x: 0, y: 924, width: 645, height: 32), right: CGRect(x: 825, y: 924, width: 645, height: 32))
        XCTAssertTrue(p.real)
        XCTAssertEqual(p.notch, CGSize(width: 180, height: 32))
        XCTAssertEqual(p.notchRect, CGRect(x: 645, y: 924, width: 180, height: 32))
        XCTAssertLessThan(p.idle.width, p.notch.width)
        XCTAssertEqual(p.wide, CGSize(width: 180 + 148, height: 32))
        XCTAssertFalse(NotchPlace(screen: s, topInset: 0, left: nil, right: nil).real)
    }
    func testMediaKeys() {
        XCTAssertEqual(MediaKey.decode(data1: 0x000A00)?.key, .volumeUp)
        XCTAssertEqual(MediaKey.decode(data1: 0x000A00)?.down, true)
        XCTAssertEqual(MediaKey.decode(data1: 0x030B00)?.key, .brightnessDown)
        XCTAssertEqual(MediaKey.decode(data1: 0x030B00)?.down, false)
        XCTAssertEqual(MediaKey.decode(data1: 0x100A00)?.key, .play)
        XCTAssertEqual(MediaKey.play.isSkip || MediaKey.play.isVolume, false)
        XCTAssertEqual(MediaKey.decode(data1: 0x110A00)?.key, .next)
        XCTAssertTrue(MediaKey.decode(data1: 0x130A00)?.key.isForward == true && MediaKey.next.isSkip && !MediaKey.mute.isSkip)
        XCTAssertEqual(MediaKey.decode(keyCode: 144), .brightnessUp)
        XCTAssertNil(MediaKey.decode(keyCode: 0))
    }
    func testSteps() {
        XCTAssertEqual(step(0.5, up: true, fine: false), 9.0 / 16, accuracy: 1e-6)
        XCTAssertEqual(step(0.5, up: false, fine: false), 7.0 / 16, accuracy: 1e-6)
        XCTAssertEqual(step(0.51, up: true, fine: false), 9.0 / 16, accuracy: 1e-6, "back onto the scale")
        XCTAssertEqual(step(0.5, up: true, fine: true), 33.0 / 64, accuracy: 1e-6)
        XCTAssertEqual(step(1, up: true, fine: false), 1)
        XCTAssertEqual(step(0.01, up: false, fine: false), 0)
        var v = 0.0
        for _ in 0..<16 { v = step(v, up: true, fine: false) }
        XCTAssertEqual(v, 1)
    }
    func testSwipeHidesAtOnceAndReturns() {
        XCTAssertEqual(Swipe.decode(hidType: 23, motion: 1, phase: 1), .began)
        XCTAssertNil(Swipe.decode(hidType: 23, motion: 3, phase: 1), "a pinch")
        XCTAssertNil(Swipe.decode(hidType: 6, motion: 1, phase: 1), "scrolling")
        XCTAssertTrue(Swipe.isShortcut(keyCode: 124, control: true, others: false))
        XCTAssertFalse(Swipe.isShortcut(keyCode: 124, control: false, others: false))
        var v = Vanish()
        v.sign(.began, now: 10)
        XCTAssertTrue(v.hidden)
        XCTAssertFalse(v.tick(now: 11.5), "fingers still down")
        v.sign(.ended, now: 11.6)
        v.arrived(now: 11.8)
        XCTAssertFalse(v.tick(now: 12))
        XCTAssertTrue(v.tick(now: 12.1))
        XCTAssertFalse(v.hidden)
        v.sign(.began, now: 20)
        XCTAssertTrue(v.tick(now: 23), "never hidden for good")
    }
    func testHover() {
        var h = Hover()
        XCTAssertNil(h.tick(open: false, inside: true, held: false, now: 0))
        XCTAssertNil(h.tick(open: false, inside: false, held: false, now: 0.05), "only passing")
        XCTAssertNil(h.tick(open: false, inside: true, held: false, now: 0.1))
        XCTAssertEqual(h.tick(open: false, inside: true, held: false, now: 0.2), true)
        XCTAssertNil(h.tick(open: true, inside: false, held: false, now: 1))
        XCTAssertEqual(h.tick(open: true, inside: false, held: false, now: 1.25), false)
        XCTAssertNil(h.tick(open: true, inside: false, held: true, now: 9), "typing")
        var f = Hover()
        XCTAssertNil(f.tick(open: false, inside: true, held: false, full: true, now: 0))
        XCTAssertNil(f.tick(open: false, inside: true, held: false, full: true, now: 0.2), "on the way to the menu bar")
        XCTAssertEqual(f.tick(open: false, inside: true, held: false, full: true, now: 0.3), true)
    }
    func testClipsAndLyrics() {
        XCTAssertEqual(classify("https://a.b/c"), .link)
        XCTAssertEqual(classify("#FFAA00"), .colour)
        XCTAssertEqual(classify("see https://a.b now"), .text)
        XCTAssertEqual(parseLRC("[00:12.50]b\n[ar:x]\n[00:01.00][00:20.00]a").map(\.text), ["a", "b", "a"])
        XCTAssertEqual(plainTitle("Neon (Official Video)"), "Neon")
        XCTAssertEqual(plainTitle("Neon (Part 2)"), "Neon (Part 2)")
    }
    func testReminders() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        // Wednesday 30 December 2026, 14:00.
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 14))!
        let f = DateFormatter()
        (f.calendar, f.timeZone, f.locale, f.dateFormat) = (cal, cal.timeZone, Locale(identifier: "en_US_POSIX"), "d HH:mm")
        for (s, text, at) in [
            ("call mum at 6 pm", "call mum", "30 18:00"), ("call mum at 6", "call mum", "30 18:00"), ("call mum at 9", "call mum", "30 21:00"),
            ("6:30pm gym", "gym", "30 18:30"), ("stand up in 20 min", "stand up", "30 14:20"), ("tea in 5m", "tea", "30 14:05"),
            ("in half an hour check oven", "check oven", "30 14:30"), ("in 1.5 hours leave", "leave", "30 15:30"),
            ("pay rent tomorrow", "pay rent", "31 09:00"), ("pay rent tomorrow at 6", "pay rent", "31 18:00"),
            ("dentist on friday at 10:15", "dentist", "1 10:15"), ("standup every weekday at 9:30 am", "standup", "31 09:30"),
            ("water plants every day at 8am", "water plants", "31 08:00"), ("bins every monday at 7 pm", "bins", "4 19:00"),
            ("Remind me to buy 6 eggs at noon", "buy 6 eggs", "31 12:00"), ("film tonight", "film", "30 20:00"), ("at 18:45", "Reminder", "30 18:45"),
        ] {
            guard let r = Reminder.parse(s, now: now, cal) else { XCTFail(s); continue }
            XCTAssertEqual(r.text, text, s)
            XCTAssertEqual(f.string(from: r.at), at, s)
        }
        for s in ["", "buy 6 eggs", "call mum", "at the cafe", "at 25", "in the garden"] { XCTAssertNil(Reminder.parse(s, now: now, cal), s) }
        var w = Reminder(text: "x", at: cal.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 9))!, again: .weekdays)
        XCTAssertTrue(w.next(after: w.at, cal))
        XCTAssertEqual(f.string(from: w.at), "4 09:00", "Friday to Monday")
    }
    func testAgents() {
        let tail = #"{"type":"user","message":{"content":"hi"}}"# + "\n" + #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"/bin/ls -l"}}]}}"#
        var v: [String: Any] = ["sessionId": "a", "status": "busy", "updatedAt": 1000, "cwd": "/x/shop"]
        XCTAssertEqual(Agents.claude(v, tail: tail, now: Date())?.detail, "Running ls")
        v["status"] = "waiting"; v["waitingFor"] = "permission prompt"
        XCTAssertEqual(Agents.claude(v, tail: tail, now: Date())?.detail, "Allow Bash?")
        XCTAssertEqual(Agents.claude(v, tail: tail, now: Date())?.title, "shop")
        XCTAssertEqual(Agents.codex(tail: #"{"payload":{"type":"task_started"}}"#)?.0, .works)
        XCTAssertEqual(Agents.codex(tail: #"{"payload":{"type":"task_complete"}}"#)?.0, .done)
    }
    func testAntigravity() {
        let user = #"{"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE"}"#
        let tool = #"{"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","tool_calls":[{"name":"run_command","args":{"toolAction":"\"Listing files\""}}]}"#
        let end = #"{"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","content":"ok"}"#
        let system = #"{"source":"SYSTEM","type":"CHECKPOINT","status":"DONE"}"#
        XCTAssertEqual(Agents.antigravity(tail: user)?.1, "Thinking")
        XCTAssertEqual(Agents.antigravity(tail: user + "\n" + tool)?.1, "Listing files")
        XCTAssertEqual(Agents.antigravity(tail: tool + "\n" + end + "\n" + system)?.0, .done)
        XCTAssertNil(Agents.antigravity(tail: ""))
    }
    func testAgentNews() {
        func a(_ id: String, _ m: Agent.Mood) -> Agent { Agent(id: id, kind: .claude, mood: m, title: "shop", project: "", detail: "", since: Date(), pid: nil) }
        var n = AgentNews()
        XCTAssertEqual(n.look([a("1", .needs), a("2", .works)]).count, 0, "the first look is no news")
        XCTAssertEqual(n.look([a("1", .needs), a("2", .done)]).map(\.news), ["Claude has finished: shop"])
        XCTAssertEqual(n.look([a("1", .works), a("2", .done), a("3", .done)]).count, 0)
        XCTAssertEqual(n.look([a("1", .needs)]).map(\.news), ["Claude needs you: shop"])
    }
    func testBluetoothBattery() {
        let d = Data(#"{"SPBluetoothDataType":[{"device_connected":[{"Mouse":{}},{"Buds":{"device_batteryLevelLeft":"80%","device_batteryLevelRight":"70 %","device_batteryLevelCase":"5%"}}]}]}"#.utf8)
        XCTAssertEqual(bluetoothBattery(d, device: "Buds"), 70)
        XCTAssertNil(bluetoothBattery(d, device: "Mouse"))
        XCTAssertNil(bluetoothBattery(Data(), device: "Buds"))
    }
    func testSignals() {
        let a = Signals(plugged: false, battery: 0.21, saver: false, micOff: false, wifi: true)
        XCTAssertEqual(a.changes(to: a), [])
        var b = a; b.micOff = true; b.wifi = false
        XCTAssertEqual(a.changes(to: b), [.wifi(false), .mic(false)])
        b = a; b.battery = 0.2
        XCTAssertEqual(a.changes(to: b), [.low(0.2)])
        b.plugged = true
        XCTAssertEqual(a.changes(to: b), [.power(true)], "no warning while it charges")
        b = a; b.plugged = nil
        XCTAssertEqual(b.changes(to: a), [], "what was unknown is no change")
        var c = a; c.link = true; c.bluetooth = true; c.airdrop = "Off"
        XCTAssertEqual(a.changes(to: c), [])
        b = c; b.link = false
        XCTAssertEqual(c.changes(to: b), [.link(false)])
        b.wifi = false
        XCTAssertEqual(c.changes(to: b), [.wifi(false)], "no network without Wi-Fi goes without saying")
        XCTAssertEqual(b.changes(to: c), [.wifi(true), .link(true)])
        b = c; b.bluetooth = false; b.airdrop = "Everyone"
        XCTAssertEqual(c.changes(to: b), [.bluetooth(false), .airdrop("Everyone")])
    }
    func testFocusLog() {
        var f = FocusLog()
        XCTAssertNil(f.read("Filtering the log data"))
        XCTAssertNil(f.read(#"{"eventMessage":"Calculate DND state for snapshot: activeAssertionUUIDs=(\n    \"E8B65281\"\n)"}"#))
        XCTAssertEqual(f.read(#"{"eventMessage":"State was updated: reason=user action source=local"}"#), true)
        XCTAssertNil(f.read(#"{"eventMessage":"Calculate DND state for snapshot: activeAssertionUUIDs=(\n)"}"#))
        XCTAssertEqual(f.read(#"{"eventMessage":"State was updated: reason=user action source=local"}"#), false)
    }
    func testSongNames() {
        func n(_ t: String, _ a: String, _ b: Bool = true) -> [String] { let x = songNames(title: t, artist: a, browser: b); return [x.title, x.artist] }
        XCTAssertEqual(n("Katy Perry - Harleys In Hawaii (Official)", "KatyPerryVEVO"), ["Harleys In Hawaii", "Katy Perry"])
        XCTAssertEqual(n("Bindaas Video Song | Jailer 2 | Sun TV", "Sun TV"), ["Bindaas", "Sun TV"])
        XCTAssertEqual(n("Dum Maro Dum - Full Video Song | Hare Rama Hare Krishna | Asha Bhosle", "Saregama Music"), ["Dum Maro Dum", "Saregama Music"])
        XCTAssertEqual(n("JAILER - Hukum Lyric Video | Superstar Rajinikanth", "Sun TV"), ["Hukum", "JAILER"])
        XCTAssertEqual(n("OneRepublic - I Ain't Worried (From \"Top Gun\") [Official Music Video]", "OneRepublic"), ["I Ain't Worried", "OneRepublic"])
        XCTAssertEqual(n("Kesariya - Brahmastra | Ranbir Kapoor", "Sony Music India"), ["Kesariya", "Sony Music India"])
        XCTAssertEqual(n("Dheera Dheera 4K Video Song - Magadheera Movie", "Geetha Arts"), ["Dheera Dheera", "Geetha Arts"])
        XCTAssertEqual(n("Entammede Jimikki Kammal Official Video Song HD | Film", "Satyam Audios"), ["Entammede Jimikki Kammal", "Satyam Audios"])
        XCTAssertEqual(n("Love Song", "Sara Bareilles"), ["Love Song", "Sara Bareilles"])
        XCTAssertEqual(n("Yellow", "Coldplay - Topic"), ["Yellow", "Coldplay"])
        XCTAssertEqual(n("Yellow", "Coldplay", false), ["Yellow", "Coldplay"])
        XCTAssertEqual(n("Alan Walker - Faded", "NoCopyrightSounds"), ["Faded", "Alan Walker"])
        XCTAssertEqual(n("Here Comes The Sun - Remastered 2009", "The Beatles", false), ["Here Comes The Sun", "The Beatles"])
        XCTAssertEqual(n("Anti-Hero", "Taylor Swift", false), ["Anti-Hero", "Taylor Swift"])
        XCTAssertEqual(n("Faded | Lyrics", "Some Channel"), ["Faded", "Some Channel"])
        XCTAssertEqual(n("Clair de lune - Suite", "Debussy", false), ["Clair de lune - Suite", "Debussy"])
    }
    func testMenuGaps() {
        let notch = CGRect(x: 645, y: 0, width: 179, height: 32)
        func r(_ x: CGFloat, _ w: CGFloat) -> CGRect { CGRect(x: x, y: 0, width: w, height: 24) }
        var g = menuGaps([r(10, 30), r(40, 560), r(900, 30), r(1400, 60)], notch: notch)
        XCTAssertEqual([g.left, g.right], [39, 70])
        g = menuGaps([r(600, 60), r(820, 40)], notch: notch)
        XCTAssertEqual([g.left, g.right], [0, 0], "words right up to the notch")
    }
    func testSiteIcons() {
        let b = URL(string: "https://a.com/x/")!
        let h = #"<link rel="stylesheet" href="/s.css"><link rel="icon" href="/f.ico" sizes="16x16"><LINK REL='icon' HREF='img/96.png?a=1&amp;b=2' sizes='96x96'><link rel=mask-icon href=/m.svg><link rel="apple-touch-icon" href="//c.com/t.png">"#
        XCTAssertEqual(siteIcons(h, base: b).map(\.absoluteString), ["https://c.com/t.png", "https://a.com/x/img/96.png?a=1&b=2", "https://a.com/f.ico"])
        XCTAssertEqual(siteIcons("<p>none</p>", base: b), [])
    }
    func testSung() {
        let l = LyricLine(at: 10, text: String(repeating: "word ", count: 20))
        XCTAssertEqual(sungPart(line: l, next: 20, at: 10), 0)
        XCTAssertEqual(sungPart(line: l, next: 20, at: 19), 1, "all of it has come by before the next line")
        XCTAssertTrue(sungPart(line: l, next: 20, at: 15) > 0.4 && sungPart(line: l, next: 20, at: 15) < 0.7)
        XCTAssertEqual(sungPart(line: LyricLine(at: 10, text: "short"), next: 90, at: 14), 1, "it does not wait for the end of a long pause")
    }
    func testCovered() {
        let bar = CGRect(x: 600, y: 32, width: 260, height: 24)
        XCTAssertTrue(isCovered(bar, by: [CGRect(x: 0, y: 34, width: 1470, height: 860)]), "a large window")
        XCTAssertFalse(isCovered(bar, by: [CGRect(x: 0, y: 34, width: 590, height: 860)]), "one beside it")
        XCTAssertFalse(isCovered(bar, by: [CGRect(x: 0, y: 60, width: 1470, height: 800)]), "one below it")
        XCTAssertFalse(isCovered(bar, by: [CGRect(x: 0, y: 0, width: 1470, height: 33)]), "the menu bar")
        XCTAssertFalse(isCovered(bar, by: []))
    }
    func testRomanise() {
        for (a, b) in [("दम मारो दम", "dum maro dum"), ("धड़कन", "dhadkan"), ("प्यार", "pyaar"), ("तुम ही हो", "tum hi ho"), ("मेरे ज़िंदगी में", "mere zindagi mein"), ("आज रात", "aaj raat"), ("समझ", "samajh"), ("रहना", "rahna"), ("नहीं, yeah!", "nahin, yeah!"), ("मैं हूँ", "main hun")] { XCTAssertEqual(romanise(a), b) }
        for (a, b) in [("முன்பே வா", "munbe vaa"), ("வாத்தி", "vaathi"), ("வந்து", "vandhu"), ("காற்று", "kaatru"), ("ஒன்று", "ondru"), ("தமிழ்", "thamizh"), ("பட்டு", "pattu"), ("நான்", "naan"), ("கண்கள்", "kangal"), ("அச்சம்", "acham")] { XCTAssertEqual(romanise(a), b) }
        XCTAssertEqual(romanise("ధీర"), "dhira")
        XCTAssertEqual(romanise("മലരേ"), "മലരേ", "Malayalam stays")
    }
    func testLyricChoice() {
        func hit(_ n: String, _ l: String, _ d: Double) -> [String: Any] { ["trackName": n, "artistName": "", "albumName": "", "duration": d, "syncedLyrics": "[00:01]" + l] }
        func pick(_ raw: String, _ h: [[String: Any]]) -> String? { SongSearch(raw: raw, title: raw.components(separatedBy: " | ")[0], artist: "").choose(h, length: 200).timed.first?.text }
        XCTAssertEqual(pick("Malare | Premam", [hit("Malare", "malare ninne", 200), hit("Malare", "മലരേ നിന്നെ", 201)]), "മലരേ നിന്നെ")
        XCTAssertEqual(pick("Dum Maro Dum", [hit("Dum Maro Dum", "दम मारो दम मिट जाये ग़म", 200), hit("Dum Maro Dum", "Dum maaro dum mit jaaye gham", 202)]), "Dum maaro dum mit jaaye gham", "a person's spelling is better")
        XCTAssertEqual(pick("Dum Maro Dum", [hit("Dum Maro Dum", "दम मारो दम", 200), hit("Dum Maro Dum", "Nothing like the other words", 200)]), "dum maro dum")
        XCTAssertEqual(pick("Monica Tamil | Coolie", [hit("Monica", "मोनिका", 200), hit("Monica", "மோனிகா", 201)]), "monigaa")
        XCTAssertNil(pick("Dheera Malayalam", [hit("Dheera", "ధీర ధీర", 200)]), "not another language than the one named")
        XCTAssertNil(pick("Malare", [hit("Quite Another", "x", 200)]))
        XCTAssertNil(pick("Malare", [hit("Malare", "x", 300)]))
        XCTAssertNil(pick("Malare | Premam", [hit("Malar", "x", 300)]))
        XCTAssertEqual(SongSearch(raw: "Malare Full Video Song | Premam | HD", title: "Malare", artist: "Wunderbar Studios").asks, ["Malare Premam"])
    }
    func testContent() {
        let w = 100, h = 24
        var p = [UInt8](repeating: 30, count: w * h)
        XCTAssertFalse(hasContent(p, width: w), "plain")
        for x in 0..<w { p[3 * w + x] = 200 }
        XCTAssertFalse(hasContent(p, width: w), "the top edge of a window")
        for y in 0..<h { p[y * w + 50] = 120 }
        XCTAssertFalse(hasContent(p, width: w), "a dividing line")
        for x in stride(from: 10, to: 40, by: 4) { for y in 8..<16 { p[y * w + x] = 230 } }
        XCTAssertTrue(hasContent(p, width: w), "letters")
        XCTAssertFalse(hasContent((0..<(w * h)).map { UInt8($0 % w) }, width: w), "soft shading")
    }
    func testVersions() {
        func lrc(_ at: [Double], _ w: String) -> String { at.enumerated().map { String(format: "[%02d:%05.2f]", Int($1) / 60, $1.truncatingRemainder(dividingBy: 60)) + "\(w) \($0)" }.joined(separator: "\n") }
        func hit(_ d: Double, _ l: String) -> [String: Any] { ["trackName": "Malare", "artistName": "", "albumName": "", "duration": d, "syncedLyrics": l] }
        let right: [Double] = [10, 15, 22, 28, 37, 41, 50, 58], s = SongSearch(raw: "Malare", title: "Malare", artist: "")
        var r = s.choose([hit(200, lrc(right.map { $0 * 1.1 }, "x")), hit(200, lrc(right, "x")), hit(200, lrc(right.map { $0 + 0.2 }, "x"))], length: 200)
        XCTAssertEqual(r.timed[1].at, 15, accuracy: 0.3, "the odd one out loses")
        XCTAssertFalse(r.loose)
        r = s.choose([hit(200, lrc(right, "x")), hit(206, lrc(right.map { $0 + 6 }, "മലരേ"))], length: 200)
        XCTAssertEqual(r.timed[0].text, "മലരേ 0")
        XCTAssertEqual(r.timed[0].at, 10, accuracy: 0.05, "Malayalam words with the times that fit")
        XCTAssertTrue(s.choose([hit(205, lrc(right, "x"))], length: 200).loose)
        XCTAssertTrue(s.choose([hit(212, lrc(right, "x"))], length: 200).timed.isEmpty, "nothing speaks for it but the name")
        XCTAssertTrue(s.choose([hit(200, lrc(right + [290], "x"))], length: 200).timed.isEmpty, "words after the end")
    }
    func testSameName() {
        func hit(_ who: String, _ album: String, _ w: String, _ d: Double) -> [String: Any] { ["trackName": "Hukum", "artistName": who, "albumName": album, "duration": d, "syncedLyrics": "[00:01]" + w] }
        let s = SongSearch(raw: "Hukum - Lyric Video | Jailer | Rajinikanth | Anirudh, Nelson", title: "Hukum", artist: "Some Music")
        XCTAssertEqual(s.asks, ["Hukum Jailer", "Hukum Rajinikanth", "Hukum Anirudh Nelson"])
        XCTAssertEqual(s.choose([hit("Somebody", "Else", "wrong", 200), hit("Anirudh Ravichander", "", "by singer", 207)], length: 200).timed.first?.text, "by singer")
        XCTAssertEqual(s.choose([hit("Somebody", "", "wrong", 200), hit("X", "Jailer", "by film", 204)], length: 200).timed.first?.text, "by film")
        var long = hit("Anirudh", "", "second name", 200); long["trackName"] = "Hukum - Thalaivar Alappara"
        XCTAssertEqual(s.choose([long], length: 200).timed.first?.text, "second name")
        XCTAssertTrue(s.choose([hit("Somebody", "Else", "wrong", 206)], length: 200).timed.isEmpty, "only the name fits")
    }
    func testNamesBySound() {
        for (a, b) in [("Pramadhavanam", "Pramadavanam"), ("Harimuraleeravam", "Harimuraliravam"), ("Pon Veene", "Ponveene"), ("Anuraaga", "Anuraga Vilochananayi"), ("Thaarapadame", "Tharapadhame")] { XCTAssertTrue(sameName(a, b) >= 0.7, "\(a), \(b)") }
        for (a, b) in [("Malare", "Mazhaye"), ("Darshana", "Kesariya"), ("Uyire", "Uyirin Uyire"), ("Hukum", "Hukum Reloaded Again And Again")] { XCTAssertTrue(sameName(a, b) < 0.75, "\(a), \(b)") }
        func hit(_ n: String, _ who: String, _ album: String, _ w: String, _ d: Double) -> [String: Any] { ["trackName": n, "artistName": who, "albumName": album, "duration": d, "syncedLyrics": "[00:01]" + w] }
        // The clip from the film is a minute shorter than the song.
        var s = SongSearch(raw: "Thakilu Pukilu Video Song | 4K Remastered | Ravanaprabhu | Mohanlal | MG Sreekumar", title: "Thakilu Pukilu", artist: "Matinee Now")
        var r = s.choose([hit("Thakilu Pukilu", "M. G. Sreekumar", "", "yes", 342)], length: 285)
        XCTAssertEqual(r.timed.first?.text, "yes"); XCTAssertTrue(r.loose)
        // The film stands first.
        s = SongSearch(raw: "Ennu Ninte Moideen | Kannondu Chollanu Official Video Song HD", title: "Ennu Ninte Moideen", artist: "Satyam Audios")
        r = s.choose([hit("Mukkathe Penne", "Gopi Sundar", "Ennu Ninte Moideen", "other song", 230), hit("Kannondu Chollanu", "Shreya Ghoshal", "Ennu Ninte Moideen", "yes", 250)], length: 230)
        XCTAssertEqual(r.timed.first?.text, "yes")
    }
    func testNewer() {
        for (a, b) in [("0.2.0", "0.1.9"), ("0.10", "0.9.5"), ("1.0", "0.99"), ("0.2.0.1", "0.2")] { XCTAssertTrue(isNewer(a, than: b), a) }
        for (a, b) in [("0.2.0", "0.2.0"), ("0.2", "0.2.0"), ("0.1.9", "0.2"), ("0.3-beta", "0.2"), ("", "0.2"), ("-1", "0")] { XCTAssertFalse(isNewer(a, than: b), a) }
    }
    func testNoticeApp() {
        XCTAssertEqual(noticeApp("Script Editor, Notch test, Subtitle here, Text", title: "Notch test"), "Script Editor")
        XCTAssertEqual(noticeApp("Mail, Hello, there, Text", title: "Hello, there"), "Mail")
        XCTAssertEqual(noticeApp("Messages", title: ""), "Messages")
    }
    func testSenders() {
        XCTAssertEqual(messenger(name: "WhatsApp", site: "web.whatsapp.com"), "WhatsApp")
        XCTAssertEqual(messenger(name: "Google Chrome", site: "web.whatsapp.com"), "WhatsApp")
        XCTAssertNil(messenger(name: "YouTube", site: "www.youtube.com"))
        XCTAssertEqual(sender(app: "WhatsApp", title: "Anna Berg"), "Anna Berg")
        XCTAssertEqual(sender(app: "\u{200E}WhatsApp", title: "\u{2068}Anna\u{2069} (3 messages)"), "Anna")
        XCTAssertNil(sender(app: "WhatsApp", title: "WhatsApp"))
        XCTAssertNil(sender(app: "Calendar", title: "Lunch"))
        XCTAssertEqual(initials("Anna Karin Berg"), "AK")
        XCTAssertEqual(initials("🌸 Mum"), "M")
        XCTAssertEqual(initials("+91 98765 43210"), "")
        XCTAssertTrue(samePerson("José", "jose"))
        XCTAssertFalse(samePerson("Anna", "Anna Berg"))
        XCTAssertFalse(samePerson("", ""))
    }
    func testPlayerButtons() {
        XCTAssertEqual(PlayerCommand.play.fits("Pause keyboard shortcut k"), 2)
        XCTAssertEqual(PlayerCommand.play.fits("Play (k)"), 2)
        XCTAssertEqual(PlayerCommand.play.fits("Play"), 1)
        XCTAssertNil(PlayerCommand.play.fits("Play all"))
        XCTAssertNil(PlayerCommand.play.fits("Playlists"))
        XCTAssertEqual(PlayerCommand.next.fits("Next keyboard shortcut SHIFT+n"), 2)
        XCTAssertNil(PlayerCommand.next.fits("Next up"))
        XCTAssertEqual(PlayerCommand.previous.fits("Previous"), 1)
    }
    func testSameApp() {
        XCTAssertTrue(isSameApp("com.apple.Music", as: "com.apple.music"))
        XCTAssertTrue(isSameApp("com.google.Chrome", as: "com.google.Chrome.app.abc"))
        XCTAssertFalse(isSameApp("com.apple.Safari.WebApp.1", as: "com.apple.Safari"))
        XCTAssertFalse(isSameApp("com.apple.Safari.WebApp.1", as: "com.apple.Safari.WebApp.2"))
        XCTAssertFalse(isSameApp("", as: ""))
    }
    func testStoredNotice() throws {
        func made(_ r: [String: Any]) throws -> Data { try PropertyListSerialization.data(fromPropertyList: ["date": 100.0, "req": r] as [String: Any], format: .binary, options: 0) }
        let n = StoredNotice(try made(["titl": "Anna", "subt": "Family", "body": " Hello "]))
        XCTAssertEqual(n?.title, "Anna")
        XCTAssertEqual(n?.text, "Family · Hello")
        XCTAssertEqual(n?.at, Date(timeIntervalSinceReferenceDate: 100))
        XCTAssertEqual(StoredNotice(try made(["titl": ["KEY", "x"]]))?.title, "KEY")
        XCTAssertNil(StoredNotice(try made([:])))
        XCTAssertNil(StoredNotice(Data("x".utf8)))
    }
    func testCaptures() {
        XCTAssertTrue(isCapture("Screenshot 2026-12-30 at 10.00.00.png", own: nil))
        XCTAssertTrue(isCapture("Screen Recording 2026-12-30 at 10.00.00.mov", own: nil))
        XCTAssertTrue(isCapture("Shot 2026.png", own: "Shot"))
        XCTAssertFalse(isCapture("Screenshot notes.txt", own: nil))
        XCTAssertFalse(isCapture("holiday.png", own: ""))
        XCTAssertTrue(fromAirDrop("0081;65f1;sharingd;ABC"))
        XCTAssertFalse(fromAirDrop("0081;65f1;Safari;sharingd"))
    }
    func testScroll() {
        XCTAssertTrue(scrollStep(dx: 0, dy: -10, precise: true, inverted: true) > 0, "fingers up, natural scrolling")
        XCTAssertTrue(scrollStep(dx: 0, dy: 1, precise: false, inverted: false) > 0, "wheel up")
        XCTAssertTrue(scrollStep(dx: 10, dy: 1, precise: true, inverted: true) > 0, "fingers right")
    }
    func testPhoneRoutes() {
        XCTAssertEqual(Route.parse("GET /abc HTTP/1.1", token: "abc", files: 1), .page)
        XCTAssertEqual(Route.parse("GET /abc/0 HTTP/1.1", token: "abc", files: 1), .file(0))
        XCTAssertEqual(Route.parse("GET /abc/1 HTTP/1.1", token: "abc", files: 1), .refused)
        XCTAssertEqual(Route.parse("GET /xyz/0 HTTP/1.1", token: "abc", files: 1), .refused)
        XCTAssertEqual(Route.parse("POST /abc/up?name=..%2F..%2F.zshrc HTTP/1.1", token: "abc", files: 0), .upload("zshrc"))
        XCTAssertEqual(safeName("a/b\\c.txt"), "c.txt")
        XCTAssertEqual(safeName("..."), "File")
    }
}
