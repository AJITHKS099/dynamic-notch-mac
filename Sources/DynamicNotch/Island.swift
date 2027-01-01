import AppKit
import NotchCore
import SwiftUI

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    // macOS would push the window below the menu bar.
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
    override func cancelOperation(_ sender: Any?) { makeFirstResponder(nil); resignKey() }
}
final class Host<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor final class Island: NSObject, NSApplicationDelegate {
    static let room = CGSize(width: 760, height: 430)
    let model: Model
    let panel: NotchPanel
    private(set) var vanish = Vanish()
    private var hover = Hover()
    private var pointer: Timer?, back: Timer?, second: Timer?, trust: Timer?, levels: Timer?, under: Timer?
    private var hudEnds: DispatchWorkItem?, noticeEnds: DispatchWorkItem?
    private var monitors: [Any] = []
    let catcher = Catcher()
    let focus = FocusWatch()
    let bluetooth = BluetoothWatch()
    private var dragSeen = NSPasteboard(name: .drag).changeCount
    /// Where the mouse is, or where a test says it is.
    var mouse: () -> CGPoint = { NSEvent.mouseLocation }

    static func screen() -> NSScreen? { NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first }
    static func look(_ s: NSScreen?) -> NotchPlace {
        NotchPlace(screen: s?.frame ?? CGRect(x: 0, y: 0, width: 1470, height: 956), topInset: s?.safeAreaInsets.top ?? 0, left: s?.auxiliaryTopLeftArea, right: s?.auxiliaryTopRightArea)
    }

    init(sample: Bool = false) {
        model = Model(place: Self.look(Self.screen()), sample: sample)
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        (panel.isOpaque, panel.backgroundColor, panel.hasShadow) = (false, .clear, false)
        (panel.hidesOnDeactivate, panel.becomesKeyOnlyIfNeeded, panel.isMovable) = (false, true, false)
        (panel.ignoresMouseEvents, panel.animationBehavior, panel.isReleasedWhenClosed) = (true, .none, false)
        panel.contentView = Host(rootView: RootView(island: self, model: model, media: model.media, w: model.widgets))
        settle()
    }
    /// Finds the notch again, such as after a change of resolution.
    func settle() {
        model.place = Self.look(Self.screen())
        let s = model.place.screen
        panel.setFrame(CGRect(x: s.midX - Self.room.width / 2, y: s.maxY - Self.room.height, width: Self.room.width, height: Self.room.height), display: true)
        let p = model.place
        Diary.shared.note("screen \(Int(s.width))x\(Int(s.height)), notch \(p.notch.width)x\(p.notch.height)\(p.real ? "" : " (none, stand-in)")")
    }

