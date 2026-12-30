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
        case .agents: "terminal"
        case .shelf: "folder"
        case .clips: "clipboard"
        case .widgets: "square.grid.2x2"
        case .controls: "slider.horizontal.3"
        case .launch: "circle.grid.3x3"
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

struct Config: Codable, Equatable {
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
    var sideMusic = false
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
        get(.keepClips, &keepClips); get(.sideMusic, &sideMusic); get(.hidden, &hidden); get(.welcomed, &welcomed); get(.tab, &tab)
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
