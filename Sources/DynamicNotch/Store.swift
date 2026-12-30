import AppKit
import NotchCore

struct Site: Codable, Equatable, Identifiable { var id = UUID(); var name: String; var url: String }
struct Todo: Codable, Equatable, Identifiable { var id = UUID(); var text: String; var done = false }
struct Snippet: Codable, Equatable, Identifiable { var id = UUID(); var text: String }
struct Clip: Codable, Equatable, Identifiable {
    var id = UUID()
    var kind: ClipKind
    var text = ""
    var files: [URL] = []
    /// A picture's file name in the app's folder.
    var image: String?
    var at = Date()
}

enum Tab: String, Codable, CaseIterable, Identifiable {
    case music, web, agents, shelf, clips, widgets, controls, launch, calls
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .music: "music.note"
        case .web: "globe"
        case .agents: "apple.terminal.fill"
        case .shelf: "folder.fill"
        case .clips: "clipboard.fill"
        case .widgets: "square.grid.2x2.fill"
        case .controls: "slider.horizontal.3"
        case .launch: "square.grid.3x3.fill"
        case .calls: "headphones"
        }
    }
    var name: String {
        switch self {
        case .clips: "Clipboard"
        case .web: "Web"
        case .agents: "AI agents"
        case .launch: "Launcher"
        default: rawValue.capitalized
        }
    }
}

/// How the music moves beside the notch.
enum Beat: String, Codable, CaseIterable, Identifiable {
    case bars, wave, pixels, dots, ripple, pulse
    var id: String { rawValue }
    var name: String { rawValue.capitalized }
}

struct Config: Codable, Equatable {
    var beat = Beat.bars
    var surface = 0
    var clock24 = false
    var sites = [Site(name: "YT Music", url: "https://music.youtube.com"), Site(name: "YouTube", url: "https://www.youtube.com"), Site(name: "Spotify", url: "https://open.spotify.com"), Site(name: "GitHub", url: "https://github.com")]
    var todos: [Todo] = []
    var snippets: [Snippet] = []
    var clips: [Clip] = []
    var shelf: [URL] = []
    var apps: [URL] = []
    var reminders: [Reminder] = []
    var city = ""
    var world = "Asia/Tokyo"
    var keepClips = true
    /// Pieces left and right of the notch: the song or a running timer. Otherwise it hides in the notch.
    var wings = true
    /// New screenshots go to the clipboard tab, recordings and AirDrop files onto the shelf.
    var autoShelf = true
    /// Says when an agent finishes or needs the person, and when Focus, power, headphones and the like change.
    var news = true
    /// The line being sung, below the closed notch.
    var lyrics = false
    /// The browser for saved sites. Empty means the one macOS uses.
    var browser = "com.brave.Browser"
    /// Banners of other apps come out of the notch. Off until the person wants it, since their words are read for that.
    var messages = false
    /// Only says which app it is.
    var messagesPrivate = false
    /// Newer versions from GitHub are installed by themselves.
    var autoUpdate = true
    /// The version that ran last, to say when it has changed.
    var ran = ""
    /// Agent messages the person put away.
    var put: [String] = []
    var hidden: [Tab] = []
    var welcomed = false
    var tab = Tab.music

    init() {}
    /// Anything missing or unreadable keeps its usual value, so that an old file never loses the rest.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ v: inout T) { if let x = try? c.decode(T.self, forKey: k) { v = x } }
        get(.surface, &surface); get(.clock24, &clock24); get(.sites, &sites); get(.todos, &todos); get(.snippets, &snippets)
        get(.clips, &clips); get(.shelf, &shelf); get(.apps, &apps); get(.reminders, &reminders); get(.city, &city); get(.world, &world)
        get(.keepClips, &keepClips); get(.wings, &wings); get(.autoShelf, &autoShelf); get(.news, &news); get(.lyrics, &lyrics); get(.put, &put); get(.browser, &browser); get(.beat, &beat); get(.autoUpdate, &autoUpdate); get(.messages, &messages); get(.messagesPrivate, &messagesPrivate); get(.ran, &ran); get(.hidden, &hidden); get(.welcomed, &welcomed); get(.tab, &tab)
    }
}

enum Store {
    static let dir: URL = {
        let base = ProcessInfo.processInfo.environment["NOTCH_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Dynamic Notch")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return base
    }()
    private static var file: URL { dir.appendingPathComponent("settings.json") }
    static func load() -> Config {
        guard let d = try? Data(contentsOf: file) else { return Config() }
        if let c = try? JSONDecoder().decode(Config.self, from: d) { return c }
        try? FileManager.default.moveItem(at: file, to: dir.appendingPathComponent("settings-unreadable-\(Int(Date().timeIntervalSince1970)).json"))
        return Config()
    }
    static func save(_ c: Config) {
        var c = c
        if !c.keepClips { c.clips = [] }
        if let d = try? JSONEncoder().encode(c) { try? d.write(to: file, options: .atomic) }
    }
}
