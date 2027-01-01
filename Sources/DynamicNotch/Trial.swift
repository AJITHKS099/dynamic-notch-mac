import AppKit
import WebKit
import NotchCore
import SwiftUI

/// Checks that need a real Mac, run by `--trial`, and sample pictures, made by `--snapshot <folder>`.
@MainActor enum Trial {
    private static func wait(_ s: Double) {
        let end = Date().addingTimeInterval(s)
        while Date() < end {
            if let e = NSApp.nextEvent(matching: .any, until: min(end, Date().addingTimeInterval(0.02)), inMode: .default, dequeue: true) { NSApp.sendEvent(e) }
        }
    }

    static func run() -> Never {
        var bad = 0
        func check(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what); if !ok { bad += 1 } }
        NSApp.finishLaunching()
        Radio.asksBluetooth = false
        let i = Island(), m = i.model
        m.config.welcomed = true
        i.mouse = { CGPoint(x: 100, y: 100) }
        i.begin()
        wait(1)
        print(m.details)
        // The song that is really open on this Mac, all the way through.
        if let n = m.media.now {
            for _ in 0..<120 where m.media.lines.isEmpty && m.media.plain.isEmpty && m.media.search != "No lyrics found" { wait(0.1) }
            print("Open now: \(n.title) by \(n.artist), \(Int(n.duration)) s: \(m.media.lines.count) timed lines, \(m.media.plain.count) letters without times, loose \(m.media.loose), \(m.media.search)")
        } else { print("Open now: nothing") }
        check(i.panel.isVisible && i.panel.level.rawValue > 25, "the window is up, above the menu bar")
        check(abs(i.panel.frame.maxY - m.place.screen.maxY) < 0.5 && abs(i.panel.frame.midX - m.place.notchRect.midX) < 0.5, "it sits on the notch")
        check(m.body == m.rest && i.panel.ignoresMouseEvents, "at rest it has the notch's size and lets clicks through")

