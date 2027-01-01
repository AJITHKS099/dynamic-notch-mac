import AppKit
import NotchCore
import SwiftUI

struct Hud: Equatable {
    enum Kind { case volume, brightness, mic, focus, power, low, saver, wifi, headphones, bluetooth, airdrop }
    var kind: Kind
    var level: Double = 0
    var muted = false
    /// Said on the right instead of a meter, for what is only on or off.
    var text: String?
    /// Says that something came or went, not that it was switched.
    var link = false
    var icon: String {
        switch kind {
        case .brightness: level < 0.5 ? "sun.min.fill" : "sun.max.fill"
        case .mic: muted ? "mic.slash.fill" : "mic.fill"
        case .volume: muted || level <= 0 ? "speaker.slash.fill" : level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        case .focus: muted ? "moon" : "moon.fill"
        case .power: muted ? "powerplug" : "bolt.fill"
        case .low: "battery.25percent"
        case .saver: "leaf.fill"
        case .wifi: muted ? link ? "wifi.exclamationmark" : "wifi.slash" : "wifi"
        // Apple keeps the Bluetooth sign out of its symbols.
        case .bluetooth: "bluetooth"
        case .airdrop: "dot.radiowaves.left.and.right"
        case .headphones: "headphones"
        }
    }
    var tint: Color {
        switch kind {
        case .focus where !muted: .indigo
        case .power where !muted: .green
        case .saver where !muted: .yellow
        case .low: .red
        case .mic where muted: .red
        case .wifi where link && !muted, .bluetooth where !muted, .airdrop where !muted: Color(red: 0.35, green: 0.65, blue: 1)
        default: .white
        }
    }
}

/// What slides out below the closed notch.
struct Notice: Equatable {
    var text: String
    var detail = ""
    var icon: NSImage?
    /// Who wrote, for the picture beside the words.
    var from: String?
    /// A message: its app stands left of the notch, and how many wait there right of it.
    var app = "", count: Int?
    /// Only the app is known, so nothing slides out below.
    var bare = false
    /// The words of a longer message take two lines.
    var height: CGFloat {
        if bare { return 0 }
        if detail.isEmpty { return 38 }
        return (detail as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)]).width > 262 ? 62 : 48
    }
}

@MainActor final class Model: ObservableObject {
    @Published var place: NotchPlace
    @Published var open = false
    @Published var hud: Hud?
    /// The one the person chose last is remembered. One that opened by itself is not.
    @Published var tab: Tab { didSet { (reading, timerSide) = (false, false); if !byItself, config.tab != tab { config.tab = tab } } }
    private var byItself = false
    /// The widgets begin with their second side, where the timer is.
    var timerSide = false
    /// The last message, and whether the open notch shows it at the moment.
    @Published var letter: Letter?
    @Published var reading = false
    /// For the mouse: what runs comes first, as it is what the closed notch shows. Otherwise the page that was chosen last.
    func arrive() {
        byItself = true
        defer { byItself = false }
        if widgets.timerEnd != nil, tabs.contains(.widgets) { tab = .widgets; timerSide = true }
        else if media.now?.playing == true, tabs.contains(.music) { tab = .music }
        else { tab = config.tab }
    }
    @Published var settings = false
    /// A fullscreen app is on show, and which one. What comes from that very app is not told again beside it.
    @Published var full = false
    @Published var fullApp = ""
    func inFront(_ bundle: String?) -> Bool { full && bundle.map { isSameApp($0, as: fullApp) } == true }
    /// The song is worth showing beside the notch.
    var song: Bool { (media.now?.playing == true || media.resting) && !inFront(media.now?.app) }
    @Published var config: Config { didSet { if config != oldValue { saveSoon() } } }
    @Published var allowed = false
    /// A line that slides out below the closed notch, such as a reminder.
    @Published var notice: Notice?
    @Published var dim = 0.0 { didSet { if !sample { Brightness.dim(dim) } } }
    let media = Media(), clips: Clips, widgets = Widgets(), agents = AgentWatch(), phone = Phone(), calls = Calls(), updater = Updater()
    /// Made-up contents for pictures: nothing may touch the Mac then.
    let sample: Bool
    /// Keeps the panel open, such as while a file dialog is up.
    var holds = 0
    private var saving: DispatchWorkItem?

