import AppKit
import NotchCore
import ServiceManagement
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
        k.takes = { $0.isVolume ? Sound.out.settable : Brightness.level != nil }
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
        model.media.start()
        model.full = Spaces.fullscreen
        model.agents.told = { [weak self] a in if let self, self.model.config.news { self.say(a.news) } }
        focus.heard = { [weak self] in self?.focus($0) }
        focus.start()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.measure(); self?.lookUnder() } }
        under = every(0.7) { [weak self] in self?.lookUnder() }
        levels = every(0.2) { [weak self] in self?.watchLevels() }
        catcher.got = { [weak self] in self?.model.caught($0) }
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
        model.phone.stop()
        Brightness.dim(0)
    }

    // MARK: Volume and brightness

    func key(_ k: MediaKey, fine: Bool) {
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
    func say(_ s: String) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) { model.notice = s }
        noticeEnds?.cancel()
        let w = DispatchWorkItem { [weak self] in withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { self?.model.notice = nil } }
        noticeEnds = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: w)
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
    private func arrived() {
        vanish.arrived(now: ProcessInfo.processInfo.systemUptime)
        model.full = Spaces.fullscreen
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
        let r = p.notchRect, w = max(model.rest.width, r.width)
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
            let want = self.vanish.hidden ? nil : self.hover.tick(open: self.model.open, inside: i, held: self.model.holds > 0 || typing, now: ProcessInfo.processInfo.systemUptime)
            if want == true, Spaces.fullscreen || NSEvent.pressedMouseButtons != 0 { return }
            if let w = want { self.setOpen(w) }
            if !self.model.open, !i { self.pointer?.invalidate(); self.pointer = nil }
        }
    }
    func setOpen(_ on: Bool) {
        guard on != model.open else { return }
        if on {
            panel.ignoresMouseEvents = false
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
            }
            show(h, for: 2.4)
        }
    }
    private func tick() {
        ticks += 1
        if model.open { freshen() }
        let full = Spaces.fullscreen
        if full != model.full { model.full = full }
        if model.config.news {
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
