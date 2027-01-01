import AppKit
import Contacts
import AVFoundation
import NotchCore
import SwiftUI
import UniformTypeIdentifiers

private let dim = Color.white.opacity(0.55)
private func clock(_ s: Double) -> String { let n = Int(max(s, 0)); return n >= 3600 ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) : String(format: "%d:%02d", n / 60, n % 60) }
@MainActor private func openPane(_ id: String) { if let u = URL(string: "x-apple.systempreferences:\(id)") { NSWorkspace.shared.open(u) } }
/// File dialogs keep the panel open while they are up.
@MainActor private func choose(_ m: Model, apps: Bool = false, _ got: @escaping ([URL]) -> Void) {
    let p = NSOpenPanel()
    (p.allowsMultipleSelection, p.canChooseDirectories, p.level) = (true, !apps, .modalPanel)
    if apps { p.allowedContentTypes = [.application]; p.directoryURL = URL(fileURLWithPath: "/Applications") }
    m.holds += 1
    NSApp.activate(ignoringOtherApps: true)
    p.begin { r in
        MainActor.assumeIsolated {
            m.holds -= 1
            if r == .OK { got(p.urls) }
        }
    }
}

// MARK: Music

struct MusicPage: View {
    @ObservedObject var model: Model
    @ObservedObject var media: Media
    var body: some View {
        if let n = media.now {
            VStack(spacing: 10) {
                HStack(spacing: 14) {
                    Button { open(n.bundle) } label: { Art(image: media.art, size: 62, app: n.bundle) }.help("Open the player")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(n.title).font(.system(size: 15, weight: .bold)).lineLimit(1)
                        Text(n.artist).font(.system(size: 12)).foregroundStyle(media.tint).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    RoundButton(icon: model.config.lyrics ? "quote.bubble.fill" : "quote.bubble", size: 13) { model.config.lyrics.toggle() }
                        .opacity(model.config.lyrics ? 1 : 0.5).help(model.config.lyrics ? "Lyrics on the closed notch: on" : "Lyrics on the closed notch: off")
                    Group {
                        RoundButton(icon: "backward.fill", size: 14) { media.previous() }.help(n.previous ? "Previous" : "Back to the start")
                        RoundButton(icon: n.playing ? "pause.fill" : "play.fill", size: 19) { media.command(2) }
                        RoundButton(icon: "forward.fill", size: 14) { media.next() }.help(n.next ? "Next" : "To the end. This player has no next button, so its autoplay takes over.")
                    }
                }
                TimelineView(.animation(minimumInterval: 1 / 60, paused: !n.playing)) { t in
                    let at = n.position(t.date)
                    VStack(spacing: 3) {
                        Wave(part: n.duration > 0 ? at / n.duration : 0, moving: n.playing, tint: media.tint) { media.seek($0 * n.duration) }.frame(height: 18)
                        HStack { Text(clock(at)); Spacer(); Text("-" + clock(n.duration - at)) }.font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(dim)
                        if media.lines.isEmpty, media.plain.isEmpty, !media.search.isEmpty { Text(media.search).font(.system(size: 11)).foregroundStyle(dim) }
                    }
                }
                .overlay(alignment: .bottom) { if !media.lines.isEmpty { sync } }
                if !media.lines.isEmpty { Words(lines: media.lines, now: n, still: media.syncing) { k in if media.syncing { withAnimation { media.sync(line: k) } } else { media.seek(media.lines[k].at) } } }
                if media.lines.isEmpty, !media.plain.isEmpty {
                    Text("Nobody has timed these lyrics yet, so they cannot follow, jump or be synced.").font(.system(size: 11)).foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
                    ScrollView { Text(media.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.8)).frame(maxWidth: .infinity, alignment: .leading) }.scrollIndicators(.never)
                }
            }
        } else {
            Empty(icon: "music.note", text: media.works ? "Nothing is playing" : "macOS does not say what is playing")
        }
    }
    /// Between the two times: puts the lyrics right when they run ahead or behind.
    private var sync: some View {
        Button { withAnimation(.easeOut(duration: 0.2)) { media.syncing.toggle() } } label: {
            HStack(spacing: 4) {
                Image(systemName: media.syncing ? "hand.tap.fill" : "metronome").font(.system(size: 10, weight: .semibold))
                Text(media.syncing ? "Click a line the moment it begins · Cancel" : media.shift != 0 ? "Synced \(shiftText(media.shift))" : media.loose ? "Sync, timing may be off" : "Sync")
            }
            .font(.system(size: 11, weight: .medium)).foregroundStyle(media.syncing ? .black : media.loose ? .orange : .white.opacity(0.7))
            .padding(.horizontal, 9).frame(height: 18).background(media.syncing ? media.tint : .white.opacity(0.1), in: Capsule()).contentShape(Capsule())
        }.help("Lyrics too early or too late? Press this, then click the line that is being sung.")
    }
    private func open(_ id: String?) {
        if let i = id, let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: i) { NSWorkspace.shared.open(u) }
    }
}
struct Wave: View {
    let part: Double, moving: Bool, tint: Color
    let seek: (Double) -> Void
    @State private var pull: Double?
    var body: some View {
        GeometryReader { g in
            let at = (pull ?? part).clamped(0, 1) * g.size.width, t = Date().timeIntervalSinceReferenceDate
            Canvas { c, s in
                let m = s.height / 2
                var p = Path()
                p.move(to: CGPoint(x: 0, y: m))
                for x in stride(from: 0, through: at, by: 2) {
                    let edge = min(x / 10, (at - x) / 10, 1)
                    p.addLine(to: CGPoint(x: x, y: m + sin(x / 7 - (moving ? t * 3 : 0)) * 3.5 * edge * (moving ? 1 : 0)))
                }
                c.stroke(p, with: .color(tint), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                c.fill(Path(roundedRect: CGRect(x: at + 5, y: m - 1.5, width: max(s.width - at - 5, 0), height: 3), cornerRadius: 1.5), with: .color(.white.opacity(0.2)))
                c.fill(Path(roundedRect: CGRect(x: at - 1.5, y: m - 7, width: 4, height: 14), cornerRadius: 2), with: .color(.white))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { pull = $0.location.x / g.size.width }.onEnded { seek(($0.location.x / g.size.width).clamped(0, 1)); pull = nil })
        }
    }
}
/// The whole song. It follows the singing, and a click on a line takes the song there.
struct Words: View {
    let lines: [LyricLine], now: Media.Now
    /// Keeps the lines where they are, so that none runs away from the mouse.
    var still = false
    let go: (Int) -> Void
    @State private var over: Int?
    @State private var inside = false
    /// Scrolling by hand stops the following for a moment.
    @State private var hold = Date.distantPast
    @State private var wheel: Any?
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.2)) { t in
            let i = lines.lastIndex { $0.at <= now.position(t.date) + 0.2 } ?? 0
            ScrollViewReader { r in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(lines.indices, id: \.self) { k in
                            Button { hold = .distantPast; go(k) } label: {
                                Group {
                                    if k == i { Sung(lines: lines, i: k, now: now, size: 12, weight: .semibold, room: Model.panel.width - 44, leading: true) } else {
                                        Text(lines[k].text.isEmpty ? "♪" : lines[k].text).font(.system(size: 12, weight: .semibold)).lineLimit(1).opacity(over == k ? 0.85 : 0.3)
                                    }
                                }
                                .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 21, alignment: .leading)
                                .background(.white.opacity(over == k ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
                            }
                            .onHover { if $0 { over = k } else if over == k { over = nil } }
                            .help(still ? "This line begins now" : "Play from here").id(k)
                        }
                    }
                }
                .scrollIndicators(.never).padding(.horizontal, -8)
                .onAppear { r.scrollTo(i, anchor: .center) }
                .onChange(of: i) { _, n in if hold < Date(), !still { withAnimation(.easeOut(duration: 0.3)) { r.scrollTo(n, anchor: .center) } } }
            }
        }
        .onHover { inside = $0 }
        .onAppear { wheel = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in if inside { hold = Date().addingTimeInterval(4) }; return e } }
        .onDisappear { if let w = wheel { NSEvent.removeMonitor(w) }; wheel = nil }
    }
}

