import AppKit
import AVFoundation
import NotchCore
import ServiceManagement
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
    @ObservedObject var media: Media
    var body: some View {
        if let n = media.now {
            VStack(spacing: 10) {
                HStack(spacing: 14) {
                    Button { open(n.bundle) } label: { Art(image: media.art, size: 84) }.help("Open the player")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(n.title).font(.system(size: 18, weight: .bold)).lineLimit(1)
                        Text(n.artist).font(.system(size: 14)).foregroundStyle(media.tint).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    RoundButton(icon: "backward.fill", size: 17) { media.command(5) }
                    RoundButton(icon: n.playing ? "pause.fill" : "play.fill", size: 24) { media.command(2) }
                    RoundButton(icon: "forward.fill", size: 17) { media.command(4) }
                }
                TimelineView(.animation(minimumInterval: 1 / 60, paused: !n.playing)) { t in
                    let at = n.position(t.date)
                    VStack(spacing: 3) {
                        Wave(part: n.duration > 0 ? at / n.duration : 0, moving: n.playing, tint: media.tint) { media.seek($0 * n.duration) }.frame(height: 18)
                        HStack { Text(clock(at)); Spacer(); Text("-" + clock(n.duration - at)) }.font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(dim)
                        if !media.lines.isEmpty { Words(lines: media.lines, at: at) }
                    }
                }
            }
        } else {
            Empty(icon: "music.note", text: media.works ? "Nothing is playing" : "macOS does not say what is playing")
        }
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
struct Words: View {
    let lines: [LyricLine], at: Double
    var body: some View {
        let i = lines.lastIndex { $0.at <= at + 0.2 } ?? 0
        VStack(alignment: .leading, spacing: 5) {
            ForEach(max(i - 1, 0)..<min(max(i - 1, 0) + 4, lines.count), id: \.self) { k in
                Text(lines[k].text.isEmpty ? "♪" : lines[k].text).font(.system(size: 14, weight: .semibold)).lineLimit(1).opacity(k == i ? 1 : 0.3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).animation(.easeOut(duration: 0.3), value: i).padding(.top, 4)
    }
}

// MARK: Web and launcher

struct WebPage: View {
    @ObservedObject var model: Model
    @State private var new = ""
    var body: some View {
        VStack(spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(model.config.sites.prefix(8)) { s in
                    Button { if let u = URL(string: s.url) { NSWorkspace.shared.open(u) } } label: {
                        HStack(spacing: 7) {
                            Text(s.name.prefix(1).uppercased()).font(.system(size: 13, weight: .bold)).frame(width: 24, height: 24).background(Color(hue: Double(abs(s.name.unicodeScalars.reduce(0) { $0 + Int($1.value) }) % 100) / 100, saturation: 0.6, brightness: 0.7), in: RoundedRectangle(cornerRadius: 7))
                            Text(s.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                            Spacer(minLength: 0)
                        }.padding(.horizontal, 9).frame(height: 42).card().contentShape(Rectangle())
                    }.contextMenu { Button("Remove") { model.config.sites.removeAll { $0.id == s.id } } }
                }
            }
            Field(hint: "Add a site: type an address and press Return", text: $new) {
                let t = new.trimmingCharacters(in: .whitespaces)
                let full = t.contains("://") ? t : "https://\(t)"
                guard t.contains("."), !t.contains(" "), let u = URL(string: full), let h = u.host, ["http", "https"].contains(u.scheme) else { return }
                model.config.sites.append(Site(name: (h.hasPrefix("www.") ? String(h.dropFirst(4)) : h).components(separatedBy: ".")[0].capitalized, url: full))
                new = ""
            }
        }
    }
}
struct LaunchPage: View {
    @ObservedObject var model: Model
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                big("camera", "Screenshot") { shoot(["-c"]) }
                big("scissors", "Snip") { shoot(["-i", "-c"]) }
                big("record.circle", "Record") { shoot(["-i", "-U"]) }
            }
            HStack(spacing: 10) {
                ForEach(0..<6, id: \.self) { i in
                    if i < model.config.apps.count {
                        let a = model.config.apps[i]
                        Button { NSWorkspace.shared.openApplication(at: a, configuration: NSWorkspace.OpenConfiguration()) } label: {
                            VStack(spacing: 5) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: a.path)).resizable().frame(width: 50, height: 50)
                                Text(a.deletingPathExtension().lastPathComponent).font(.system(size: 11)).lineLimit(1)
                            }.frame(maxWidth: .infinity)
                        }.contextMenu { Button("Remove") { model.config.apps.remove(at: i) } }
                    } else {
                        Button { choose(model, apps: true) { model.config.apps = Array((model.config.apps + $0).prefix(6)) } } label: {
                            VStack(spacing: 5) {
                                RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.25), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])).frame(width: 50, height: 50).overlay { Image(systemName: "plus").foregroundStyle(dim) }
                                Text("Add").font(.system(size: 11)).foregroundStyle(dim)
                            }.frame(maxWidth: .infinity).contentShape(Rectangle())
                        }
                    }
                }
            }
        }
    }
    private func big(_ icon: String, _ text: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Label(text, systemImage: icon).font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 46).card().contentShape(Rectangle()) }
    }
    /// macOS' own tool. Pictures go to the clipboard, and from there into the clipboard tab.
    private func shoot(_ a: [String]) {
        (NSApp.delegate as? Island)?.setOpen(false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            let p = Process()
            (p.executableURL, p.arguments) = (URL(fileURLWithPath: "/usr/sbin/screencapture"), a)
            try? p.run()
        }
    }
}