        i.show(Hud(kind: .volume, level: 0.5))
        wait(0.5)
        check(m.body == m.place.wide, "volume widens it sideways only")
        wait(1.8)
        check(m.body == m.rest, "and it goes back")
        let calm = Signals(plugged: false, battery: 0.5, saver: false, micOff: false, wifi: true)
        i.heard(calm)
        i.focus(true)
        check(m.hud?.kind == .focus && m.hud?.text == "On", "Do Not Disturb shows beside the notch")
        i.focus(false)
        check(m.hud?.text == "Off", "and that it is off again")
        var charged = calm; charged.plugged = true
        i.heard(charged)
        check(m.hud?.kind == .power, "so does the charger")
        var net = calm; (net.link, net.bluetooth, net.airdrop) = (true, true, "Everyone")
        i.heard(net)
        var lost = net; lost.link = false
        i.heard(lost); check(m.hud == Hud(kind: .wifi, muted: true, text: "Disconnected", link: true), "a lost network shows")
        i.heard(net); check(m.hud == Hud(kind: .wifi, text: "Connected", link: true), "and a new one")
        var tooth = net; tooth.bluetooth = false
        i.heard(tooth); check(m.hud?.kind == .bluetooth && m.hud?.text == "Off", "so does Bluetooth")
        i.heard(net)
        var senders = net; senders.airdrop = "Contacts"
        i.heard(senders); check(m.hud?.kind == .airdrop && m.hud?.text == "Contacts", "and who may send by AirDrop")
        i.heard(calm)
        AirDropWatch.shared.heard(true); check(m.hud?.text == "Sent", "and that something was sent")
        wait(0.8)
        let real = Signals.read()
        print("Signals now: \(real)")
        wait(2.8)
        // Whatever is tried here is put back.
        let (loud, quiet, bright) = (Sound.out.level, Sound.out.isMuted, Brightness.level)
        func restore() { if let l = loud { Sound.out.set(l); Sound.out.mute(quiet) }; if let b = bright { Brightness.set(b) } }
        if Sound.out.settable {
            Sound.out.set(0.5)
            i.key(.volumeUp, fine: false)
            check(abs((Sound.out.level ?? 0) - 9.0 / 16) < 0.03 && m.hud?.kind == .volume, "the volume really changes")
            i.key(.mute, fine: false)
            check(m.hud?.muted == Sound.out.isMuted, "mute shows")
            i.key(.mute, fine: false)
            Sound.out.set(0.5)
        } else { print("SKIP this Mac has no volume to set") }
        if let b = Brightness.level {
            i.key(.brightnessDown, fine: false)
            check((Brightness.level ?? 1) < b || b == 0, "the brightness really changes")
            Brightness.set(b)
        } else { print("SKIP this Mac has no built-in screen") }
        if m.allowed {
            wait(2)
            func post(_ key: Int, _ down: Bool) {
                NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00), timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: key << 16 | (down ? 0xA00 : 0xB00), data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
            }
            var got: [MediaKey] = []
            let k = KeyTap.shared, (old, takes) = (k.onKey, k.takes)
            k.takes = { _ in true }
            k.onKey = { x, f in got.append(x); old(x, f) }
            post(0, true); post(0, false); post(1, true); post(1, false)
            wait(0.6)
            check(got == [.volumeUp, .volumeDown], "volume keys are caught: \(got)")
            // Next and previous stay with macOS unless the player turns them away. Nothing is really skipped here.
            let playing = m.media.now
            (got, k.takes, k.onKey) = ([], takes, { x, _ in got.append(x) })
            m.media.now = Media.Now(title: "x", duration: 100, playing: true, next: false, previous: true)
            check(k.takes(.next) && k.takes(.fast) && !k.takes(.previous), "a single video needs help with next only")
            post(17, true); post(17, false)
            wait(0.4)
            check(got == [.next], "the next key is caught then: \(got)")
            m.media.now?.next = true
            check(!k.takes(.next) && !k.takes(.rewind), "a playlist gets the keys itself")
            m.media.now = playing
            (k.onKey, k.takes) = (old, takes)
            // The same kind of event that three fingers on a trackpad cause.
            if let e = CGEvent(source: nil) {
                e.type = CGEventType(rawValue: 30)!
                for (f, v) in [(110, 23), (123, 1), (132, 1)] as [(UInt32, Int64)] { e.setIntegerValueField(CGEventField(rawValue: f)!, value: v) }
                e.post(tap: .cgSessionEventTap)
                wait(0.3)
                check(i.panel.alphaValue == 0, "an imitation swipe event hides it")
                e.setIntegerValueField(CGEventField(rawValue: 132)!, value: 4)
                e.post(tap: .cgSessionEventTap)
                wait(0.9)
                check(i.panel.alphaValue == 1, "and its end brings it back")
            }
        } else { print("SKIP no accessibility permission here, so keys are not caught") }

        let hears = m.config.messages
        m.config.messages = true
        // The brightness of the check before is still on show, and goes first.
        for _ in 0..<30 where m.hud != nil { wait(0.1) }
        m.media.read(["chime": true, "name": "YouTube", "site": "www.youtube.com", "bundle": "x"])
        check(m.notice == nil, "a short sound of another app is no message")
        m.media.read(["chime": true, "name": "WhatsApp", "site": "web.whatsapp.com", "bundle": "x"])
        wait(0.4)
        check(m.notice?.app == "WhatsApp" && m.notice?.count == 1 && m.body == m.place.wide, "the sound of a message widens the notch to both sides")
        i.unread.badge = { $0 == "WhatsApp" ? 53 : nil }
        m.media.read(["chime": true, "name": "WhatsApp", "site": "web.whatsapp.com", "bundle": "x"])
        check(m.notice?.count == 53, "with the app's own number when it has one")
        i.unread.badge = { _ in nil }
        check(i.unread.count("WhatsApp") == 2, "or else what has come so far")
        i.unread.opened("WhatsApp")
        check(i.unread.arrived("WhatsApp") == 1, "which starts anew once the app was opened")
        i.unread.badge = Unread.dock
        wait(6.5)
        check(m.notice == nil, "and it goes again")
        m.config.messages = hears

        m.tab = .controls
        if m.allowed {
            m.config.messages = true
            wait(1.5)
            func post(_ t: String) { let p = Process(); (p.executableURL, p.arguments) = (URL(fileURLWithPath: "/usr/bin/osascript"), ["-e", "display notification \"Only a check\" with title \"\(t)\""]); try? p.run() }
            post("Trial of the notch")
            for _ in 0..<40 where m.notice == nil { wait(0.1) }
            if m.notice == nil { print("SKIP no banner came, perhaps because of Do Not Disturb") } else {
                check(m.notice?.text == "Trial of the notch" && m.notice?.detail == "Only a check", "a notification comes out of the notch")
                wait(0.3)
                let far = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).filter { ($0["kCGWindowOwnerName"] as? String)?.contains("Notification") == true && $0["kCGWindowLayer"] as? Int ?? 0 > 0 }.compactMap { ($0["kCGWindowBounds"] as? [String: Double])?["X"] }
                check(!far.isEmpty && far.allSatisfy { $0 >= m.place.screen.maxX }, "and macOS' own banner is out of sight: \(far)")
                wait(7)
                // Broken on purpose, in the two ways that a new macOS or a fault here could bring.
                func atHome() -> Bool { (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).contains { ($0["kCGWindowOwnerName"] as? String)?.contains("Notification") == true && $0["kCGWindowLayer"] as? Int ?? 0 > 0 && ($0["kCGWindowBounds"] as? [String: Double])?["X"] == 0 } }
                for (how, what) in [(NoticeWatch.Pretend.unreadable, "cannot be read"), (.deaf, "is not shown by the notch")] {
                    i.notices.pretend = how
                    post("Broken on purpose")
                    wait(2.2)
                    check(atHome() && m.notice == nil, "a message that \(what) stays with macOS")
                    wait(6)
                }
                check(!i.notices.gaveUp, "two faults are not the end")
                post("Broken on purpose, again"); wait(2.2)
                check(i.notices.gaveUp && atHome(), "after three it leaves banners to macOS")
                i.notices.pretend = .nothing
                wait(6)
            }
            m.config.messages = false
            wait(1.2)
        }
        i.setOpen(true)
        i.mouse = { CGPoint(x: m.place.screen.midX, y: m.place.screen.maxY - 60) }
        wait(0.8)
        func pads(_ v: NSView) -> [Grip.Pad] { (v as? Grip.Pad).map { [$0] } ?? v.subviews.flatMap(pads) }
        for p in i.panel.contentView.map(pads) ?? [] {
            func level() -> Double { p.name == "Sound" ? Sound.out.level ?? -1 : Brightness.level ?? -1 }
            func click(_ x: Double) -> NSEvent { NSEvent.mouseEvent(with: .leftMouseDown, location: p.convert(CGPoint(x: p.bounds.width * x, y: p.bounds.height * x), to: nil), modifierFlags: [], timestamp: 0, windowNumber: i.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
            // Through the window, so that anything lying on top would show.
            i.panel.sendEvent(click(0.5))
            wait(0.8)
            let a = level()
            check(abs(a - 0.5) < 0.06, "\(p.name): a click in the middle sets one half (\(a))")
            if let c = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 5, wheel2: 0, wheel3: 0), let e = NSEvent(cgEvent: c) {
                p.scrollWheel(with: e)
                wait(0.8)
                let up = scrollStep(dx: 0, dy: e.scrollingDeltaY, precise: e.hasPreciseScrollingDeltas, inverted: e.isDirectionInvertedFromDevice) > 0
                check(up ? level() > a + 0.01 : level() < a - 0.01, "\(p.name): scrolling moves it (\(a) to \(level()))")
            }
        }
        check(pads(i.panel.contentView!).count == (Sound.out.settable ? 1 : 0) + (Brightness.level != nil ? 1 : 0), "a slider for each thing that can be set")
        restore()
        if !m.allowed, Sound.out.settable {
            i.setOpen(false); wait(1.5)
            Sound.out.set(0.3); wait(0.6); Sound.out.set(0.4); wait(0.5)
            check(m.hud?.kind == .volume, "a volume change shows even without the permission")
            Brightness.set(0.6); wait(1); Brightness.set(0.7); wait(0.5)
            check(m.hud?.kind == .brightness, "and so does the brightness")
            restore(); wait(2); i.setOpen(true); wait(0.5)
        }
        let off = m.calls.muted
        m.calls.look()
        let was = m.calls.muted
        m.calls.toggleMute(); wait(0.3); m.calls.look()
        check(m.calls.muted != was, "the microphone switches (was \(off))")
        m.calls.toggleMute(); wait(0.3); m.calls.look()
        check(m.calls.muted == was, "and back")
        wait(0.5)
        i.sign(.swipe(.began))
        check(i.panel.alphaValue == 0 && !m.open, "a swipe hides it in the same moment")
        wait(1.2)
        check(i.panel.alphaValue == 0, "it stays away while the fingers are down")
        i.sign(.swipe(.ended))
        i.mouse = { CGPoint(x: 100, y: 100) }
        wait(0.9)
        check(i.panel.alphaValue == 1 && m.body == m.rest, "and comes back at rest")

        i.mouse = { CGPoint(x: m.place.screen.midX, y: m.place.screen.maxY - 5) }
        i.track()
        wait(0.6)
        check(m.open && !i.panel.ignoresMouseEvents, "the mouse opens it")
        i.mouse = { CGPoint(x: 100, y: 100) }
        wait(0.7)
        check(!m.open && i.panel.ignoresMouseEvents, "and leaving closes it")
        // Set once a second from what is on show, so it is set again right before.
        i.mouse = { CGPoint(x: m.place.screen.midX, y: m.place.screen.maxY - 5) }
        m.full = true; i.track()
        for _ in 0..<12 { m.full = true; wait(0.05) }
        check(m.open, "it opens over a fullscreen app too")
        i.mouse = { CGPoint(x: 100, y: 100) }
        wait(0.7)
        m.full = Spaces.fullscreen
        check(!m.open, "and closes there")

        do {
            let w = NSWindow(contentRect: CGRect(x: 60, y: 60, width: 300, height: 120), styleMask: [.titled], backing: .buffered, defer: false), page = WKWebView(frame: CGRect(x: 0, y: 0, width: 300, height: 120))
            w.isReleasedWhenClosed = false
            w.contentView = page
            page.loadHTMLString("<button>Play all</button><button>Play</button><button aria-label='Play keyboard shortcut k' onclick=\"document.title='play'\">x</button><a href='#' role=button aria-label='Next keyboard shortcut SHIFT+n' onclick=\"document.title='next'\">y</a>", baseURL: nil)
            w.orderFrontRegardless(); wait(1.5)
            for (c, t) in [(PlayerCommand.play, "play"), (.next, "next")] {
                var ok: Bool?
                DispatchQueue.global().async { let r = Remote.page(c, [getpid()]); DispatchQueue.main.async { ok = r } }
                for _ in 0..<60 where ok == nil { wait(0.1) }
                wait(0.3)
                if ok == true { check(page.title == t, "the page's own \(t) button is pressed (\(page.title ?? ""))") } else { print("SKIP the page's buttons cannot be reached here (\(ok.map { "\($0)" } ?? "no answer"))") }
            }
            w.close()
        }

        // What runs comes first, and the page that was chosen comes back after it.
        func hover(_ on: Bool) { i.mouse = on ? { CGPoint(x: m.place.screen.midX, y: m.place.screen.maxY - 5) } : { CGPoint(x: 100, y: 100) }; if on { i.track() }; wait(0.6) }
        let song = m.media.now
        m.letter = nil; m.tab = .web; m.media.now = nil
        hover(true); check(m.open && m.tab == .web, "with nothing running it opens where it was left"); hover(false)
        m.media.now = Media.Now(title: "x", artist: "y", duration: 100, elapsed: 1, at: Date(), playing: true)
        hover(true); check(m.tab == .music, "with a song it opens on the music"); hover(false)
        m.widgets.timerEnd = Date().addingTimeInterval(300)
        hover(true); check(m.tab == .widgets && m.timerSide, "with a timer it opens on the timer"); hover(false)
        // Over fullscreen apps too, but the song not over its own player.
        m.media.now = Media.Now(title: "x", artist: "y", app: "test.player", duration: 100, elapsed: 1, at: Date(), playing: true)
        (m.full, m.fullApp) = (true, "test.other")
        check(m.sides.left > 0 && m.sides.right > 0 && m.song, "song and timer show over another app in fullscreen")
        m.fullApp = "test.player"
        check(!m.song && m.sides.right > 0, "over the player only the timer does")
        m.widgets.timerEnd = nil
        check(m.side == 0, "and without one nothing")
        let asks = m.config.messages; m.config.messages = true
        m.media.read(["chime": true, "name": "WhatsApp", "site": "web.whatsapp.com", "bundle": "test.player"])
        check(m.notice == nil && m.letter == nil, "a message does not show over its own app either")
        m.config.messages = asks
        (m.full, m.fullApp) = (Spaces.fullscreen, "")
        m.widgets.timerEnd = nil; m.media.now = nil
        check(m.config.tab == .web, "neither is remembered as chosen")
        m.media.now = nil
        hover(true); check(m.tab == .web, "and afterwards the chosen page is back"); hover(false)

        // Notification Center's store, made up, with the columns that are read.
        let box = Store.dir.appendingPathComponent("box.db"), hears2 = m.config.messages
        try? FileManager.default.removeItem(at: box)
        func stored(_ title: String, _ body: String) -> String { (try! PropertyListSerialization.data(fromPropertyList: ["date": Date().timeIntervalSinceReferenceDate, "req": ["titl": title, "body": body]] as [String: Any], format: .binary, options: 0)).map { String(format: "%02x", $0) }.joined() }
        let sq = Process()
        (sq.executableURL, sq.arguments) = (URL(fileURLWithPath: "/usr/bin/sqlite3"), [box.path, "CREATE TABLE app(app_id INTEGER PRIMARY KEY, identifier VARCHAR); CREATE TABLE record(rec_id INTEGER PRIMARY KEY, app_id INTEGER, data BLOB); INSERT INTO app VALUES(1,'test.chat'),(2,'test.other'); INSERT INTO record VALUES(1,1,x'\(stored("Old", "old"))'),(2,1,x'\(stored("Anna Berg", "Are you coming tonight?"))'),(3,2,x'\(stored("Somebody", "else"))');"])
        try? sq.run(); sq.waitUntilExit()
        (i.mailbox, m.config.messages) = (box, true)
        for _ in 0..<80 where m.notice != nil || m.hud != nil { wait(0.1) }
        m.media.read(["chime": true, "name": "WhatsApp", "site": "web.whatsapp.com", "bundle": "test.chat"])
        check(m.letter?.title == "WhatsApp" && m.letter?.text == "New message", "a message without words says so")
        wait(1.2)
        check(m.letter?.title == "Anna Berg" && m.letter?.text == "New message" && m.letter?.from == "Anna Berg", "who wrote comes from Notification Center")
        hover(true); check(m.open && m.reading && m.notice == nil, "the mouse finds the message first")
        wait(Letter.shown)
        check(m.open && !m.reading && m.tab == .web, "and the usual page after a few seconds")
        hover(false)
        hover(true); check(!m.reading && m.letter == nil, "it is shown once, and not at the next visit"); hover(false)
        m.letter = Letter(app: "WhatsApp", title: "Anna Berg", text: "New message")
        m.notice = Notice(text: "WhatsApp", app: "WhatsApp", count: 1, bare: true)
        i.putAway("Notes"); check(m.letter != nil && m.notice != nil, "opening another app leaves it")
        i.putAway("WhatsApp"); wait(0.5); check(m.letter == nil && m.notice == nil, "opening its own app puts it away")
        m.letter = Letter(app: "WhatsApp", title: "Anna Berg", text: "New message")
        hover(true)
        // The hand is on the words, and the closed message is still there.
        m.notice = Notice(text: "Anna Berg", detail: "Hello", app: "WhatsApp", count: 1)
        i.mouse = { CGPoint(x: m.place.screen.midX, y: m.place.screen.maxY - 60) }
        i.openLetter(); wait(0.6); check(!m.open && m.letter == nil && m.notice == nil, "a click on it closes the notch and is done with it"); hover(false)
        (i.mailbox, m.config.messages) = (Mailbox.usual, hears2)
        for _ in 0..<80 where m.notice != nil { wait(0.1) }
        m.media.now = song

        var words: [LyricLine] = [], end = false
        Task {
            let n = songNames(title: "Katy Perry - Harleys In Hawaii (Official)", artist: "KatyPerryVEVO", browser: true)
            words = (try? await Media.lyrics(SongSearch(raw: "Katy Perry - Harleys In Hawaii (Official)", title: n.title, artist: n.artist), 194))?.0 ?? []
            end = true
        }
        for _ in 0..<80 where !end { wait(0.1) }
        check(words.count > 20, "lyrics are found for a video in a browser (\(words.count) lines)")
        m.config.lyrics = true
        i.setOpen(false)
        m.media.now = Media.Now(title: "x", artist: "y", duration: 100, elapsed: 1, at: Date(), playing: true)
        m.media.lines = [LyricLine(at: 0, text: "la")]
        if !Spaces.fullscreen {
            let n = m.place.notchRect, w = NSWindow(contentRect: CGRect(x: n.minX, y: n.minY - 200, width: 300, height: 190), styleMask: [.borderless], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            // Above all others, so that only this one counts.
            w.level = .floating
            w.level = .normal
            w.backgroundColor = .darkGray
            w.setFrame(CGRect(x: n.midX - 300, y: n.minY - 300, width: 600, height: 300), display: true)
            w.orderFrontRegardless(); wait(3.6)
            if Behind.allowed { check(!m.covered && m.singing, "the lyrics stay over a plain part of a window") } else { check(m.covered, "the lyrics fold away over a window"); print("SKIP no Screen Recording permission, so plain areas cannot be told from text") }
            let l = NSTextField(labelWithString: "Some words in a window that matter and must stay readable")
            (l.font, l.textColor) = (.systemFont(ofSize: 13), .white)
            l.frame = CGRect(x: 120, y: 274, width: 400, height: 18)
            w.contentView?.addSubview(l); wait(2)
            check(m.covered && !m.singing, "they fold away over text")
            w.close(); wait(1.2)
            print("Without that window: \(m.covered ? "folded, another window is there" : "lyrics show")")
        } else { print("SKIP a fullscreen app is on show, so the lyrics are hidden anyway") }
        m.config.lyrics = false
        do {
            let f = Media(), t = Date()
            f.read(["title": "Song", "artist": "Me", "elapsed": 5.0, "at": t.timeIntervalSince1970, "playing": true, "far": true])
            f.seek(50)
            check(f.now?.far == true && f.now?.elapsed == 5, "music beside another player shows, and its place is not moved in vain")
            var pressed: [PlayerCommand] = []
            f.remote = { c, b, done in if b == "test.player" { pressed.append(c) }; done(true) }
            f.read(["title": "Song", "artist": "Me", "playing": false, "far": true, "app": "test.player"])
            check(f.resting, "a pause shows for a moment")
            f.command(2); f.next(); f.previous()
            check(pressed == [.play, .next, .previous] && Media.helpsPlay && Media.helps(true), "its buttons and the keyboard go to the music, not to the message")
            f.read(["title": "", "playing": false, "far": true])
            check(Media.helpsPlay, "and with no music the play key does not repeat the message")
            f.read(["title": "Song", "artist": "Me", "playing": true, "app": "test.player"])
            check(!Media.helpsPlay && !f.resting, "otherwise macOS keeps its play key")
            f.read(["title": "Song", "artist": "Me", "playing": false, "app": "test.player"]); wait(2.5)
            check(!f.resting, "the sign for the pause goes again")
            m.media.now = m.media.now
            f.now = Media.Now(title: "Trial", artist: "Me", duration: 200, elapsed: 30, at: t, playing: true)
            f.syncs.add(Sync(song: Syncs.key("Trial", "Me", 200), title: "Trial", artist: "Me", shift: 0, lines: [LyricLine(at: 10, text: "a"), LyricLine(at: 20, text: "b")]))
            f.read(["title": "Trial", "artist": "Me", "duration": 200.4, "elapsed": 30.0, "at": t.timeIntervalSince1970, "playing": true])
            check(f.lines.map(\.at) == [10, 20], "a song in the log needs no search")
            f.sync(line: 1, at: t)
            check(abs(f.lines[1].at - 29.75) < 0.01 && abs(f.lines[0].at - 19.75) < 0.01, "a sync moves all lines alike: \(f.lines.map(\.at))")
            check(abs((Syncs().latest("Trial", "Me", 200)?.shift ?? 0) - 9.75) < 0.01 && Syncs().latest("Trial", "Me", 230) == nil, "it is remembered after a restart, for this recording only")
            f.forget(f.syncs.all[0])
            check(f.lines.map(\.at) == [10, 20], "taking it back restores the times")
        }
        let done = Agent(id: "x", kind: .codex, mood: .done, title: "", project: "", detail: "", since: Date(), pid: nil)
        m.putAway([done])
        var again = done; again.mood = .needs
        check(m.shown([done]).isEmpty && m.shown([again]).count == 1, "a removed agent message stays away until something new happens")

        wait(1)
        check(m.media.works, "the music reader runs inside perl")

        let dir = Store.dir.appendingPathComponent("trial")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let a = dir.appendingPathComponent("Größe 1.bin"), bytes = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        try? bytes.write(to: a)
        var received: URL?
        let z0 = dir.appendingPathComponent("other.png")
        m.phone.got = { received = $0 }
        m.phone.start([a])
        wait(1)
        if let u = m.phone.url.flatMap(URL.init(string:)) {
            var page = "", file = Data(), refused = 0, sent = 0, done = false
            Task {
                page = String(decoding: (try? await URLSession.shared.data(from: u).0) ?? Data(), as: UTF8.self)
                file = (try? await URLSession.shared.data(from: u.appendingPathComponent("0")).0) ?? Data()
                refused = ((try? await URLSession.shared.data(from: u.deletingLastPathComponent().appendingPathComponent("nope")).1) as? HTTPURLResponse)?.statusCode ?? 0
                var r = URLRequest(url: URL(string: u.absoluteString + "/up?name=notch-trial.bin")!)
                r.httpMethod = "POST"
                sent = ((try? await URLSession.shared.upload(for: r, from: bytes).1) as? HTTPURLResponse)?.statusCode ?? 0
                done = true
            }
            for _ in 0..<100 where !done { wait(0.1) }
            wait(0.2)
            check(page.contains("Größe 1.bin"), "the phone sees the file list")
            check(file == bytes, "and gets the file whole")
            check(refused == 404, "a wrong address gets nothing")
            check(sent == 200 && received.flatMap { try? Data(contentsOf: $0) } == bytes, "a file from the phone arrives whole")
            if let r = received { try? FileManager.default.removeItem(at: r) }
        } else { check(false, "the phone page starts: \(m.phone.note)") }
        m.phone.stop()
        if let z = ShelfPage.pack([a, a], dir) {
            let p = Process()
            (p.executableURL, p.arguments) = (URL(fileURLWithPath: "/usr/bin/unzip"), ["-tq", z.path])
            try? p.run(); p.waitUntilExit()
            check(p.terminationStatus == 0, "the ZIP is sound")
        } else { check(false, "the ZIP is made") }

        let c = Catcher(), drop = dir.appendingPathComponent("drop")
        try? FileManager.default.removeItem(at: drop)
        try? FileManager.default.createDirectory(at: drop, withIntermediateDirectories: true)
        var caught: [String] = []
        c.got = { caught.append($0.lastPathComponent) }
        try? bytes.write(to: drop.appendingPathComponent("Screenshot old.png"))
        c.look([drop]); wait(0.3)
        for n in ["Screenshot 1.png", "Screen Recording 1.mov", "holiday.png", "from phone.heic"] { try? Data("x".utf8).write(to: drop.appendingPathComponent(n)) }
        let mark = "0081;65f;sharingd;ABC"
        setxattr(drop.appendingPathComponent("from phone.heic").path, "com.apple.quarantine", mark, mark.utf8.count, 0, 0)
        c.look([drop]); wait(0.3)
        check(caught.sorted() == ["Screen Recording 1.mov", "Screenshot 1.png", "from phone.heic"], "new captures and AirDrop files are caught, others are not: \(caught)")
        let shot = drop.appendingPathComponent("Screenshot 1.png"), film = drop.appendingPathComponent("Screen Recording 1.mov"), phone = drop.appendingPathComponent("from phone.heic")
        (m.config.shelf, m.config.clips) = ([], [])
        for f in [shot, film, phone, shot] { m.caught(f) }
        check(m.config.clips.map { $0.files } == [[shot]] && m.config.shelf == [phone, film], "a screenshot goes to the clipboard tab, the rest to the shelf")
        check((Clips.parcel(m.config.clips[0]).first as? NSURL)?.path == shot.path && Clips.parcel(Clip(kind: .text, text: "hi")).first as? NSString == "hi", "both can be dragged out")
        m.clips.remove(m.config.clips[0], m)
        check(m.config.clips.isEmpty && FileManager.default.fileExists(atPath: shot.path), "removing its card leaves the screenshot's file alone")
        var icons: [String: CGFloat] = [:], left = Config().sites.count
        for s in Config().sites { Task { if let i = await SiteIcons.fetch(URL(string: s.url)!) { icons[s.name] = i.1.representations.map { CGFloat($0.pixelsWide) }.max() ?? 0 }; left -= 1 } }
        for _ in 0..<150 where left > 0 { wait(0.1) }
        check(icons.count == Config().sites.count, "the sites' own icons are found: \(icons)")
        check(NSImage(named: NSImage.bluetoothTemplateName) != nil, "macOS has the Bluetooth sign")
        m.config.shelf = []
        m.shelve(a); m.shelve(z0); m.shelve(a)
        check(m.config.shelf == [a, z0], "the shelf keeps the newest first and nothing twice")

        if Login.target == nil {
            try? Login.set(true)
            check(Login.target == Bundle.main.bundlePath, "it can be set to start with the Mac")
            try? Login.set(false)
            check(!Login.on, "and not to")
        } else { print("Starts with the Mac: \(Login.target!)") }
        m.config.todos = [Todo(text: "x")]
        m.saveNow()
        check(Store.load() == m.config, "settings survive a restart")
        try? Data(#"{"clock24":true,"sites":5}"#.utf8).write(to: Store.dir.appendingPathComponent("settings.json"))
        check(Store.load().clock24 && Store.load().sites.count == 4, "a damaged entry does not lose the rest")
        let s = StatsReader(); _ = s.read(); wait(0.5)
        let r = s.read()
        check(r.memory > 0.05 && r.memory < 1 && r.disk > 0, "stats: \(r)")
        check(r.chip.map { $0 > 15 && $0 < 115 } == true, "the chip's temperature is read: \(r.chip ?? -1)")
        var u = rusage(); getrusage(RUSAGE_SELF, &u)
        let c0 = Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
        wait(5)
        getrusage(RUSAGE_SELF, &u)
        let c1 = Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
        print(String(format: "At rest: %.2f%% of one core (with the trial's own loop), %.0f MB at most", (c1 - c0) / 5 * 100, Double(u.ru_maxrss) / 1e6))
        restore()
        m.media.stop()
        print(bad == 0 ? "ALL GOOD" : "\(bad) FAILED")
        exit(bad == 0 ? 0 : 1)
    }

    static func pictures(_ dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSApp.finishLaunching()
        let i = Island(sample: true), m = i.model
        // The size of an M2 Air's notch, for a Mac without one.
        if !m.place.real {
            let s = m.place.screen, w = 185.0
            m.place = NotchPlace(screen: s, topInset: 32, left: CGRect(x: 0, y: 0, width: s.midX - w / 2, height: 32), right: CGRect(x: s.midX + w / 2, y: 0, width: 100, height: 32))
        }
        m.allowed = true
        i.panel.orderFrontRegardless()
        func shot(_ name: String, after: Double = 0.9) {
            wait(after)
            guard let v = i.panel.contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: r)
            let b = v.bounds, out = NSImage(size: b.size, flipped: false) { _ in
                NSGradient(colors: [.systemIndigo, .systemOrange])!.draw(in: b, angle: -60)
                NSColor.white.withAlphaComponent(0.75).setFill()
                CGRect(x: 0, y: b.maxY - 32, width: b.width, height: 32).fill()
                r.draw(in: b, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
                // The camera's own black, in dark blue to tell it apart.
                NSColor(red: 0.1, green: 0.1, blue: 0.4, alpha: 1).setFill()
                let n = m.place.notch
                NSBezierPath(roundedRect: CGRect(x: b.midX - n.width / 2, y: b.maxY - n.height, width: n.width, height: n.height + 20), xRadius: 9, yRadius: 9).fill()
                return true
            }
            if let t = out.tiffRepresentation, let p = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) { try? p.write(to: dir.appendingPathComponent(name + ".png")) }
        }
        shot("01-rest")
        m.gaps = (50, 44); m.media.now = Media.Now(title: "Harleys In Hawaii", artist: "Katy Perry", duration: 9, playing: true); shot("30-tight"); m.gaps = (20, 300); shot("31-no-left"); m.gaps = nil; m.media.now = nil
        wait(1)
        for (n, t) in [("a", 0.04), ("b", 0.04), ("c", 0.06)] { if n == "a" { i.show(Hud(kind: .volume, level: 0.62)) }; shot("40-out-" + n, after: t) }
        shot("02-volume", after: 0.5)
        wait(0.45)
        for n in ["a", "b", "c"] { shot("41-in-" + n, after: 0.05) }
        m.hud = Hud(kind: .volume, level: 0.62); shot("02-volume")
        m.hud = Hud(kind: .volume, level: 0.4, muted: true); shot("03-muted")
        m.hud = Hud(kind: .brightness, level: 1); shot("04-brightness")
        for (n, h) in [("focus", Hud(kind: .focus, text: "On")), ("charging", Hud(kind: .power, level: 0.64)), ("headphones", Hud(kind: .headphones, level: 0.8)), ("connected", Hud(kind: .headphones, text: "Connected")), ("mic", Hud(kind: .mic, muted: true, text: "Off")), ("unplugged", Hud(kind: .power, muted: true, text: "Unplugged"))] { m.hud = h; shot("20-" + n) }
        let chat = NSWorkspace.shared.icon(forFile: "/System/Applications/Messages.app")
        m.hud = nil; m.notice = Notice(text: "WhatsApp", icon: chat, app: "WhatsApp", count: 53, bare: true); shot("26-count")
        m.media.now = Media.Now(title: "Neon Harbor", artist: "Kavi Rao", duration: 9, playing: true); shot("27-count-song"); m.media.now = nil
        m.notice = Notice(text: "Anna Berg", detail: "Are you coming tonight?", icon: chat, from: "Anna Berg", app: "Messages", count: 3); shot("28-count-words")
        m.notice = Notice(text: "Lunch", detail: "In ten minutes", icon: chat, app: "Calendar", count: 1200); shot("29-count-many")
        m.notice = nil
        m.letter = Letter(app: "WhatsApp", title: "Anna Berg", text: "Are you coming tonight? We are at the place by the river from eight, and there is a seat for you. Bring the book if you still have it.", icon: chat, from: "Anna Berg"); m.open = true; m.reading = true; shot("32-letter")
        m.letter = Letter(app: "WhatsApp", title: "WhatsApp", text: "New message", icon: chat); shot("33-letter-bare"); m.open = false; m.reading = false; m.letter = nil; wait(0.5)
        for (n, h) in [("wifi", Hud(kind: .wifi, text: "Connected", link: true)), ("wifi-lost", Hud(kind: .wifi, muted: true, text: "Disconnected", link: true)), ("bluetooth", Hud(kind: .bluetooth, text: "On")), ("bluetooth-lost", Hud(kind: .bluetooth, muted: true, text: "Disconnected", link: true)), ("airdrop", Hud(kind: .airdrop, text: "Received", link: true)), ("airdrop-off", Hud(kind: .airdrop, muted: true, text: "Off"))] { m.hud = h; shot("21-link-" + n, after: 0.45) }
        m.hud = nil; wait(0.4)
        m.notice = Notice(text: "Call mum"); shot("05-notice"); m.notice = nil
        let mail = NSWorkspace.shared.icon(forFile: "/System/Applications/Messages.app")
        m.notice = Notice(text: "Anna", detail: "Are you coming tonight?", icon: mail); shot("24-message")
        m.notice = Notice(text: "Anna", detail: "Are you coming tonight? We are at the place by the river from eight, and there is a seat for you.", icon: mail); shot("25-message-long"); m.notice = nil
        let art = NSImage(size: CGSize(width: 200, height: 200), flipped: false) { r in NSGradient(colors: [.systemPurple, .systemPink, .systemOrange])!.draw(in: r, angle: 90); return true }
        (m.media.art, m.media.tint) = (art, Media.tint(art))
        m.media.now = Media.Now(title: "Neon Harbor", artist: "Kavi Rao", duration: 212, elapsed: 102, at: Date(), playing: true)
        shot("06-song")
        for b in Beat.allCases { m.config.beat = b; shot("60-" + b.rawValue, after: b == .bars ? 0.9 : 0.3) }
        m.config.beat = .bars
        m.media.read(["title": "Neon Harbor", "artist": "Kavi Rao", "playing": true, "artId": "x"]); m.media.art = art
        m.media.read(["title": "Neon Harbor", "artist": "Kavi Rao", "playing": false, "artId": "y"]); m.media.art = art; shot("61-paused")
        m.media.now = Media.Now(title: "Neon Harbor", artist: "Kavi Rao", duration: 212, elapsed: 102, at: Date(), playing: true)
        m.media.lines = parseLRC("[01:30]This is the line being sung right now\n[02:55]Next"); m.config.lyrics = true; shot("07-lyric")
        m.media.lines = [LyricLine(at: 0, text: "മലരേ നിന്നെ കാണാതിരുന്നാൽ മിഴിവേകിയ നിറമെല്ലാം മായുന്ന പോലെ")]; shot("51-malayalam")
        m.media.lines = [LyricLine(at: 100, text: "Don't let him in, don't let him in, don't, don't let him in tonight, my love"), LyricLine(at: 108, text: "Next")]
        for (n, at) in [("a", 100.0), ("b", 103.0), ("c", 106.0)] { m.media.now?.elapsed = at; m.media.now?.at = Date(); shot("50-sung-" + n, after: 0.4) }
        m.media.now?.elapsed = 102; m.media.now?.at = Date(); m.config.lyrics = false
        m.widgets.timerEnd = Date().addingTimeInterval(299); let e = m.widgets.timerEnd; m.widgets.timerEnd = nil; m.notice = Notice(text: "Claude has finished: Fix the tax rounding"); shot("22-notice-with-song"); m.notice = nil; m.widgets.timerEnd = e; shot("08-song-timer"); m.media.now?.playing = false; shot("09-timer"); m.widgets.timerEnd = nil
        m.media.lines = parseLRC("[01:30]City lights are humming low\n[01:41]This is the line being sung right now\n[01:55]A much longer sample line that keeps going\n[02:05]And one more")
        m.agents.all = [Agent(id: "1", kind: .claude, mood: .needs, title: "Fix tax rounding at checkout", project: "storefront", detail: "Allow Bash?", since: Date().addingTimeInterval(-70), pid: nil), Agent(id: "2", kind: .codex, mood: .works, title: "Codex", project: "site", detail: "Editing files", since: Date().addingTimeInterval(-260), pid: nil), Agent(id: "3", kind: .antigravity, mood: .done, title: "Antigravity", project: "", detail: "Finished", since: Date(), pid: nil)]
        m.config.shelf = ["Sunset over sea.png", "Invoice.pdf", "Brand kit.zip", "Notes.txt"].map { dir.appendingPathComponent($0) }
        m.config.clips = [Clip(kind: .text, text: "The build is green: 142 tests, 38 s. Ship it after lunch, and tell the team the new notes are up."), Clip(kind: .link, text: "https://github.com"), Clip(kind: .colour, text: "#E8467A"), Clip(kind: .files, files: m.config.shelf)]
        m.config.todos = [Todo(text: "Send the invoice"), Todo(text: "Book the dentist")]
        m.open = true
        for s in m.config.sites { SiteIcons.shared.want(s) }
        wait(6)
        for t in Tab.allCases { m.tab = t; shot("10-" + t.rawValue) }
        // No player listens to a sample, so this can press for real.
        m.tab = .music
        wait(0.6)
        for y in [174.0, 194, 212] {
            // While it plays, when the lines are drawn again and again.
            m.media.now?.elapsed = 102; m.media.now?.at = Date(); m.media.now?.playing = true
            wait(0.5)
            for k in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let e = NSEvent.mouseEvent(with: k, location: CGPoint(x: 240, y: 430 - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: i.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { i.panel.sendEvent(e) }
                wait(0.25)
            }
            print("A click at \(Int(y)) goes to \(m.media.now?.elapsed ?? -1)")
        }
        m.media.now?.playing = false
        shot("16-after-click")
        do { let l = m.media.lines; (m.media.lines, m.media.plain) = ([], "Some words without times\nand a second line"); shot("21-plain"); (m.media.lines, m.media.plain) = (l, "") }
        m.media.syncs.add(Sync(song: "x|y|1", title: "Malare", artist: "Vijay Yesudas", shift: 8.4, lines: []))
        m.media.syncs.add(Sync(song: "x|y|2", title: "Kesariya", artist: "Arijit Singh", shift: -1.2, lines: []))
        let log = ImageRenderer(content: SyncLog(media: m.media, syncs: m.media.syncs, shown: true).buttonStyle(.plain).foregroundStyle(.white).padding(14).frame(width: 500).background(.black))
        log.scale = 2
        if let t = log.nsImage?.tiffRepresentation, let p = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) { try? p.write(to: dir.appendingPathComponent("19-sync-log.png")) }
        let up = ImageRenderer(content: UpdateRow(model: m, updater: m.updater).buttonStyle(.plain).foregroundStyle(.white).padding(14).frame(width: 500).background(.black).environment(\.colorScheme, .dark))
        up.scale = 2
        if let t = up.nsImage?.tiffRepresentation, let p = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) { try? p.write(to: dir.appendingPathComponent("23-updates.png")) }
        m.media.syncing = true; shot("17-syncing"); m.media.syncing = false; m.media.loose = true; shot("18-loose"); m.media.loose = false
        m.tab = .music; wait(0.4); WidgetsPage.first = 1; m.tab = .widgets; shot("15-stats"); WidgetsPage.first = 0
        m.hud = Hud(kind: .volume, level: 0.3); shot("11-volume-while-open"); m.hud = nil
        m.media.lines = []; m.tab = .music; shot("14-music-plain"); m.settings = true; shot("12-settings"); m.allowed = false; shot("13-permission")
    }
}