// MARK: Web and launcher

struct WebPage: View {
    @ObservedObject var model: Model
    @State private var adding = false
    @State private var name = ""
    @State private var address = ""
    @State private var wrong = false
    var body: some View {
        if adding {
            VStack(alignment: .leading, spacing: 8) {
                Text("Add a website").font(.system(size: 13, weight: .bold))
                Field(hint: "Address, such as example.com", text: $address, done: save)
                Field(hint: "Name (optional)", text: $name, done: save)
                HStack(spacing: 6) {
                    Text(wrong ? "That is not a web address" : "").font(.system(size: 11)).foregroundStyle(.orange)
                    Spacer()
                    Pill(text: "Cancel") { close() }
                    Pill(text: "Save", on: true, go: save)
                }
            }
            // Typing an address can take longer than the mouse stays.
            .onAppear { model.holds += 1 }.onDisappear { model.holds -= 1 }
        } else {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 3), spacing: 7) {
                    ForEach(model.config.sites) { s in SiteTile(site: s, visit: { model.visit(s) }) { model.config.sites.removeAll { $0.id == s.id } } }
                    Button { adding = true } label: {
                        Label("Add website", systemImage: "plus").font(.system(size: 12, weight: .medium)).foregroundStyle(dim).frame(maxWidth: .infinity).frame(height: 38)
                            .background(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.25), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))).contentShape(Rectangle())
                    }
                }
            }.scrollIndicators(.never)
        }
    }
    private func close() { (adding, wrong, name, address) = (false, false, "", "") }
    private func save() {
        let t = address.trimmingCharacters(in: .whitespaces), n = name.trimmingCharacters(in: .whitespaces)
        let full = t.contains("://") ? t : "https://\(t)"
        guard t.contains("."), !t.contains(" "), let u = URL(string: full), let h = u.host, ["http", "https"].contains(u.scheme) else { wrong = true; return }
        model.config.sites.append(Site(name: n.isEmpty ? (h.hasPrefix("www.") ? String(h.dropFirst(4)) : h).components(separatedBy: ".")[0].capitalized : n, url: full))
        close()
    }
}
/// The sites' own icons, asked from the sites themselves and kept in the app's folder.
@MainActor final class SiteIcons: ObservableObject {
    static let shared = SiteIcons()
    @Published private(set) var icons: [String: NSImage] = [:]
    private var asked: [String: Date] = [:]
    private static let web: URLSession = {
        // No cookies: the visit is only for the icon.
        let c = URLSessionConfiguration.ephemeral
        (c.httpShouldSetCookies, c.timeoutIntervalForRequest) = (false, 12)
        // Some sites show browsers they do not know a page without icons.
        c.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"]
        return URLSession(configuration: c)
    }()
    func want(_ site: Site) {
        guard let u = URL(string: site.url), let host = u.host, icons[host] == nil, asked[host].map({ Date().timeIntervalSince($0) > 600 }) ?? true else { return }
        asked[host] = Date()
        let kept = Store.dir.appendingPathComponent("icons").appendingPathComponent(safeName(host) + ".icon")
        if let d = try? Data(contentsOf: kept), let i = NSImage(data: d) { icons[host] = i; return }
        Task {
            guard let (d, i) = await Self.fetch(u) else { return }
            icons[host] = i
            try? FileManager.default.createDirectory(at: kept.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? d.write(to: kept, options: .atomic)
        }
    }
    static func fetch(_ site: URL) async -> (Data, NSImage)? {
        guard let root = URL(string: "/", relativeTo: site)?.absoluteURL else { return nil }
        var tries: [URL] = []
        if let (d, r) = try? await web.data(from: site) { tries = Array(siteIcons(String(decoding: d.prefix(3_000_000), as: UTF8.self), base: r.url ?? site).prefix(4)) }
        tries += [root.appendingPathComponent("apple-touch-icon.png"), root.appendingPathComponent("favicon.ico")]
        for t in tries {
            guard let (d, r) = try? await web.data(from: t), (r as? HTTPURLResponse)?.statusCode == 200, d.count < 2_000_000, let i = NSImage(data: d), i.isValid, i.size.width > 0 else { continue }
            return (d, i)
        }
        return nil
    }
}
private struct SiteTile: View {
    let site: Site, visit: () -> Void, remove: () -> Void
    @ObservedObject private var icons = SiteIcons.shared
    @State private var over = false
    var body: some View {
        Button(action: visit) {
            HStack(spacing: 7) {
                if let i = URL(string: site.url)?.host.flatMap({ icons.icons[$0] }) { Image(nsImage: i).resizable().interpolation(.high).scaledToFit().frame(width: 22, height: 22).clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous)) }
                else { Text(site.name.prefix(1).uppercased()).font(.system(size: 12, weight: .bold)).frame(width: 22, height: 22).background(Color(hue: Double(abs(site.name.unicodeScalars.reduce(0) { $0 + Int($1.value) }) % 100) / 100, saturation: 0.6, brightness: 0.7), in: RoundedRectangle(cornerRadius: 7)) }
                Text(site.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Spacer(minLength: 0)
            }.padding(.horizontal, 8).frame(height: 38).card().contentShape(Rectangle())
        }
        .overlay(alignment: .trailing) { if over { RoundButton(icon: "xmark", size: 9, go: remove).padding(.trailing, 5).help("Remove") } }
        .onHover { over = $0 }
        .onAppear { icons.want(site) }
        .contextMenu { Button("Remove", action: remove) }
    }
}
struct LaunchPage: View {
    @ObservedObject var model: Model
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                big("camera", "Screenshot") { shoot([]) }
                big("scissors", "Snip") { shoot(["-i"]) }
                big("record.circle", "Record") {
                    (NSApp.delegate as? Island)?.setOpen(false)
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app"))
                }
            }
            HStack(spacing: 10) {
                ForEach(0..<6, id: \.self) { i in
                    if i < model.config.apps.count {
                        let a = model.config.apps[i]
                        Button { NSWorkspace.shared.openApplication(at: a, configuration: NSWorkspace.OpenConfiguration()) } label: {
                            VStack(spacing: 5) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: a.path)).resizable().frame(width: 40, height: 40)
                                Text(a.deletingPathExtension().lastPathComponent).font(.system(size: 11)).lineLimit(1)
                            }.frame(maxWidth: .infinity)
                        }.contextMenu { Button("Remove") { model.config.apps.remove(at: i) } }
                    } else {
                        Button { choose(model, apps: true) { model.config.apps = Array((model.config.apps + $0).prefix(6)) } } label: {
                            VStack(spacing: 5) {
                                RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.25), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])).frame(width: 40, height: 40).overlay { Image(systemName: "plus").foregroundStyle(dim) }
                                Text("Add").font(.system(size: 11)).foregroundStyle(dim)
                            }.frame(maxWidth: .infinity).contentShape(Rectangle())
                        }
                    }
                }
            }
        }
    }
    private func big(_ icon: String, _ text: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Label(text, systemImage: icon).font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 36).card().contentShape(Rectangle()) }
    }
    /// macOS' own tool. The picture is saved where screenshots always go, and lands in the clipboard tab.
    private func shoot(_ a: [String]) {
        let island = NSApp.delegate as? Island, m = model
        island?.setOpen(false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            let f = DateFormatter()
            (f.locale, f.dateFormat) = (Locale(identifier: "en_US_POSIX"), "yyyy-MM-dd 'at' HH.mm.ss")
            let to = free(Catcher.captures, "Screenshot \(f.string(from: Date())).png"), p = Process()
            (p.executableURL, p.arguments) = (URL(fileURLWithPath: "/usr/sbin/screencapture"), a + [to.path])
            p.terminationHandler = { _ in
                DispatchQueue.main.async {
                    // Escape leaves no file, and neither does a missing permission.
                    guard FileManager.default.fileExists(atPath: to.path) else { if a.isEmpty { island?.say("Allow Screen Recording in Settings") }; return }
                    m.clips.keep(shot: to)
                    // Ready to paste as well.
                    m.clips.copy(Clip(kind: .image, files: [to]))
                }
            }
            try? p.run()
        }
    }
}