// MARK: Agents

struct AgentsPage: View {
    @ObservedObject var agents: AgentWatch
    var body: some View {
        if agents.all.isEmpty { Empty(icon: "terminal", text: "Claude Code and Codex sessions show up here") } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    count(.needs, "needs you", .orange); count(.works, "working", .blue); count(.done, "done", .green)
                }
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(agents.all) { a in
                            HStack(spacing: 10) {
                                Image(systemName: a.mood == .needs ? "bell.fill" : a.mood == .works ? (a.codex ? "terminal" : "sparkles") : "checkmark").foregroundStyle(tint(a.mood)).frame(width: 34, height: 34).background(tint(a.mood).opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(a.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                                    Text(a.detail).font(.system(size: 12)).foregroundStyle(tint(a.mood)).lineLimit(1)
                                }
                                Spacer(minLength: 6)
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(age(a.since)).font(.system(size: 11).monospacedDigit())
                                    Text(a.project).font(.system(size: 11)).foregroundStyle(dim).lineLimit(1)
                                }
                            }.padding(8).card()
                        }
                    }
                }.scrollIndicators(.never)
            }
        }
    }
    private func tint(_ m: Agent.Mood) -> Color { m == .needs ? .orange : m == .works ? Color(red: 0.45, green: 0.7, blue: 1) : .green }
    @ViewBuilder private func count(_ m: Agent.Mood, _ t: String, _ c: Color) -> some View {
        let n = agents.all.filter { $0.mood == m }.count
        if n > 0 { Text("\(n) \(t)").font(.system(size: 12, weight: .semibold)).foregroundStyle(tint(m)).padding(.horizontal, 10).frame(height: 24).background(c.opacity(0.18), in: Capsule()) }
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
                Pill(text: "Browse", icon: "folder") { choose(model) { add($0) } }
                Pill(text: phone.running ? "Close phone" : "Phone", icon: "iphone", on: phone.running) {
                    if phone.running { withAnimation { phone.stop() } } else {
                        phone.got = { model.config.shelf.append($0) }
                        withAnimation { phone.start(model.config.shelf.filter { f in var d: ObjCBool = false; return FileManager.default.fileExists(atPath: f.path, isDirectory: &d) && !d.boolValue }) }
                    }
                }
                if !model.config.shelf.isEmpty {
                    Pill(text: zipping ? "Packing" : "ZIP", icon: "archivebox") { zip() }
                    RoundButton(icon: "trash") { model.config.shelf = [] }
                }
            }
            if phone.running {
                HStack(spacing: 18) {
                    if let u = phone.url, let i = Phone.code(u) { Image(nsImage: i).interpolation(.none).resizable().frame(width: 170, height: 170).clipShape(RoundedRectangle(cornerRadius: 12)) }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(phone.note).font(.system(size: 15, weight: .semibold))
                        Text("Get the shelf's files on your phone, or send files to this Mac. Both must be on the same Wi-Fi. It ends when the notch closes.").font(.system(size: 12)).foregroundStyle(dim)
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
                                Thumb(file: f).frame(width: 72, height: 72)
                                Text(f.lastPathComponent).font(.system(size: 11)).lineLimit(1).truncationMode(.middle).frame(width: 84)
                            }
                            .padding(6).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                            .overlay { DragOut(files: [f]) { NSWorkspace.shared.open(f) } }
                            .overlay(alignment: .topTrailing) { RoundButton(icon: "xmark", size: 9) { model.config.shelf.removeAll { $0 == f } } }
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
        let drag = c.kind == .files ? c.files : Clips.file(c).map { [$0] } ?? []
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: copied == c.id ? "checkmark" : icon)
                Text(copied == c.id ? "Copied" : title ?? name).lineLimit(1)
                Spacer(minLength: 0)
                if c.kind == .text || c.kind == .link, title == nil { RoundButton(icon: "bookmark", size: 10) { model.config.snippets.insert(Snippet(text: c.text), at: 0) } }
                RoundButton(icon: "xmark", size: 10, go: remove)
            }.font(.system(size: 12, weight: .semibold)).padding(.horizontal, 10).frame(height: 32).background(tint.opacity(0.3))
            Group {
                switch c.kind {
                case .image: if let f = Clips.file(c) { Thumb(file: f).frame(maxWidth: .infinity, maxHeight: .infinity) }
                case .files: VStack(alignment: .leading) { Thumb(file: c.files[0]).frame(width: 50, height: 50); Text(c.files.map(\.lastPathComponent).joined(separator: ", ")).lineLimit(3) }
                case .colour: RoundedRectangle(cornerRadius: 10).fill(Color(hex: c.text)).overlay { Text(c.text).bold().shadow(radius: 3) }
                default: Text(c.text.prefix(400)).lineLimit(7)
                }
            }
            .font(.system(size: 12)).padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
            .overlay { DragOut(files: drag) { model.clips.copy(c); copied = c.id; DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if copied == c.id { copied = nil } } } }
        }.frame(width: 168).background(.white.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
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
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in Controls(model: model) }
    }
}
private struct Controls: View {
    @ObservedObject var model: Model
    @State private var bump = 0
    var body: some View {
        let s = model.sample
        HStack(spacing: 10) {
            Tall(icon: "sun.max.fill", value: s ? 0.8 : Brightness.level ?? 0) { Brightness.set($0); bump += 1 }
            Tall(icon: "speaker.wave.2.fill", value: s ? 0.6 : Sound.out.isMuted ? 0 : Sound.out.level ?? 0) { Sound.out.set($0); Sound.out.mute($0 == 0); bump += 1 }
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    tile("wifi", "Wi-Fi", s || Radio.wifi, more: "com.apple.wifi-settings-extension") { Radio.setWifi(!Radio.wifi) }
                    tile("wave.3.right", "Bluetooth", s || Radio.bluetooth, more: "com.apple.BluetoothSettings") { Radio.setBluetooth(!Radio.bluetooth) }
                    if s || NightShift.available { tile("moon.fill", "Night Shift", !s && NightShift.on) { NightShift.set(!NightShift.on) } }
                }
                HStack(spacing: 8) {
                    tile(!s && Sound.out.isMuted ? "speaker.slash.fill" : "speaker.fill", "Mute", !s && Sound.out.isMuted) { Sound.out.mute(!Sound.out.isMuted) }
                    if s || Grey.available { tile("circle.lefthalf.filled", "B&W screen", !s && Grey.on) { Grey.set(!Grey.on) } }
                    tile("moon.stars.fill", "Extra dim", model.dim > 0, note: model.dim > 0 ? "\(Int((1 - 0.9 * model.dim) * 100))% light" : "Off") { model.dim = model.dim == 0 ? 0.4 : model.dim < 0.6 ? 0.7 : model.dim < 0.9 ? 1 : 0 }
                }
                HStack(spacing: 8) {
                    tile("bell.slash.fill", "Focus", false, note: "Open settings") { openPane("com.apple.Focus-Settings.extension") }
                    tile("leaf.fill", "Low power", !s && ProcessInfo.processInfo.isLowPowerModeEnabled, note: "Open settings") { openPane("com.apple.Battery-Settings.extension") }
                    tile("lock.fill", "Sleep screen", false, note: "Now") {
                        let p = Process()
                        (p.executableURL, p.arguments) = (URL(fileURLWithPath: "/usr/bin/pmset"), ["displaysleepnow"])
                        try? p.run()
                    }
                }
            }.frame(maxWidth: .infinity)
        }.frame(maxWidth: .infinity)
    }
    private func tile(_ icon: String, _ name: String, _ on: Bool, note: String? = nil, more: String? = nil, _ go: @escaping () -> Void) -> some View {
        Button { go(); bump += 1 } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 13, weight: .semibold)).frame(width: 30, height: 30).background(on ? Color.blue : .white.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    Text(note ?? (on ? "On" : "Off")).font(.system(size: 11)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 9).frame(maxWidth: .infinity).frame(height: 70).card(on).contentShape(Rectangle())
        }.overlay(alignment: .topTrailing) { if let m = more { RoundButton(icon: "chevron.right", size: 9) { openPane(m) }.padding(4) } }
    }
}
struct Tall: View {
    let icon: String, value: Double
    let set: (Double) -> Void
    @State private var pull: Double?
    var body: some View {
        GeometryReader { g in
            let v = pull ?? value
            ZStack(alignment: .bottom) {
                Color.white.opacity(0.09)
                Color.white.frame(height: g.size.height * v)
                VStack {
                    Text("\(Int((v * 100).rounded()))%").font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(v > 0.9 ? .black : .white)
                    Spacer()
                    Image(systemName: icon).font(.system(size: 17)).foregroundStyle(v > 0.14 ? .black : .white)
                }.padding(.vertical, 13)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous)).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { let x = (1 - $0.location.y / g.size.height).clamped(0, 1); pull = x; set(x) }.onEnded { _ in pull = nil })
        }.frame(width: 68)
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
                VStack(alignment: .leading, spacing: 8) {
                    Text(calls.mic || calls.camera ? "On a call" : "No call right now").font(.system(size: 15, weight: .bold))
                    Text(calls.denied ? "Allow the camera in System Settings > Privacy & Security." : "Control-Option-M mutes you in every app.").font(.system(size: 12)).foregroundStyle(dim)
                    line("speaker.wave.2.fill", Sound.out.name)
                    line("mic.fill", Sound.mic.name)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.frame(maxHeight: .infinity)
    }
    private func line(_ i: String, _ t: String) -> some View { Label(t, systemImage: i).font(.system(size: 12)).lineLimit(1).padding(.horizontal, 12).frame(maxWidth: .infinity, alignment: .leading).frame(height: 36).card() }
    private func round(_ i: String, _ c: Color, _ a: String, _ b: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            VStack(spacing: 6) {
                Image(systemName: i).font(.system(size: 26)).frame(width: 84, height: 84).background(c.opacity(0.18), in: Circle()).overlay { Circle().strokeBorder(c.opacity(0.8), lineWidth: 2) }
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

struct SettingsView: View {
    unowned let island: Island
    @ObservedObject var model: Model
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var copied = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !model.allowed {
                    row("One permission is needed", "To show volume and brightness here instead of macOS' own display, allow Dynamic Notch under Accessibility. It then sees key presses, but only acts on volume, brightness, desktop switching and Control-Option-M. Nothing is stored or sent.") {
                        Pill(text: "Allow", on: true) { _ = KeyTap.allowed(ask: true); openPane("com.apple.preference.security?Privacy_Accessibility") }
                    }.padding(10).background(.orange.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
                }
                row("Start with the Mac", "Open the notch when you sign in.") {
                    Toggle("", isOn: $login).toggleStyle(.switch).labelsHidden().onChange(of: login) { _, on in
                        do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() } catch { login = SMAppService.mainApp.status == .enabled }
                    }
                }
                row("Surface", "The panel's colour. Beside the notch it is always black.") {
                    ForEach(Array(["Black", "Graphite", "Rosé", "Lavender", "Peach"].enumerated()), id: \.0) { i, n in Pill(text: n, on: model.config.surface == i) { model.config.surface = i } }
                }
                row("Music beside the notch", "Cover and bars while something plays. Off keeps the notch plain.") { toggle($model.config.sideMusic) }
                row("24-hour clock", nil) { toggle($model.config.clock24) }
                row("Keep the clipboard", "Remember copied things after a restart.") { toggle($model.config.keepClips) }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Tabs").font(.system(size: 13, weight: .semibold))
                    HStack(spacing: 5) {
                        ForEach(Tab.allCases) { t in
                            let shown = !model.config.hidden.contains(t)
                            Button { if shown { if model.tabs.count > 1 { model.config.hidden.append(t) } } else { model.config.hidden.removeAll { $0 == t } } } label: {
                                Image(systemName: t.icon).font(.system(size: 14)).frame(width: 40, height: 32).background(.white.opacity(shown ? 0.2 : 0.05), in: RoundedRectangle(cornerRadius: 9)).opacity(shown ? 1 : 0.4)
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
                row("Dynamic Notch \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")", nil) { Pill(text: "Quit") { NSApp.terminate(nil) } }
            }.padding(.bottom, 6)
        }.scrollIndicators(.never)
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