    init(place: NotchPlace, sample: Bool = false) {
        let c = sample ? Config() : Store.load()
        (self.place, self.sample, config, tab) = (place, sample, c, c.tab)
        clips = Clips(sample: sample)
        clips.model = self
        widgets.model = self
    }
    private func saveSoon() {
        guard !sample else { return }
        saving?.cancel()
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.saveNow() } }
        saving = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: w)
    }
    func saveNow() { if !sample { Store.save(config) } }

    var tabs: [Tab] { Tab.allCases.filter { !config.hidden.contains($0) } }
    static let panel = CGSize(width: 500, height: 236)
    /// The black shape's body right now.
    var body: CGSize {
        if open { return CGSize(width: Self.panel.width, height: place.notch.height + (settings ? Self.panel.height : reading && letter != nil ? 108 : height(tab))) }
        if hud != nil { return place.wide }
        if notice?.bare == true { return place.wide }
        if let n = notice { return CGSize(width: max(place.wide.width, 340), height: place.notch.height + n.height) }
        return rest
    }
    /// Free room beside the notch in the menu bar, once known.
    @Published var gaps: (left: CGFloat, right: CGFloat)?
    /// How far the resting notch reaches out on each side. Less where words are in the way.
    var sides: (left: CGFloat, right: CGFloat) {
        guard config.wings else { return (0, 0) }
        let song = song, timer = widgets.timerEnd != nil
        func fit(_ want: CGFloat, _ least: CGFloat, _ room: CGFloat?) -> CGFloat {
            // Where the menus end is not known without the permission, so it stays short.
            // Over a fullscreen app there are no menus beside the notch.
            let r = full ? want : room ?? (sample ? want : 40), x = min(want, r)
            return x >= least ? x : 0
        }
        return (fit(song || timer ? 40 : 0, 28, gaps?.left), fit(timer ? 48 : song ? 40 : 0, song && !timer ? 28 : 38, gaps?.right))
    }
    var side: CGFloat { let s = sides; return s.left + s.right }
    /// A longer side on the right moves the whole to the right.
    var shift: CGFloat { open || hud != nil || notice != nil ? 0 : (sides.right - sides.left) / 2 }
    /// A window lies where the lyrics would be, so they fold away.
    @Published var covered = false
    static let lyricBar: CGFloat = 24
    var singing: Bool { config.lyrics && !full && !covered && sides.left > 0 && media.now?.playing == true && !media.lines.isEmpty }
    var rest: CGSize {
        let s = sides, r = place.resting(left: s.left, right: s.right)
        return CGSize(width: r.width, height: r.height + (singing ? Self.lyricBar : 0))
    }
    private func key(_ a: Agent) -> String { "\(a.id)|\(a.mood.rawValue)|\(Int(a.since.timeIntervalSince1970))" }
    /// Without the messages that were put away. One comes back when something new happens to it.
    func shown(_ all: [Agent]) -> [Agent] { all.filter { $0.mood == .works || !config.put.contains(key($0)) } }
    func putAway(_ a: [Agent]) { config.put = Array((config.put + a.filter { $0.mood != .works }.map(key)).suffix(200)) }
    func visit(_ s: Site) {
        guard let u = URL(string: s.url) else { return }
        if !config.browser.isEmpty, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: config.browser) { NSWorkspace.shared.open([u], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) } else { NSWorkspace.shared.open(u) }
    }
    /// Screenshots go to the clipboard tab, recordings and AirDrop files to the shelf.
    func caught(_ u: URL) { if Catcher.isShot(u) { clips.keep(shot: u) } else { shelve(u) } }
    /// The newest comes first. The same file never appears twice.
    func shelve(_ u: URL) {
        config.shelf.removeAll { $0.path == u.path }
        config.shelf.insert(u, at: 0)
    }
    func height(_ t: Tab) -> CGFloat {
        switch t {
        case .music: !media.lines.isEmpty || !media.plain.isEmpty ? 204 : media.now == nil ? 120 : 156
        case .web: 156
        case .agents: 196
        case .shelf: phone.running ? 176 : 156
        case .clips: 180
        case .widgets: 226
        case .controls: 190
        case .launch: 140
        case .calls: 158
        }
    }
    static let inks = [Color.black, Color(red: 0.11, green: 0.11, blue: 0.13), Color(red: 0.16, green: 0.09, blue: 0.12), Color(red: 0.12, green: 0.11, blue: 0.18), Color(red: 0.17, green: 0.11, blue: 0.09)]
    var ink: Color { Self.inks[abs(config.surface) % 5] }
}

func every(_ s: Double, _ f: @escaping @MainActor () -> Void) -> Timer {
    let t = Timer(timeInterval: s, repeats: true) { _ in MainActor.assumeIsolated { f() } }
    RunLoop.main.add(t, forMode: .common)
    return t
}