// MARK: Agents

struct AgentsPage: View {
    @ObservedObject var model: Model
    @ObservedObject var agents: AgentWatch
    var body: some View {
        let list = model.shown(agents.all)
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                ForEach(Agent.Kind.allCases, id: \.self) { app($0) }
                if list.contains(where: { $0.mood != .works }) { RoundButton(icon: "trash", size: 12) { withAnimation { model.putAway(list) } }.help("Clear all messages. Running tasks stay.") }
            }
            if list.isEmpty { Empty(icon: "terminal", text: "Nothing is running right now") } else {
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(list) { a in
                            HStack(spacing: 9) {
                                icon(a.kind).overlay(alignment: .bottomTrailing) { Circle().fill(tint(a.mood)).frame(width: 8, height: 8).overlay { Circle().strokeBorder(.black, lineWidth: 1) } }.help(a.kind.rawValue)
                                VStack(alignment: .leading, spacing: 1) {
                                    if a.title != a.kind.rawValue { Text(a.title).font(.system(size: 12, weight: .semibold)).lineLimit(1) }
                                    Text(a.detail).font(.system(size: 11)).foregroundStyle(tint(a.mood)).lineLimit(1)
                                }
                                Spacer(minLength: 6)
                                VStack(alignment: .trailing, spacing: 1) {
                                    Text(age(a.since)).font(.system(size: 10).monospacedDigit())
                                    if !a.project.isEmpty { Text(a.project).font(.system(size: 10)).foregroundStyle(dim).lineLimit(1) }
                                }
                                if a.mood != .works { RoundButton(icon: "xmark", size: 9) { withAnimation { model.putAway([a]) } }.help("Remove") }
                            }.padding(.horizontal, 7).padding(.vertical, 5).card()
                        }
                    }
                }.scrollIndicators(.never)
            }
        }
    }
    @ViewBuilder private func icon(_ k: Agent.Kind) -> some View {
        if let at = k.place { Image(nsImage: NSWorkspace.shared.icon(forFile: at.path)).resizable().frame(width: 26, height: 26) } else { Image(systemName: "terminal").frame(width: 26, height: 26) }
    }
    /// One for each app: how it is doing, and a click opens it.
    private func app(_ k: Agent.Kind) -> some View {
        let at = k.place
        let mine = model.shown(agents.all).filter { $0.kind == k }, top = mine.map(\.mood).min { $0.rawValue < $1.rawValue }
        let state = top == .needs ? "Needs you" : top == .works ? "Working" : top == .done ? "Finished" : at == nil ? "Not installed" : "Idle"
        return Button { if let at { NSWorkspace.shared.openApplication(at: at, configuration: NSWorkspace.OpenConfiguration()) } } label: {
            HStack(spacing: 7) {
                icon(k)
                Text(state).font(.system(size: 11, weight: .medium)).foregroundStyle(top.map(tint) ?? dim).lineLimit(1)
                Spacer(minLength: 0)
            }.padding(.horizontal, 8).frame(height: 40).card().contentShape(Rectangle())
        }.help(at == nil ? k.rawValue : "Open \(k.rawValue)").accessibilityLabel("\(k.rawValue), \(state)")
    }
    private func tint(_ m: Agent.Mood) -> Color { m == .needs ? .orange : m == .works ? Color(red: 0.45, green: 0.7, blue: 1) : .green }
}
extension Agent.Kind {
    var place: URL? { bundles.lazy.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first }
    /// Codex comes inside the ChatGPT app, and Antigravity in two editions.
    var bundles: [String] {
        switch self {
        case .claude: ["com.anthropic.claudefordesktop"]
        case .codex: ["com.openai.codex", "com.openai.chat"]
        case .antigravity: ["com.google.antigravity", "com.google.antigravity-ide"]
        }
    }
}
private func age(_ d: Date) -> String {
    let s = Int(max(Date().timeIntervalSince(d), 0))
    return s < 60 ? "now" : s < 3600 ? "\(s / 60)m" : s < 86400 ? "\(s / 3600)h" : "\(s / 86400)d"
}

