import AppKit
import NotchCore
import SwiftUI

struct Hud: Equatable {
    enum Kind { case volume, brightness, mic }
    var kind: Kind
    var level: Double
    var muted = false
    var icon: String {
        switch kind {
        case .brightness: level < 0.5 ? "sun.min.fill" : "sun.max.fill"
        case .mic: muted ? "mic.slash.fill" : "mic.fill"
        case .volume: muted || level <= 0 ? "speaker.slash.fill" : level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        }
    }
}

@MainActor final class Model: ObservableObject {
    @Published var place: NotchPlace
    @Published var open = false
    @Published var hud: Hud?
    @Published var tab: Tab { didSet { if tab != oldValue { config.tab = tab } } }
    @Published var settings = false
    @Published var config: Config { didSet { if config != oldValue { saveSoon() } } }
    @Published var allowed = false
    /// A line that slides out below the closed notch, such as a reminder.
    @Published var notice: String?
    @Published var dim = 0.0 { didSet { if !sample { Brightness.dim(dim) } } }
    let media = Media(), clips: Clips, widgets = Widgets(), agents = AgentWatch(), phone = Phone(), calls = Calls()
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
    static let panel = CGSize(width: 640, height: 330)
    /// The black shape's body right now.
    var body: CGSize {
        if open { return CGSize(width: Self.panel.width, height: place.notch.height + (settings ? 330 : height(tab))) }
        if hud != nil { return place.wide }
        if notice != nil { return CGSize(width: max(place.wide.width, 340), height: place.notch.height + 38) }
        if config.sideMusic, media.now?.playing == true { return CGSize(width: place.notch.width + 76, height: place.notch.height) }
        return place.idle
    }
    func height(_ t: Tab) -> CGFloat {
        switch t {
        case .music: media.lines.isEmpty ? 186 : 270
        case .web: 176
        case .agents: 262
        case .shelf: phone.running ? 262 : 196
        case .clips: 262
        case .widgets: 272
        case .controls: 262
        case .launch: 206
        case .calls: 236
        }
    }
    var ink: Color { [Color.black, Color(red: 0.11, green: 0.11, blue: 0.13), Color(red: 0.16, green: 0.09, blue: 0.12), Color(red: 0.12, green: 0.11, blue: 0.18), Color(red: 0.17, green: 0.11, blue: 0.09)][config.surface % 5] }
}

func every(_ s: Double, _ f: @escaping @MainActor () -> Void) -> Timer {
    let t = Timer(timeInterval: s, repeats: true) { _ in MainActor.assumeIsolated { f() } }
    RunLoop.main.add(t, forMode: .common)
    return t
}
