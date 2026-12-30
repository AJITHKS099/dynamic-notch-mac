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
        XCTAssertNil(MediaKey.decode(data1: 0x100A00), "play is not ours")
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