// MARK: Shelf

struct ShelfPage: View {
    @ObservedObject var model: Model
    @ObservedObject var phone: Phone
    @State private var over = false
    @State private var zipping = false
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Text("Shelf").font(.system(size: 15, weight: .bold))
                Text(model.config.shelf.isEmpty ? "" : "\(model.config.shelf.count)").foregroundStyle(dim)
                Spacer()
                if !model.config.shelf.isEmpty { Pill(text: "AirDrop", icon: "square.and.arrow.up") { AirDrop.send(model.config.shelf) } }
                Pill(text: "Receive", icon: "square.and.arrow.down") { AirDrop.receive() }
                Pill(text: phone.running ? "Close" : "Phone", icon: "iphone", on: phone.running) {
                    if phone.running { withAnimation { phone.stop() } } else {
                        phone.got = { model.shelve($0) }
                        withAnimation { phone.start(model.config.shelf.filter { f in var d: ObjCBool = false; return FileManager.default.fileExists(atPath: f.path, isDirectory: &d) && !d.boolValue }) }
                    }
                }
                RoundButton(icon: "plus", size: 12) { choose(model) { add($0) } }.help("Add files")
                if !model.config.shelf.isEmpty {
                    RoundButton(icon: zipping ? "hourglass" : "archivebox", size: 12) { zip() }.help("Pack into a ZIP")
                    RoundButton(icon: "trash", size: 12) { model.config.shelf = [] }.help("Empty the shelf. The files stay where they are.")
                }
            }
            if phone.running {
                HStack(spacing: 18) {
                    if let u = phone.url, let i = Phone.code(u) { Image(nsImage: i).interpolation(.none).resizable().frame(width: 112, height: 112).clipShape(RoundedRectangle(cornerRadius: 10)) }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(phone.note).font(.system(size: 13, weight: .semibold))
                        Text("Get the shelf's files on your phone, or send files to this Mac. Both must be on the same Wi-Fi. It ends when the notch closes.").font(.system(size: 11)).foregroundStyle(dim)
                    }
                    Spacer()
                }.onAppear { model.holds += 1 }.onDisappear { model.holds -= 1 }
            } else if model.config.shelf.isEmpty {
                Empty(icon: "tray.and.arrow.down", text: phone.note.isEmpty ? "Drop files here, or drag them onto the notch" : phone.note)
                    .background(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(over ? 0.7 : 0.2), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(model.config.shelf, id: \.self) { f in
                            VStack(spacing: 5) {
                                Thumb(file: f).frame(width: 58, height: 52)
                                Text(f.lastPathComponent).font(.system(size: 11)).lineLimit(1).truncationMode(.middle).frame(width: 76)
                            }
                            .padding(6).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                            .overlay { DragOut(files: [f]) { NSWorkspace.shared.open(f) } }
                            .overlay(alignment: .topTrailing) { RoundButton(icon: "xmark", size: 9) { model.config.shelf.removeAll { $0 == f } } }
                            .overlay(alignment: .topLeading) { RoundButton(icon: "square.and.arrow.up", size: 9) { AirDrop.send([f]) }.help("AirDrop this file") }
                        }
                    }
                }.scrollIndicators(.never)
            }
        }
        .dropDestination(for: URL.self) { u, _ in add(u.filter(\.isFileURL)); return true } isTargeted: { over = $0 }
    }
    private func add(_ u: [URL]) { for f in u where !model.config.shelf.contains(f) { model.config.shelf.append(f) } }
    private func zip() {
        guard !zipping, let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return }
        zipping = true
        let files = model.config.shelf
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Self.pack(files, dir)
            DispatchQueue.main.async { zipping = false; if let r { NSWorkspace.shared.activateFileViewerSelecting([r]) } else { NSSound.beep() } }
        }
    }
    nonisolated static func pack(_ files: [URL], _ dir: URL) -> URL? {
        let fm = FileManager.default, box = fm.temporaryDirectory.appendingPathComponent("notch-zip-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: box) }
        guard (try? fm.createDirectory(at: box, withIntermediateDirectories: true)) != nil else { return nil }
        for f in files where fm.fileExists(atPath: f.path) { guard (try? fm.copyItem(at: f, to: free(box, f.lastPathComponent))) != nil else { return nil } }
        let to = free(dir, "Shelf.zip"), p = Process()
        (p.executableURL, p.arguments) = (URL(fileURLWithPath: "/usr/bin/ditto"), ["-c", "-k", "--norsrc", box.path, to.path])
        guard (try? p.run()) != nil else { return nil }
        p.waitUntilExit()
        return p.terminationStatus == 0 ? to : nil
    }
}
struct Thumb: View {
    let file: URL
    @State private var image: NSImage?
    var body: some View {
        Image(nsImage: image ?? NSWorkspace.shared.icon(forFile: file.path)).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 6))
            .task(id: file) {
                guard UTType(filenameExtension: file.pathExtension)?.conforms(to: .image) == true else { return }
                let f = file
                image = await Task.detached { () -> NSImage? in
                    let o = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 200, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary
                    guard let s = CGImageSourceCreateWithURL(f as CFURL, nil), let c = CGImageSourceCreateThumbnailAtIndex(s, 0, o) else { return nil }
                    return NSImage(cgImage: c, size: .zero)
                }.value
            }
    }
}

