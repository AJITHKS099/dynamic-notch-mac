import AppKit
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
        let i = Island(), m = i.model
        m.config.welcomed = true
        i.mouse = { CGPoint(x: 100, y: 100) }
        i.begin()
        wait(1)
        print(m.details)
        check(i.panel.isVisible && i.panel.level.rawValue > 25, "the window is up, above the menu bar")
        check(abs(i.panel.frame.maxY - m.place.screen.maxY) < 0.5 && abs(i.panel.frame.midX - m.place.notchRect.midX) < 0.5, "it sits on the notch")
        check(m.body == m.place.idle && i.panel.ignoresMouseEvents, "at rest it has the notch's size and lets clicks through")

        i.show(Hud(kind: .volume, level: 0.5))
        wait(0.5)
        check(m.body == m.place.wide, "volume widens it sideways only")
        wait(1.8)
        check(m.body == m.place.idle, "and it goes back")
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

        i.setOpen(true)
        i.mouse = { CGPoint(x: m.place.screen.midX, y: m.place.screen.maxY - 60) }
        wait(0.5)
        i.sign(.swipe(.began))
        check(i.panel.alphaValue == 0 && !m.open, "a swipe hides it in the same moment")
        wait(1.2)
        check(i.panel.alphaValue == 0, "it stays away while the fingers are down")
        i.sign(.swipe(.ended))
        i.mouse = { CGPoint(x: 100, y: 100) }
        wait(0.9)
        check(i.panel.alphaValue == 1 && m.body == m.place.idle, "and comes back at rest")

        i.mouse = { CGPoint(x: m.place.screen.midX, y: m.place.screen.maxY - 5) }
        i.track()
        wait(0.6)
        check(m.open && !i.panel.ignoresMouseEvents, "the mouse opens it")
        i.mouse = { CGPoint(x: 100, y: 100) }
        wait(0.7)
        check(!m.open && i.panel.ignoresMouseEvents, "and leaving closes it")

        wait(1)
        check(m.media.works, "the music reader runs inside perl")

        let dir = Store.dir.appendingPathComponent("trial")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let a = dir.appendingPathComponent("Größe 1.bin"), bytes = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        try? bytes.write(to: a)
        var received: URL?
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

        m.config.todos = [Todo(text: "x")]
        m.saveNow()
        check(Store.load() == m.config, "settings survive a restart")
        try? Data(#"{"clock24":true,"sites":5}"#.utf8).write(to: Store.dir.appendingPathComponent("settings.json"))
        check(Store.load().clock24 && Store.load().sites.count == 4, "a damaged entry does not lose the rest")
        let s = StatsReader(); _ = s.read(); wait(0.5)
        let r = s.read()
        check(r.memory > 0.05 && r.memory < 1 && r.disk > 0, "stats: \(r)")
        var u = rusage(); getrusage(RUSAGE_SELF, &u)
        let c0 = Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
        wait(5)
        getrusage(RUSAGE_SELF, &u)
        let c1 = Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
        print(String(format: "At rest: %.2f%% of one core (with the trial's own loop), %.0f MB at most", (c1 - c0) / 5 * 100, Double(u.ru_maxrss) / 1e6))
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
        func shot(_ name: String) {
            wait(0.9)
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
        m.hud = Hud(kind: .volume, level: 0.62); shot("02-volume")
        m.hud = Hud(kind: .volume, level: 0.4, muted: true); shot("03-muted")
        m.hud = Hud(kind: .brightness, level: 1); shot("04-brightness")
        m.hud = nil; m.notice = "Call mum"; shot("05-notice"); m.notice = nil
        let art = NSImage(size: CGSize(width: 200, height: 200), flipped: false) { r in NSGradient(colors: [.systemPurple, .systemPink, .systemOrange])!.draw(in: r, angle: 90); return true }
        (m.media.art, m.media.tint) = (art, Media.tint(art))
        m.media.now = Media.Now(title: "Neon Harbor", artist: "Kavi Rao", duration: 212, elapsed: 102, at: Date(), playing: true)
        m.config.sideMusic = true; shot("06-side-music"); m.config.sideMusic = false
        m.media.lines = parseLRC("[01:30]City lights are humming low\n[01:41]This is the line being sung right now\n[01:55]A much longer sample line that keeps going\n[02:05]And one more")
        m.agents.all = [Agent(id: "1", codex: false, mood: .needs, title: "Fix tax rounding at checkout", project: "storefront", detail: "Allow Bash?", since: Date().addingTimeInterval(-70), pid: nil), Agent(id: "2", codex: true, mood: .works, title: "Codex", project: "site", detail: "Editing files", since: Date().addingTimeInterval(-260), pid: nil), Agent(id: "3", codex: false, mood: .done, title: "Rate limits for the public API", project: "api", detail: "Finished", since: Date(), pid: nil)]
        m.config.shelf = ["Sunset over sea.png", "Invoice.pdf", "Brand kit.zip", "Notes.txt"].map { dir.appendingPathComponent($0) }
        m.config.clips = [Clip(kind: .text, text: "The build is green: 142 tests, 38 s. Ship it after lunch, and tell the team the new notes are up."), Clip(kind: .link, text: "https://github.com"), Clip(kind: .colour, text: "#E8467A"), Clip(kind: .files, files: m.config.shelf)]
        m.config.todos = [Todo(text: "Send the invoice"), Todo(text: "Book the dentist")]
        m.open = true
        for t in Tab.allCases { m.tab = t; shot("10-" + t.rawValue) }
        m.hud = Hud(kind: .volume, level: 0.3); shot("11-volume-while-open"); m.hud = nil
        m.settings = true; shot("12-settings"); m.allowed = false; shot("13-permission")
    }
}