    func applicationDidFinishLaunching(_ n: Notification) { begin() }
    func begin() {
        panel.orderFrontRegardless()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.settle() } }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.arrived() } }
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseUp]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] e in self?.moved(e.type) }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: moves, handler: { [weak self] e in self?.moved(e.type); return e }) { monitors.append(m) }
        let k = KeyTap.shared
        // Asked on the key thread, so the answers are ones that take no time.
        k.takes = { $0 == .play ? Media.helpsPlay : $0.isSkip ? Media.helps($0.isForward) : $0.isVolume ? Sound.out.settable : Brightness.level != nil }
        k.onKey = { [weak self] in self?.key($0, fine: $1) }
        k.onSign = { [weak self] in self?.sign($0) }
        k.onMuteAll = { [weak self] in
            guard let self else { return }
            self.model.calls.toggleMute()
            self.show(Hud(kind: .mic, muted: self.model.calls.muted, text: self.model.calls.muted ? "Off" : "On"))
        }
        model.allowed = KeyTap.allowed(ask: false) && k.start()
        // The switch in System Settings takes effect without a restart.
        if !model.allowed {
            trust = every(1.5) { [weak self] in
                guard let self, KeyTap.allowed(ask: false), k.start() else { return }
                self.model.allowed = true
                self.trust?.invalidate()
            }
        }
        if !CommandLine.arguments.contains("--trial") {
            Login.follow()
            Updater.tidy()
            let v = Updater.version, before = model.config.ran
            model.config.ran = v
            if !before.isEmpty, before != v { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.say("Updated to version \(v)") } }
            if CommandLine.arguments.contains("--update-now") { model.updater.look(thenInstall: true) }
        }
        model.media.chimed = { [weak self] in self?.chime($0, bundle: $1) }
        model.media.failed = { [weak self] b in
            let name = NSRunningApplication.runningApplications(withBundleIdentifier: b).first?.localizedName ?? "the player"
            self?.say(self?.model.allowed == true ? "Press play in \(name) once" : "Allow Accessibility in Settings")
        }
        model.media.start()
        seeFull()
        model.agents.told = { [weak self] a in if let self, self.model.config.news, !a.kind.bundles.contains(where: self.model.inFront), !self.twice(a.kind.rawValue) { self.say(a.news) } }
        notices.heard = { [weak self] in self?.message($0) ?? false }
        focus.heard = { [weak self] in self?.focus($0) }
        focus.start()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] x in
            let name = (x.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.localizedName
            MainActor.assumeIsolated { self?.seeFull(); self?.measure(); self?.lookUnder(); if let n = name { self?.unread.opened(n); self?.putAway(n) } }
        }
        under = every(0.7) { [weak self] in self?.lookUnder() }
        levels = every(0.2) { [weak self] in self?.watchLevels() }
        catcher.got = { [weak self] in self?.model.caught($0); if Catcher.isAirDrop($0) { self?.linked(.airdrop, true, "Received") } }
        bluetooth.heard = { [weak self] in self?.linked(.bluetooth, $0, $0 ? "Connected" : "Disconnected") }
        AirDropWatch.shared.heard = { [weak self] in self?.linked(.airdrop, $0, $0 ? "Sent" : "Failed") }
        _ = WifiLink.shared
        if model.config.news { bluetooth.start() }
        second = every(1) { [weak self] in self?.tick() }
        if !model.config.welcomed {
            model.config.welcomed = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.model.settings = true; self.setOpen(true); self.model.holds += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 12) { self.model.holds -= 1; self.track() }
            }
        }
    }
    func applicationWillTerminate(_ n: Notification) {
        model.saveNow()
        model.media.stop()
        focus.stop()
        notices.letGo()
        model.phone.stop()
        Brightness.dim(0)
    }

    // MARK: Volume and brightness

    private var skipped = Date.distantPast
    func key(_ k: MediaKey, fine: Bool) {
        if k == .play {
            guard Date().timeIntervalSince(skipped) > 0.5 else { return }
            skipped = Date()
            model.media.command(PlayerCommand.play.rawValue)
            return
        }
        if k.isSkip {
            // Held down it comes again and again, and the next song needs a moment to arrive.
            guard Date().timeIntervalSince(skipped) > 1.5 else { return }
            skipped = Date()
            k.isForward ? model.media.next() : model.media.previous()
            return
        }
        if k.isVolume {
            let s = Sound.out
            if k == .mute { s.mute(!s.isMuted) } else {
                let v = step(s.level ?? 0, up: k == .volumeUp, fine: fine)
                s.set(v)
                s.mute(v == 0)
            }
            show(Hud(kind: .volume, level: s.level ?? 0, muted: s.isMuted))
        } else {
            let v = step(Brightness.level ?? 0.5, up: k == .brightnessUp, fine: fine)
            Brightness.set(v)
            if model.dim > 0, k == .brightnessUp { model.dim = 0 }
            show(Hud(kind: .brightness, level: v))
        }
    }
    func show(_ h: Hud, for time: Double = 1.4) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) { model.hud = h }
        hudEnds?.cancel()
        let w = DispatchWorkItem { [weak self] in withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { self?.model.hud = nil } }
        hudEnds = w
        DispatchQueue.main.asyncAfter(deadline: .now() + time, execute: w)
    }
    func say(_ s: String) { tell(Notice(text: s)) }
    private var waiting: [(Notice, (() -> Void)?)] = []
    private let button = NoticeButton()
    /// One after the other. With more to come, each stays a little shorter.
    func tell(_ n: Notice, click: (() -> Void)? = nil) {
        if model.notice != nil, noticeEnds != nil { waiting.append((n, click)); if waiting.count > 6 { waiting.removeFirst() }; return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) { model.notice = n }
        if let c = click, !model.open {
            let b = model.body, s = model.place.screen
            button.click = { [weak self] in c(); self?.noticeOver() }
            button.setFrame(CGRect(x: s.midX - b.width / 2, y: s.maxY - b.height, width: b.width, height: n.bare ? b.height : n.height), display: true)
            button.orderFrontRegardless()
        }
        let w = DispatchWorkItem { [weak self] in self?.noticeOver() }
        noticeEnds = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (waiting.isEmpty ? 6 : 3.5), execute: w)
    }
    private func noticeOver() {
        noticeEnds?.cancel()
        noticeEnds = nil
        button.orderOut(nil)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { model.notice = nil }
        guard !waiting.isEmpty else { return }
        let (n, c) = waiting.removeFirst()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.tell(n, click: c) }
    }

    // MARK: Messages from other apps

    let notices = NoticeWatch()
    /// When an agent or its app last had something to say. Both tell of the same thing.
    private var agentSaid: [String: Date] = [:]
    private func twice(_ who: String) -> Bool {
        let now = Date(), was = agentSaid[who]
        agentSaid[who] = now
        return was.map { now.timeIntervalSince($0) < 8 } ?? false
    }
    // MARK: The last message in the open notch

    private var goes: (() -> Void)?, readEnds: DispatchWorkItem?
    private func keep(_ l: Letter, _ go: @escaping () -> Void) { (model.letter, goes) = (l, go) }
    func openLetter() {
        let g = goes, app = model.letter?.app
        (goes, model.letter) = (nil, nil)
        setOpen(false)
        // Or the mouse, still on it, would open the notch again.
        if let a = app { putAway(a) }
        g?()
    }
    /// The person has seen it, here or in the app itself. It does not come again.
    func putAway(_ app: String) {
        if model.letter?.app == app, !model.reading { (goes, model.letter) = (nil, nil) }
        waiting.removeAll { $0.0.app == app && $0.0.count != nil }
        if let n = model.notice, n.count != nil, n.app == app { noticeOver() }
    }
    private func inUse(_ name: String, _ bundle: String?) -> Bool {
        guard let f = NSWorkspace.shared.frontmostApplication else { return false }
        return f.localizedName == name || (bundle != nil && f.bundleIdentifier == bundle)
    }
    /// Before the mouse opens the panel: a message that has just come first, and what runs or was chosen last behind it.
    func arrive() {
        model.arrive()
        guard let l = model.letter, Date().timeIntervalSince(l.at) < Letter.fresh else { return }
        model.reading = true
        putAway(l.app)
        readEnds?.cancel()
        let w = DispatchWorkItem { [weak self] in withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { self?.read() } }
        readEnds = w
        DispatchQueue.main.asyncAfter(deadline: .now() + Letter.shown, execute: w)
    }
    private func read() {
        guard model.reading else { return }
        model.reading = false
        (goes, model.letter) = (nil, nil)
    }
    /// Who wrote a message without a banner, if the person lets the app read them. macOS writes them down a little after the sound.
    private func fetch(_ app: String, from box: URL) {
        let heard = model.letter?.at
        for t in [0.2, 0.8, 2.0] {
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + t) {
                guard let n = Mailbox.newest(of: app, in: box), abs(n.at.timeIntervalSinceNow) < 20 else { return }
                DispatchQueue.main.async {
                    guard self.model.letter?.at == heard, var l = self.model.letter else { return }
                    l.title = n.title.isEmpty ? l.app : n.title
                    l.from = sender(app: l.app, title: n.title)
                    if l != self.model.letter { self.model.letter = l }
                }
            }
        }
    }
    /// Another place to read from, for a test.
    var mailbox = Mailbox.usual

    private var told: [String: Date] = [:]
    let unread = Unread()
    /// The app's own number can be a moment later than its message.
    private func recount(_ app: String) {
        for t in [0.4, 1.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in
                guard let self, let n = self.model.notice, n.app == app, n.count != nil else { return }
                let c = self.unread.count(app)
                if c != n.count { withAnimation(.easeOut(duration: 0.2)) { self.model.notice?.count = c } }
            }
        }
    }
    /// A message that macOS shows no banner for. Only its sound is known, so this says no more than which app it is.
    func chime(_ name: String, bundle: String) {
        guard model.config.messages, !model.open, !model.inFront(bundle), !inUse(name, bundle), panel.isVisible, Date().timeIntervalSince(told[name] ?? .distantPast) > 4 else { return }
        let app = NSWorkspace.shared.runningApplications.first { $0.localizedName == name || $0.bundleIdentifier == bundle }?.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)
        let go = { if let a = app { NSWorkspace.shared.openApplication(at: a, configuration: NSWorkspace.OpenConfiguration()) } }
        keep(Letter(app: name, title: name, text: "New message", icon: app.map { NSWorkspace.shared.icon(forFile: $0.path) }), go)
        if !model.config.messagesPrivate { fetch(bundle, from: mailbox) }
        let count = unread.arrived(name)
        recount(name)
        // Several in a row only change the number.
        if model.notice?.app == name { withAnimation(.easeOut(duration: 0.2)) { model.notice?.count = count }; return }
        let n = Notice(text: name, icon: app.map { NSWorkspace.shared.icon(forFile: $0.path) }, app: name, count: count, bare: true)
        tell(n, click: go)
    }
    /// True once the message is on show or in the queue, or was told already.
    func message(_ b: NoticeWatch.Banner) -> Bool {
        guard !model.open, panel.isVisible else { return false }
        let kind: Agent.Kind? = b.app.contains("Claude") ? .claude : b.app.contains("ChatGPT") || b.app.contains("Codex") ? .codex : b.app.contains("Antigravity") ? .antigravity : nil
        if let k = kind, model.config.news, twice(k.rawValue) { return true }
        if let m = messenger(name: b.app, site: "") { told[m] = Date() }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let app = NSWorkspace.shared.runningApplications.first { $0.localizedName == b.app }?.bundleURL ?? ["/Applications", "\(home)/Applications", "/System/Applications", "/System/Applications/Utilities"].map { URL(fileURLWithPath: "\($0)/\(b.app).app") }.first { FileManager.default.fileExists(atPath: $0.path) }
        // The person is in that app already and sees it there.
        if inUse(b.app, app.flatMap { Bundle(url: $0)?.bundleIdentifier }) { return true }
        let icon = app.map { NSWorkspace.shared.icon(forFile: $0.path) }
        let count = unread.arrived(b.app)
        recount(b.app)
        let n = model.config.messagesPrivate ? Notice(text: b.app.isEmpty ? "New message" : b.app, detail: "New message", icon: icon, app: b.app, count: count, bare: icon != nil) : Notice(text: b.title.isEmpty ? b.app : b.title, detail: b.text, icon: icon, from: sender(app: b.app, title: b.title), app: b.app, count: count)
        let go = {
            // The banner itself knows best where to go. It is gone after a few seconds.
            if !NoticeWatch.press(b), let a = app { NSWorkspace.shared.openApplication(at: a, configuration: NSWorkspace.OpenConfiguration()) }
        }
        keep(Letter(app: b.app, title: n.text, text: n.from == nil ? n.detail : "New message", icon: icon, from: n.from), go)
        tell(n, click: go)
        return model.notice != nil
    }

    // MARK: Changing desktops

    func sign(_ s: KeyTap.Sign) {
        let now = ProcessInfo.processInfo.systemUptime
        switch s {
        case .swipe(let x):
            if !vanish.hidden, x == .ended { return }
            vanish.sign(x, now: now)
        case .shortcut: vanish.shortcut(now: now)
        }
        gone()
    }
    private func seeFull() {
        let full = Spaces.fullscreen, app = full ? NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "" : ""
        if full != model.full { model.full = full }
        if app != model.fullApp { model.fullApp = app }
    }
    private func arrived() {
        vanish.arrived(now: ProcessInfo.processInfo.systemUptime)
        seeFull()
        gone()
    }
    private func gone() {
        if panel.alphaValue != 0 {
            // The window itself, at once. Closing the panel behind that needs no animation.
            panel.alphaValue = 0
            Diary.shared.note("hidden for a change of desktop")
        }
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { model.hud = nil; if model.open { close() } }
        if back == nil {
            back = every(0.03) { [weak self] in
                guard let self, self.vanish.tick(now: ProcessInfo.processInfo.systemUptime) else { return }
                self.back?.invalidate()
                self.back = nil
                self.panel.alphaValue = 1
            }
        }
    }

    // MARK: Mouse

    private func moved(_ t: NSEvent.EventType) {
        let drag = NSPasteboard(name: .drag)
        if t == .leftMouseUp { dragSeen = drag.changeCount }
        if t == .leftMouseDragged, !model.open, !vanish.hidden, drag.changeCount != dragSeen, drag.types?.contains(.fileURL) == true,
           model.place.notchRect.insetBy(dx: -40, dy: -24).contains(mouse()) {
            dragSeen = drag.changeCount
            model.settings = false
            model.tab = .shelf
            setOpen(true)
        }
        if !model.open, t == .mouseMoved, inside() { track() }
    }
    func inside() -> Bool {
        let p = model.place, m = mouse()
        if model.open {
            let b = model.body
            return CGRect(x: p.screen.midX - b.width / 2, y: p.screen.maxY - b.height, width: b.width, height: b.height + 2).insetBy(dx: -8, dy: -8).contains(m)
        }
        let r = p.notchRect
        // A message can be read from anywhere on it.
        if let n = model.notice, n.count != nil, model.hud == nil {
            let b = model.body
            return CGRect(x: r.midX - b.width / 2, y: p.screen.maxY - b.height, width: b.width, height: b.height + 2).contains(m)
        }
        let w = max(model.rest.width, r.width)
        // The top row of the screen counts too.
        return CGRect(x: r.midX - w / 2 + model.shift, y: r.minY, width: w, height: r.height + 2).contains(m)
    }
    /// Watches the mouse closely, but only while it matters.
    func track() {
        guard pointer == nil else { return }
        pointer = every(0.04) { [weak self] in
            guard let self else { return }
            let typing = self.panel.isKeyWindow && self.panel.firstResponder is NSTextView
            let i = self.inside()
            let want = self.vanish.hidden ? nil : self.hover.tick(open: self.model.open, inside: i, held: self.model.holds > 0 || typing, full: self.model.full, now: ProcessInfo.processInfo.systemUptime)
            if want == true, NSEvent.pressedMouseButtons != 0 { return }
            if want == true { self.arrive() }
            if let w = want { self.setOpen(w) }
            if !self.model.open, !i { self.pointer?.invalidate(); self.pointer = nil }
        }
    }
    func setOpen(_ on: Bool) {
        guard on != model.open else { return }
        if on {
            panel.ignoresMouseEvents = false
            notices.on = false
            button.orderOut(nil)
            freshen()
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            withAnimation(.spring(response: 0.38, dampingFraction: 0.8)) { model.open = true }
            track()
        } else {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.95)) { close() }
        }
    }
    private func close() {
        model.open = false
        model.settings = false
        readEnds?.cancel()
        read()
        panel.ignoresMouseEvents = true
        panel.makeFirstResponder(nil)
        model.phone.stop()
        model.calls.close()
    }

    // MARK: Once a second

    private func freshen() {
        model.widgets.tick(stats: model.tab == .widgets)
        model.agents.look()
        model.calls.look()
        model.clips.prune()
        if !model.tabs.contains(model.tab) { model.tab = model.tabs.first ?? .music }
    }
    private var ticks = 0
    private var wireless: Set<String>?
    private func devices() {
        let now = Sound.wireless, old = wireless ?? now
        wireless = now
        if !old.subtracting(now).isEmpty, !model.open { show(Hud(kind: .headphones, muted: true, text: "Off"), for: 2.4) }
        for d in now.subtracting(old) {
            if !model.open { show(Hud(kind: .headphones, text: "Connected"), for: 2.4) }
            // The level is known a little later than the device.
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) {
                guard let b = Sound.battery(d) else { return }
                DispatchQueue.main.async { if self.wireless?.contains(d) == true, !self.model.open { self.show(Hud(kind: .headphones, level: Double(b) / 100), for: 2.4) } }
            }
        }
    }
    private var signals: Signals?
    private var reading = false
    private func look() {
        guard !reading else { return }
        reading = true
        DispatchQueue.global(qos: .utility).async {
            let n = Signals.read()
            DispatchQueue.main.async { self.reading = false; self.heard(n) }
        }
    }
    private var focused: Bool?
    func focus(_ on: Bool) {
        guard on != focused else { return }
        focused = on
        Diary.shared.note("focus \(on ? "on" : "off")")
        if !model.open, model.config.news { show(Hud(kind: .focus, muted: !on, text: on ? "On" : "Off"), for: 2.4) }
    }
    private var looking = false
    /// Folds the lyrics while a window is behind them. Asks only for where windows are, not what is in them.
    func lookUnder() {
        guard !looking, model.config.lyrics, model.media.now?.playing == true, !model.open, !model.full else { return }
        looking = true
        let p = model.place, w = model.rest.width, mine = panel.windowNumber, shift = model.shift
        // Windows are counted from the top of the first screen.
        let top = (NSScreen.screens.first?.frame.maxY ?? p.screen.maxY) - p.screen.maxY
        let bar = CGRect(x: p.screen.midX - w / 2 + shift, y: top + p.notch.height, width: w, height: Model.lyricBar)
        DispatchQueue.global(qos: .utility).async {
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
            let windows = list.compactMap { i -> CGRect? in
                guard i[kCGWindowLayer as String] as? Int == 0, i[kCGWindowNumber as String] as? Int != mine, (i[kCGWindowAlpha as String] as? Double ?? 1) > 0.05, let b = i[kCGWindowBounds as String] as? NSDictionary else { return nil }
                return CGRect(dictionaryRepresentation: b)
            }
            let c = isCovered(bar, by: windows)
            DispatchQueue.main.async {
                guard c, Behind.allowed, let screen = Self.screen() else { self.looking = false; self.fold(c, sure: true); return }
                let part = bar.offsetBy(dx: -screen.frame.minX, dy: -top)
                Task {
                    // A plain part of a window is as good as none.
                    let busy = await self.behind.busy(part, screen: screen, without: mine) ?? true
                    self.looking = false
                    self.fold(busy, sure: false)
                }
            }
        }
    }
    private let behind = Behind()
    private var clear = 0
    /// Folds at once, but comes back only after a while, so that scrolling text does not make it flicker.
    private func fold(_ on: Bool, sure: Bool) {
        clear = on ? 0 : clear + 1
        let c = on || (!sure && model.covered && clear < 3)
        if c != model.covered { model.covered = c }
    }
    private var measuring = false
    /// Finds the room beside the notch, so that nothing covers the words of a menu.
    private func measure() {
        guard !measuring, model.allowed, model.config.wings, !model.full else { return }
        measuring = true
        let front = NSWorkspace.shared.menuBarOwningApplication?.processIdentifier, s = model.place.screen
        // Accessibility counts from the top left of the main screen, across from there.
        let notch = CGRect(x: model.place.notchRect.minX, y: 0, width: model.place.notch.width, height: model.place.notch.height)
        DispatchQueue.global(qos: .utility).async {
            let all = MenuBar.items(front: front)?.filter { $0.midX >= s.minX && $0.midX <= s.maxX }
            DispatchQueue.main.async {
                self.measuring = false
                // Nothing at all means that macOS did not answer.
                let g = all.flatMap { $0.isEmpty ? nil : menuGaps($0, notch: notch) }
                if g?.left != self.model.gaps?.left || g?.right != self.model.gaps?.right {
                    self.model.gaps = g
                    Diary.shared.note("room \(g.map { "\(Int($0.left)) left, \($0.right > 9999 ? "all" : "\(Int($0.right))") right" } ?? "unknown") of \(all?.count ?? 0) items")
                }
            }
        }
    }
    private var before: (sound: Double?, muted: Bool, light: [Double])?
    /// Without the permission the keys stay with macOS. The levels still show here, only a moment later.
    func watchLevels() {
        guard !model.allowed else { levels?.invalidate(); levels = nil; before = nil; return }
        let (v, m, b) = (Sound.out.level, Sound.out.isMuted, Brightness.level ?? -1)
        defer { before = (v, m, Array(((before?.light ?? []) + [b]).suffix(3))) }
        guard let o = before, !model.open else { return }
        if v != o.sound || m != o.muted { show(Hud(kind: .volume, level: v ?? 0, muted: m)) }
        // The room's light moves the brightness too, but slowly.
        else if let was = o.light.first, abs(b - was) >= 0.03 { show(Hud(kind: .brightness, level: b)) }
    }
    private func linked(_ k: Hud.Kind, _ on: Bool, _ text: String) {
        guard !model.open, model.config.news else { return }
        show(Hud(kind: k, muted: !on, text: text, link: true), for: 2.4)
    }
    func heard(_ n: Signals) {
        let changes = signals?.changes(to: n) ?? []
        signals = n
        // The open panel shows these by itself.
        guard !model.open, model.config.news else { return }
        for c in changes {
            let h = switch c {
            case .power(let on): on && n.battery != nil ? Hud(kind: .power, level: n.battery!) : Hud(kind: .power, muted: true, text: "Unplugged")
            case .low(let at): Hud(kind: .low, level: at)
            case .saver(let on): Hud(kind: .saver, muted: !on, text: on ? "On" : "Off")
            case .mic(let on): Hud(kind: .mic, muted: !on, text: on ? "On" : "Off")
            case .wifi(let on): Hud(kind: .wifi, muted: !on, text: on ? "On" : "Off")
            case .link(let on): Hud(kind: .wifi, muted: !on, text: on ? "Connected" : "Disconnected", link: true)
            case .bluetooth(let on): Hud(kind: .bluetooth, muted: !on, text: on ? "On" : "Off")
            case .airdrop(let who): Hud(kind: .airdrop, muted: who == "Off", text: who)
            }
            show(h, for: 2.4)
        }
    }
    private func tick() {
        ticks += 1
        if model.open { freshen() }
        // Two minutes without a hand on the Mac, and nothing going on that a restart would break off.
        model.updater.tick(auto: model.config.autoUpdate && !CommandLine.arguments.contains("--trial"), idle: !model.open && !model.full && !model.phone.running && model.widgets.timerEnd == nil && model.holds == 0
            && CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) > 120)
        // The open panel covers no banner, so macOS shows them itself meanwhile.
        notices.on = model.config.messages && model.allowed && !model.open && !notices.gaveUp
        if !model.config.messages { notices.again() }
        seeFull()
        if model.config.news {
            bluetooth.start()
            devices()
            look()
        }
        if ticks % 2 == 0 { measure() }
        if model.config.news {
            if !model.open, ticks % 4 == 0 { model.agents.look() }
        }
        if model.config.autoShelf { catcher.look(Catcher.usual) }
        let now = Date()
        if let e = model.widgets.timerEnd, e <= now {
            model.widgets.timerEnd = nil
            NSSound(named: "Glass")?.play()
            say("Time is up")
        }
        if let i = model.config.reminders.firstIndex(where: { $0.at <= now }) {
            NSSound(named: "Glass")?.play()
            say(model.config.reminders[i].text)
            if !model.config.reminders[i].next(after: now) { model.config.reminders.remove(at: i) }
        }
    }
}

extension Model {
    /// For someone to send when something is off. It names no files, songs or texts.
    var details: String {
        let v = ProcessInfo.processInfo.operatingSystemVersionString
        let app = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        return """
        Dynamic Notch \(app), macOS \(v)
        Screen \(place.screen.width) x \(place.screen.height), notch \(place.notch.width) x \(place.notch.height), found: \(place.real)
        Accessibility: \(allowed), keys: \(KeyTap.shared.running)
        Volume can be set: \(Sound.out.settable), brightness: \(Brightness.level.map { String(format: "%.2f", $0) } ?? "no")
        Room beside the notch: \(gaps.map { "\(Int($0.left)) and \(Int(min($0.right, 9999)))" } ?? "unknown")
        Screen Recording: \(Behind.allowed)
        Music reader: \(media.works), Night Shift: \(NightShift.available), grey: \(Grey.available)
        \(Diary.shared.text)
        """
    }
}