// MARK: Clipboard

struct ClipsPage: View {
    @ObservedObject var model: Model
    @State private var kind: ClipKind?
    @State private var snips = false
    @State private var copied: UUID?
    var body: some View {
        let list = model.config.clips.filter { kind == nil || $0.kind == kind }
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Pill(text: "All", on: kind == nil && !snips) { (kind, snips) = (nil, false) }
                ForEach([(ClipKind.text, "Text"), (.link, "Links"), (.image, "Images"), (.files, "Files")], id: \.1) { k in Pill(text: k.1, on: kind == k.0 && !snips) { (kind, snips) = (k.0, false) } }
                Pill(text: "Snippets", on: snips) { snips = true }
                Spacer()
                if !snips, !model.config.clips.isEmpty { Pill(text: "Clear") { for c in model.config.clips { model.clips.remove(c, model) } } }
            }
            if snips ? model.config.snippets.isEmpty : list.isEmpty {
                Empty(icon: snips ? "bookmark" : "clipboard", text: snips ? "Save a copied text with its bookmark button" : "What you copy shows up here")
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 10) {
                        if snips { ForEach(model.config.snippets) { s in card(Clip(id: s.id, kind: .text, text: s.text), "Snippet") { model.config.snippets.removeAll { $0.id == s.id } } } }
                        else { ForEach(list) { c in card(c, nil) { model.clips.remove(c, model) } } }
                    }
                }.scrollIndicators(.never)
            }
        }
    }
    private func card(_ c: Clip, _ title: String?, _ remove: @escaping () -> Void) -> some View {
        let (icon, name, tint): (String, String, Color) = switch c.kind {
        case .text: ("text.alignleft", "Text", .gray)
        case .link: ("link", "Link", .blue)
        case .colour: ("paintpalette", "Colour", .purple)
        case .files: ("doc.on.doc", c.files.count == 1 ? "File" : "\(c.files.count) files", .orange)
        case .image: ("photo", "Image", .green)
        }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: copied == c.id ? "checkmark" : icon)
                Text(copied == c.id ? "Copied" : title ?? (c.kind == .image && !c.files.isEmpty ? "Screenshot" : name)).lineLimit(1)
                Spacer(minLength: 0)
                if c.kind == .text || c.kind == .link, title == nil { RoundButton(icon: "bookmark", size: 10) { model.config.snippets.insert(Snippet(text: c.text), at: 0) } }
                RoundButton(icon: "xmark", size: 10, go: remove)
            }.font(.system(size: 12, weight: .semibold)).padding(.horizontal, 10).frame(height: 26).background(tint.opacity(0.3))
            Group {
                switch c.kind {
                case .image: if let f = Clips.file(c) { Thumb(file: f).frame(maxWidth: .infinity, maxHeight: .infinity) }
                case .files: VStack(alignment: .leading) { Thumb(file: c.files[0]).frame(width: 36, height: 36); Text(c.files.map(\.lastPathComponent).joined(separator: ", ")).lineLimit(2) }
                case .colour: RoundedRectangle(cornerRadius: 10).fill(Color(hex: c.text)).overlay { Text(c.text).bold().shadow(radius: 3) }
                default: Text(c.text.prefix(400)).lineLimit(5)
                }
            }
            .font(.system(size: 11)).padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
            .overlay { DragOut(files: [], parcel: { Clips.parcel(c) }) { model.clips.copy(c); copied = c.id; DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if copied == c.id { copied = nil } } } }
        }.frame(width: 140).background(.white.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# \n"))
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        let n = UInt64(s.prefix(6), radix: 16) ?? 0
        self.init(red: Double(n >> 16 & 255) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255)
    }
}

// MARK: Controls

