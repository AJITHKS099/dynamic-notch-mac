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
    private var pointer: Timer?, back: Timer?, second: Timer?, trust: Timer?
    private var hudEnds: DispatchWorkItem?, noticeEnds: DispatchWorkItem?
    private var monitors: [Any] = []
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
        panel.contentView = Host(rootView: RootView(island: self, model: model, media: model.media))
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
            self.show(Hud(kind: .mic, level: self.model.calls.muted ? 0 : Sound.mic.level ?? 1, muted: self.model.calls.muted))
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
    func show(_ h: Hud) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) { model.hud = h }
        hudEnds?.cancel()
        let w = DispatchWorkItem { [weak self] in withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { self?.model.hud = nil } }
        hudEnds = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: w)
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
        // The top row of the screen counts too.
        return CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height + 2).contains(m)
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
        if !model.tabs.contains(model.tab) { model.tab = model.tabs.first ?? .music }
    }
    private func tick() {
        if model.open { freshen() }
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
        Music reader: \(media.works), Night Shift: \(NightShift.available), grey: \(Grey.available)
        \(Diary.shared.text)
        """
    }
}