struct ControlsPage: View {
    @ObservedObject var model: Model
    var body: some View {
        // Other apps change these too, so they are read again and again while the page is up.
        TimelineView(.periodic(from: .now, by: 0.5)) { t in Controls(model: model, calls: model.calls, at: t.date) }
    }
}
private struct Controls: View {
    @ObservedObject var model: Model
    @ObservedObject var calls: Calls
    /// Only there so that each tick draws again.
    let at: Date
    @State private var bump = 0
    var body: some View {
        let s = model.sample
        HStack(spacing: 9) {
            Slide(name: "Brightness", icon: "sun.max.fill", upright: true, value: s ? 0.8 : Brightness.level) { Brightness.set($0); bump += 1 }
            Slide(name: "Sound", icon: !s && Sound.out.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", upright: true, value: s ? 0.6 : !Sound.out.settable ? nil : Sound.out.isMuted ? 0 : Sound.out.level) { Sound.out.set($0); Sound.out.mute($0 == 0); bump += 1 }
            // Plain rows: beside the sliders a lazy grid takes too little width, which cut the names off.
            VStack(spacing: 7) {
                HStack(spacing: 7) {
                    tile("wifi", "Wi-Fi", s || Radio.wifi) { Radio.setWifi(!Radio.wifi) }
                    tile("bluetooth", "Bluetooth", s || Radio.bluetooth) { Radio.setBluetooth(!Radio.bluetooth) }
                    tile(calls.muted ? "mic.slash.fill" : "mic.fill", calls.muted ? "Mic off" : "Mic on", !calls.muted) { calls.toggleMute() }.help("Turns the microphone off and on for every app")
                    tile("video.fill", calls.camera ? "In use" : "Camera", calls.camera) { openPane("com.apple.preference.security?Privacy_Camera") }.help("Choose which apps may use the camera. macOS has no switch for all of them at once.")
                }
                HStack(spacing: 7) {
                    tile(!s && Sound.out.isMuted ? "speaker.slash.fill" : "speaker.fill", "Mute", !s && Sound.out.isMuted) { Sound.out.mute(!Sound.out.isMuted) }
                    tile("lock.fill", "Sleep", false) {
                        let p = Process()
                        (p.executableURL, p.arguments) = (URL(fileURLWithPath: "/usr/bin/pmset"), ["displaysleepnow"])
                        try? p.run()
                    }.help("Turns the screen off")
                    if s || NightShift.available { tile("moon.fill", "Night Shift", !s && NightShift.on) { NightShift.set(!NightShift.on) } }
                    if s || Grey.available { tile("circle.lefthalf.filled", "B&W", !s && Grey.on) { Grey.set(!Grey.on) } }
                }
                HStack(spacing: 7) {
                    tile("moon.stars.fill", model.dim > 0 ? "\(Int((1 - 0.9 * model.dim) * 100))% light" : "Extra dim", model.dim > 0) { model.dim = model.dim == 0 ? 0.4 : model.dim < 0.6 ? 0.7 : model.dim < 0.9 ? 1 : 0 }
                    tile("bell.slash.fill", "Focus", false) { openPane("com.apple.Focus-Settings.extension") }.help("Opens Focus settings")
                    tile("leaf.fill", "Low power", !s && ProcessInfo.processInfo.isLowPowerModeEnabled) { openPane("com.apple.Battery-Settings.extension") }.help("Opens Battery settings")
                    Color.clear.frame(maxWidth: .infinity).frame(height: 51)
                }
            }.frame(maxWidth: .infinity)
        }
    }
    /// Apple keeps the Bluetooth sign out of its symbols, but hands it out by name.
    @ViewBuilder private func symbol(_ n: String) -> some View {
        if n == "bluetooth", let i = NSImage(named: NSImage.bluetoothTemplateName) { Image(nsImage: i).renderingMode(.template).resizable().scaledToFit().frame(height: 17) } else { Image(systemName: n) }
    }
    private func tile(_ icon: String, _ name: String, _ on: Bool, _ go: @escaping () -> Void) -> some View {
        Button { go(); bump += 1 } label: {
            VStack(spacing: 3) {
                symbol(icon).font(.system(size: 13, weight: .medium)).frame(width: 26, height: 26).background(on ? Color.blue : .white.opacity(0.12), in: Circle())
                Text(name).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            }.padding(.horizontal, 3).frame(maxWidth: .infinity).frame(height: 51).card().contentShape(Rectangle())
        }
    }
}
/// Drag it, click it, or scroll over it. Without a value there is nothing to set, such as the volume of some HDMI screens.
struct Slide: View {
    let name: String, icon: String
    var label = false, upright = false
    let value: Double?
    let set: (Double) -> Void
    @State private var pull: Double?
    @State private var ends: DispatchWorkItem?
    var body: some View {
        GeometryReader { g in
            let v = pull ?? value ?? 0
            ZStack {
                Color.white.opacity(0.1)
                words(v, .white)
                // The same in black, but only as far as the slider is filled.
                ZStack { Color.white; words(v, .black) }.mask(alignment: upright ? .bottom : .leading) { Rectangle().frame(width: upright ? nil : g.size.width * v, height: upright ? g.size.height * v : nil) }
            }
            .clipShape(RoundedRectangle(cornerRadius: upright ? 17 : 11, style: .continuous))
            .overlay { if value != nil { Grip(name: name, upright: upright, to: { move($0) }, by: { move((pull ?? value ?? 0) + $0) }) } }
        }.frame(width: upright ? 54 : nil, height: upright ? nil : 30)
    }
    @ViewBuilder private func words(_ v: Double, _ c: Color) -> some View {
        let number = Text(value == nil ? "–" : "\(Int((v * 100).rounded()))%").monospacedDigit().fixedSize(), picture = Image(systemName: icon).font(.system(size: upright ? 16 : 13, weight: .semibold))
        Group {
            if upright { VStack { number; Spacer(minLength: 0); picture.frame(height: 20) }.padding(.vertical, 12).frame(maxWidth: .infinity) } else {
                HStack(spacing: 8) {
                    picture
                    if label { Text(name).lineLimit(1) }
                    Spacer(minLength: 0)
                    number
                }.padding(.horizontal, 11).frame(maxHeight: .infinity)
            }
        }.font(.system(size: 11, weight: .semibold)).foregroundStyle(c)
    }
    /// The hand's own value counts until it has rested, since the Mac rounds what it is given.
    private func move(_ to: Double) {
        let x = to.clamped(0, 1)
        pull = x
        set(x)
        ends?.cancel()
        let w = DispatchWorkItem { pull = nil }
        ends = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
    }
}
/// SwiftUI has no scroll wheel, so the slider's mouse work is done here.
struct Grip: NSViewRepresentable {
    let name: String, upright: Bool
    let to: (Double) -> Void, by: (Double) -> Void
    func makeNSView(context: Context) -> Pad { Pad() }
    func updateNSView(_ v: Pad, context: Context) { (v.name, v.upright, v.to, v.by) = (name, upright, to, by) }
    final class Pad: NSView {
        var name = "", upright = false, to: (Double) -> Void = { _ in }, by: (Double) -> Void = { _ in }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        private func at(_ e: NSEvent) {
            let p = convert(e.locationInWindow, from: nil)
            to(upright ? p.y / max(bounds.height, 1) : p.x / max(bounds.width, 1))
        }
        override func mouseDown(with e: NSEvent) { at(e) }
        override func mouseDragged(with e: NSEvent) { at(e) }
        override func scrollWheel(with e: NSEvent) {
            // What rolls on after the fingers are gone would overshoot.
            guard e.momentumPhase.isEmpty else { return }
            let d = scrollStep(dx: e.scrollingDeltaX, dy: e.scrollingDeltaY, precise: e.hasPreciseScrollingDeltas, inverted: e.isDirectionInvertedFromDevice)
            if d != 0 { by(d) }
        }
    }
}

// MARK: Calls

struct CallsPage: View {
    @ObservedObject var calls: Calls
    var body: some View {
        HStack(spacing: 18) {
            HStack(spacing: 20) {
                round(calls.muted ? "mic.slash.fill" : "mic.fill", calls.muted ? .red : calls.mic ? .green : .white, calls.muted ? "Muted" : calls.mic ? "In use" : "Ready", calls.muted ? "Unmute" : "Mute") { calls.toggleMute() }
                round("video.fill", calls.camera || calls.preview != nil ? .green : .white, calls.camera ? "In use" : calls.preview != nil ? "Checking" : "Ready", calls.preview == nil ? "Check" : "Stop") { calls.toggleCamera() }
            }
            if let p = calls.preview { Preview(session: p).clipShape(RoundedRectangle(cornerRadius: 16)) } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(calls.mic || calls.camera ? "On a call" : "No call right now").font(.system(size: 13, weight: .bold))
                        Spacer(minLength: 0)
                        Pill(text: "Camera access") { openPane("com.apple.preference.security?Privacy_Camera") }.help("macOS has no switch for the whole camera, only one for each app")
                    }
                    Text(calls.denied ? "Allow the camera in System Settings > Privacy & Security." : "Control-Option-M mutes you in every app.").font(.system(size: 11)).foregroundStyle(dim)
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        VStack(spacing: 6) {
                            Slide(name: Sound.out.name, icon: "speaker.wave.2.fill", label: true, value: !Sound.out.settable ? nil : Sound.out.isMuted ? 0 : Sound.out.level) { Sound.out.set($0); Sound.out.mute($0 == 0) }
                            Slide(name: Sound.mic.name, icon: "mic.fill", label: true, value: !Sound.mic.settable ? nil : calls.muted ? 0 : Sound.mic.level) { Sound.mic.set($0); Sound.mic.mute($0 == 0); calls.look() }
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.frame(maxHeight: .infinity)
    }
    private func round(_ i: String, _ c: Color, _ a: String, _ b: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            VStack(spacing: 6) {
                Image(systemName: i).font(.system(size: 20)).frame(width: 58, height: 58).background(c.opacity(0.18), in: Circle()).overlay { Circle().strokeBorder(c.opacity(0.8), lineWidth: 2) }
                Text(a).font(.system(size: 12, weight: .semibold)).foregroundStyle(c)
                Text(b).font(.system(size: 12))
            }.contentShape(Rectangle())
        }
    }
}
struct Preview: NSViewRepresentable {
    let session: AVCaptureSession
    func makeNSView(context: Context) -> NSView {
        let v = NSView(), l = AVCaptureVideoPreviewLayer(session: session)
        l.videoGravity = .resizeAspectFill
        (v.layer, v.wantsLayer) = (l, true)
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {}
}

// MARK: Settings

struct UpdateRow: View {
    @ObservedObject var model: Model
    @ObservedObject var updater: Updater
    private var about: String {
        switch updater.state {
        case .idle: "Looks at GitHub once a day and installs while you are away."
        case .looking: "Looking…"
        case .current: "This is the newest version."
        case .fetching(let v): "Getting version \(v)…"
        case .ready(let v): "Version \(v) is ready. It goes in when you are away for two minutes, or right now."
        case .failed(let w): w
        }
    }
    var body: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Update automatically").font(.system(size: 13, weight: .semibold))
                Text(about).font(.system(size: 11)).foregroundStyle(dim).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            if case .ready = updater.state { Pill(text: "Update now", on: true) { updater.install() } } else { Pill(text: "Check") { updater.look() } }
            Toggle("", isOn: $model.config.autoUpdate).toggleStyle(.switch).labelsHidden()
        }
    }
}
/// What was synced when, with a way to take each back.
struct SyncLog: View {
    @ObservedObject var media: Media
    @ObservedObject var syncs: Syncs
    @State var shown = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Lyric syncs").font(.system(size: 13, weight: .semibold))
                    Text(syncs.all.isEmpty ? "Songs you put in time with the Sync button are listed here." : "\(syncs.all.count) so far. Removing one takes the song back to how it was before.").font(.system(size: 11)).foregroundStyle(dim)
                }
                Spacer(minLength: 10)
                if !syncs.all.isEmpty { Pill(text: shown ? "Hide" : "Show") { withAnimation { shown.toggle() } } }
            }
            if shown {
                VStack(spacing: 4) {
                    ForEach(syncs.all) { s in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(s.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                Text(s.artist).font(.system(size: 10)).foregroundStyle(dim).lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            Text(shiftText(s.shift)).font(.system(size: 11, weight: .semibold).monospacedDigit())
                            Text(s.at.formatted(.dateTime.day().month(.abbreviated).hour().minute())).font(.system(size: 10)).foregroundStyle(dim)
                            RoundButton(icon: "xmark", size: 9) { withAnimation { media.forget(s) } }.help("Remove")
                        }.padding(.horizontal, 9).padding(.vertical, 5).card()
                    }
                }
            }
        }
    }
}

struct SettingsView: View {
    @State private var contacts = Faces.status
    unowned let island: Island
    @ObservedObject var model: Model
    @State private var login = Login.on
    @State private var trouble: String?
    @State private var copied = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !model.allowed {
                    row("One permission is needed", "To show volume and brightness here instead of macOS' own display, allow Dynamic Notch under Accessibility. It then sees key presses, but only acts on volume, brightness, desktop switching and Control-Option-M. Nothing is stored or sent.\nAlready switched on there? Then macOS means an older copy: select it, remove it with the minus button, and press Allow again.") {
                        Pill(text: "Allow", on: true) { _ = KeyTap.allowed(ask: true); openPane("com.apple.preference.security?Privacy_Accessibility") }
                    }.padding(10).background(.orange.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
                }
                row("Start with the Mac", trouble ?? "Open the notch when you sign in.") {
                    Toggle("", isOn: $login).toggleStyle(.switch).labelsHidden().onChange(of: login) { _, on in
                        guard on != Login.on else { return }
                        do { try Login.set(on); trouble = nil } catch { trouble = "macOS refused: \(error.localizedDescription)"; login = Login.on }
                    }
                }
                row("Surface", "The panel's colour. Beside the notch it is always black.") {
                    ForEach(Array(["Black", "Graphite", "Rosé", "Lavender", "Peach"].enumerated()), id: \.0) { i, n in
                        Button { model.config.surface = i } label: {
                            Circle().fill(Model.inks[i]).frame(width: 22, height: 22).overlay { Circle().strokeBorder(.white.opacity(model.config.surface == i ? 1 : 0.3), lineWidth: model.config.surface == i ? 2 : 1) }.contentShape(Circle())
                        }.help(n).accessibilityLabel(n)
                    }
                }
                row("Extend beside the notch", "The cover and a wave while something plays, or a running timer. Otherwise it stays hidden in the notch.") { toggle($model.config.wings) }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Beat animation").font(.system(size: 13, weight: .semibold))
                    HStack(spacing: 6) {
                        ForEach(Beat.allCases) { b in
                            let on = model.config.beat == b
                            Button { model.config.beat = b } label: {
                                VStack(spacing: 5) {
                                    Beats(style: b, on: true, tint: on ? model.media.tint : .white.opacity(0.75)).frame(width: 22, height: 15)
                                    Text(b.name).font(.system(size: 10, weight: .medium)).opacity(on ? 1 : 0.6)
                                }
                                .frame(maxWidth: .infinity).frame(height: 44).background(.white.opacity(on ? 0.18 : 0.06), in: RoundedRectangle(cornerRadius: 10))
                                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(on ? 0.7 : 0), lineWidth: 1.2) }.contentShape(Rectangle())
                            }.accessibilityLabel("\(b.name) beat animation")
                        }
                    }
                }
                row("Catch new files", island.catcher.denied.isEmpty ? "New screenshots go to the clipboard tab, recordings and AirDrop files to the shelf." : "macOS does not let the app see \(island.catcher.denied.map(\.lastPathComponent).joined(separator: " and ")). Allow it under Files & Folders.") {
                    if !island.catcher.denied.isEmpty { Pill(text: "Allow", on: true) { openPane("com.apple.preference.security?Privacy_FilesAndFolders") } }
                    toggle($model.config.autoShelf)
                }
                row("Lyrics on the closed notch", "The line being sung, just below the notch. \(Behind.allowed ? "Folds away while text or icons are behind it." : "Folds away over every window. With Screen Recording allowed it can tell plain areas from text.")") {
                    if !Behind.allowed { Pill(text: "Allow", on: true) { _ = CGRequestScreenCaptureAccess(); openPane("com.apple.preference.security?Privacy_ScreenCapture") } }
                    toggle($model.config.lyrics)
                }
                row("Say what happens", "When an AI agent finishes or needs you, and when Focus, the charger, headphones, the microphone, Wi-Fi, Bluetooth or AirDrop change.") { toggle($model.config.news) }
                SyncLog(media: model.media, syncs: model.media.syncs)
                row("Messages from other apps", !model.allowed ? "Needs the Accessibility permission above." : island.notices.gaveUp ? "This does not work with your version of macOS at the moment, so macOS shows its own banners again. Switch it off and on to try once more." : "Notifications come out of the notch instead of the corner. Click one to open it. They still go to Notification Center, and Do Not Disturb counts. Read on this Mac only, never kept.") { toggle($model.config.messages) }
                if model.config.messages { row("Hide what they say", "Shows only which app it is.") { toggle($model.config.messagesPrivate) } }
                if model.config.messages, !model.config.messagesPrivate { row("Pictures of the senders", contacts == .authorized ? "From Contacts, for those with the same name there. Others show their initials." : "Senders show their initials. With Contacts allowed, their pictures.") {
                    if contacts != .authorized { Pill(text: "Allow", on: true) { Task { if Faces.status == .notDetermined { await Faces.ask() } else { openPane("com.apple.preference.security?Privacy_Contacts") }; contacts = Faces.status } } }
                } }
                if model.config.messages, !model.config.messagesPrivate { row("Senders of messages without a banner", Mailbox.allowed ? "Allowed. WhatsApp from Safari shows who wrote when you rest the mouse on the notch." : "macOS shows no banner for some web apps, such as WhatsApp from Safari. With Full Disk Access the notch can look up the newest one in Notification Center and say who wrote. It reads nothing else and keeps nothing. Already on there? Remove it with the minus button and add it again. Then open the app again.") {
                    if !Mailbox.allowed { Pill(text: "Allow", on: true) { openPane("com.apple.preference.security?Privacy_AllFiles") } }
                } }
                row("Open sites in", nil) {
                    Menu(browsers.first { $0.id == model.config.browser }?.name ?? "Default browser") {
                        Button("Default browser") { model.config.browser = "" }
                        ForEach(browsers, id: \.id) { b in Button(b.name) { model.config.browser = b.id } }
                    }.menuStyle(.button).fixedSize()
                }
                row("24-hour clock", nil) { toggle($model.config.clock24) }
                row("Keep the clipboard", "Remember copied things after a restart.") { toggle($model.config.keepClips) }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Tabs").font(.system(size: 13, weight: .semibold))
                    HStack(spacing: 5) {
                        ForEach(Tab.allCases) { t in
                            let shown = !model.config.hidden.contains(t)
                            Button { if shown { if model.tabs.count > 1 { model.config.hidden.append(t) } } else { model.config.hidden.removeAll { $0 == t } } } label: {
                                Image(systemName: t.icon).font(.system(size: 14)).frame(width: 36, height: 28).background(.white.opacity(shown ? 0.2 : 0.05), in: RoundedRectangle(cornerRadius: 9)).opacity(shown ? 1 : 0.4)
                            }.help(t.name)
                        }
                    }
                }
                row("Something wrong?", "Copies technical details: sizes, permission and recent events. No names, songs or texts.") {
                    Pill(text: copied ? "Copied" : "Copy details") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.details, forType: .string)
                        copied = true
                    }
                }
                UpdateRow(model: model, updater: model.updater)
                row("Dynamic Notch \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")", nil) { Pill(text: "Quit") { NSApp.terminate(nil) } }
            }.padding(.bottom, 6)
        }.scrollIndicators(.never)
    }
    private var browsers: [(id: String, name: String)] {
        NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "https://example.com")!).compactMap { u in
            Bundle(url: u)?.bundleIdentifier.map { ($0, u.deletingPathExtension().lastPathComponent) }
        }
    }
    private func toggle(_ b: Binding<Bool>) -> some View { Toggle("", isOn: b).toggleStyle(.switch).labelsHidden() }
    private func row<V: View>(_ t: String, _ about: String?, @ViewBuilder _ v: () -> V) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(t).font(.system(size: 13, weight: .semibold))
                if let a = about { Text(a).font(.system(size: 11)).foregroundStyle(dim).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 10)
            v()
        }
    }
}
