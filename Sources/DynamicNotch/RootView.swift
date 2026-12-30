import NotchCore
import SwiftUI

/// Hangs from the top edge: small outward curves above, round corners below.
struct NotchShape: Shape {
    var top: CGFloat, bottom: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(top, bottom) }
        set { (top, bottom) = (newValue.first, newValue.second) }
    }
    func path(in r: CGRect) -> Path {
        let t = min(top, r.height / 2), b = min(bottom, r.height - t, r.width / 2)
        var p = Path()
        p.move(to: CGPoint(x: r.minX - t, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY + t), control: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - b))
        p.addArc(center: CGPoint(x: r.minX + b, y: r.maxY - b), radius: b, startAngle: .degrees(180), endAngle: .degrees(90), clockwise: true)
        p.addLine(to: CGPoint(x: r.maxX - b, y: r.maxY))
        p.addArc(center: CGPoint(x: r.maxX - b, y: r.maxY - b), radius: b, startAngle: .degrees(90), endAngle: .degrees(0), clockwise: true)
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + t))
        p.addQuadCurve(to: CGPoint(x: r.maxX + t, y: r.minY), control: CGPoint(x: r.maxX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct RootView: View {
    unowned let island: Island
    @ObservedObject var model: Model
    @ObservedObject var media: Media

    var body: some View {
        let s = model.body, n = model.place.notch
        let shape = NotchShape(top: model.open ? 9 : model.hud != nil || model.notice != nil ? 5 : 0, bottom: model.open ? 26 : 11)
        ZStack(alignment: .top) {
            // Black beside the notch, so that the two are one piece. The colour starts below it.
            shape.fill(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: min(n.height / s.height, 1)), .init(color: model.open ? model.ink : .black, location: 1)], startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(model.open ? 0.45 : 0), radius: 14, y: 5)
            Group {
                if model.open {
                    VStack(spacing: 0) {
                        if let h = model.hud { HudView(hud: h, notch: n, wing: model.place.wing) } else { TabBar(model: model, agents: model.agents) }
                        Group {
                            if model.settings { SettingsView(island: island, model: model) } else { Page(model: model) }
                        }
                        .padding(EdgeInsets(top: 10, leading: 16, bottom: 14, trailing: 16))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    }
                    .transition(.opacity.combined(with: .offset(y: -12)))
                } else if let h = model.hud {
                    HudView(hud: h, notch: n, wing: model.place.wing).transition(.opacity)
                } else if let t = model.notice {
                    Text(t).font(.system(size: 13, weight: .medium)).lineLimit(1).padding(.horizontal, 18)
                        .frame(height: 38).padding(.top, n.height).transition(.opacity)
                } else if s.width > n.width {
                    SideMusic(media: media, notch: n).transition(.opacity)
                }
            }
            .frame(width: s.width, height: s.height)
            .clipShape(NotchShape(top: 0, bottom: model.open ? 26 : 11))
        }
        .frame(width: s.width, height: s.height)
        // A screen without a notch shows nothing at rest.
        .opacity(model.place.real || s != model.place.idle ? 1 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .ignoresSafeArea()
    }
}

/// Left of the notch what it is, right of it how much.
struct HudView: View {
    let hud: Hud, notch: CGSize, wing: CGFloat
    var body: some View {
        let v = hud.muted ? 0 : hud.level
        HStack(spacing: 0) {
            Image(systemName: hud.icon).font(.system(size: 15, weight: .semibold)).contentTransition(.symbolEffect(.replace)).frame(width: wing)
            Color.clear.frame(width: notch.width)
            HStack(spacing: 6) {
                Capsule().fill(.white.opacity(0.22)).frame(width: 30, height: 5)
                    .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: max(30 * v, v > 0 ? 5 : 0), height: 5) }
                Text("\(Int((v * 100).rounded()))").font(.system(size: 11, weight: .semibold).monospacedDigit()).contentTransition(.numericText(value: v)).fixedSize().frame(width: 22, alignment: .leading)
            }.frame(width: wing)
        }
        .frame(height: notch.height)
        .frame(maxWidth: .infinity)
    }
}

struct SideMusic: View {
    @ObservedObject var media: Media
    let notch: CGSize
    var body: some View {
        HStack(spacing: 0) {
            Art(image: media.art, size: 20).frame(width: 38)
            Color.clear.frame(width: notch.width)
            Bars(on: media.now?.playing == true, tint: media.tint).frame(width: 16, height: 14).frame(width: 38)
        }.frame(height: notch.height)
    }
}

/// The tabs sit left and right of the notch, where nothing covers them.
struct TabBar: View {
    @ObservedObject var model: Model
    @ObservedObject var agents: AgentWatch
    var body: some View {
        let t = model.tabs, half = (t.count + 2) / 2
        HStack(spacing: 0) {
            row(Array(t.prefix(half)), gear: false)
            Color.clear.frame(width: model.place.notch.width + 12)
            row(Array(t.dropFirst(half)), gear: true)
        }.frame(height: model.place.notch.height)
    }
    private func row(_ t: [Tab], gear: Bool) -> some View {
        HStack(spacing: 6) {
            ForEach(t) { x in
                button(x.icon, x.name, on: !model.settings && model.tab == x, dot: x == .agents && agents.all.contains { $0.mood == .needs }) { model.settings = false; model.tab = x }
            }
            if gear { button("gearshape", "Settings", on: model.settings, dot: !model.allowed) { model.settings.toggle() } }
        }.frame(maxWidth: .infinity)
    }
    private func button(_ icon: String, _ name: String, on: Bool, dot: Bool, _ go: @escaping () -> Void) -> some View {
        Button { withAnimation(.spring(response: 0.32, dampingFraction: 0.85), go) } label: {
            Image(systemName: icon).font(.system(size: 13, weight: .medium)).opacity(on ? 1 : 0.5)
                .frame(width: 30, height: 24)
                .background(on ? .white.opacity(0.14) : .clear, in: Capsule())
                .overlay(alignment: .topTrailing) { if dot { Circle().fill(.orange).frame(width: 6, height: 6) } }
                .contentShape(Rectangle())
        }.help(name)
    }
}

struct Page: View {
    @ObservedObject var model: Model
    var body: some View {
        switch model.tab {
        case .music: MusicPage(media: model.media)
        case .web: WebPage(model: model)
        case .agents: AgentsPage(agents: model.agents)
        case .shelf: ShelfPage(model: model, phone: model.phone)
        case .clips: ClipsPage(model: model)
        case .widgets: WidgetsPage(model: model, w: model.widgets)
        case .controls: ControlsPage(model: model)
        case .launch: LaunchPage(model: model)
        case .calls: CallsPage(calls: model.calls)
        }
    }
}

// MARK: Pieces used in several places

struct Card: ViewModifier {
    var on = false
    func body(content: Content) -> some View {
        content.background(on ? Color(red: 0.13, green: 0.34, blue: 0.62) : Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
extension View {
    func card(_ on: Bool = false) -> some View { modifier(Card(on: on)) }
}
struct Pill: View {
    let text: String
    var icon: String?
    var on = false
    let go: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: go) {
            HStack(spacing: 5) {
                if let i = icon { Image(systemName: i) }
                Text(text).lineLimit(1)
            }
            .font(.system(size: 12, weight: .medium)).padding(.horizontal, 11).frame(height: 26)
            .foregroundStyle(on ? .black : .white)
            .background(on ? Color.white : .white.opacity(over ? 0.2 : 0.11), in: Capsule())
            .contentShape(Capsule())
        }.onHover { over = $0 }
    }
}
struct RoundButton: View {
    let icon: String
    var size: CGFloat = 13
    let go: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: go) {
            Image(systemName: icon).font(.system(size: size, weight: .semibold)).frame(width: size * 2.1, height: size * 2.1)
                .background(.white.opacity(over ? 0.18 : 0), in: Circle()).contentShape(Circle())
        }.onHover { over = $0 }
    }
}
struct Empty: View {
    let icon: String, text: String
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 24))
            Text(text).font(.system(size: 13)).multilineTextAlignment(.center)
        }.foregroundStyle(.white.opacity(0.5)).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
struct Field: View {
    let hint: String
    @Binding var text: String
    let done: () -> Void
    var body: some View {
        TextField("", text: $text, prompt: Text(hint).foregroundStyle(.white.opacity(0.4))).textFieldStyle(.plain).font(.system(size: 13)).onSubmit(done)
            .padding(.horizontal, 11).frame(height: 28).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
    }
}
struct Art: View {
    let image: NSImage?
    let size: CGFloat
    var body: some View {
        Group {
            if let i = image { Image(nsImage: i).resizable().scaledToFill() } else {
                LinearGradient(colors: [.orange, .pink, .purple], startPoint: .top, endPoint: .bottom).overlay { Image(systemName: "music.note").font(.system(size: size * 0.4)) }
            }
        }.frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous))
    }
}
struct Bars: View {
    let on: Bool, tint: Color
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !on)) { t in
            Canvas { c, s in
                let n = 4, w = s.width / (CGFloat(n) * 1.7), at = t.date.timeIntervalSinceReferenceDate
                for i in 0..<n {
                    let h = on ? s.height * (0.3 + 0.7 * abs(sin(at * (2.3 + Double(i) * 0.7) + Double(i)))) : 3
                    c.fill(Path(roundedRect: CGRect(x: CGFloat(i) * w * 1.7, y: (s.height - h) / 2, width: w, height: h), cornerRadius: w / 2), with: .color(tint))
                }
            }
        }
    }
}

/// Lets real files be pulled out to other apps and websites. The files are handed over at the start, so the panel may close meanwhile.
struct DragOut: NSViewRepresentable {
    let files: [URL]
    var click: () -> Void = {}
    func makeNSView(context: Context) -> Source { Source() }
    func updateNSView(_ v: Source, context: Context) { (v.files, v.click) = (files, click) }

    final class Source: NSView, NSDraggingSource {
        var files: [URL] = [], click: () -> Void = {}
        private var from: NSPoint?
        private static var alive: Source?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with e: NSEvent) { from = e.locationInWindow }
        override func mouseUp(with e: NSEvent) { if from != nil { click() }; from = nil }
        override func mouseDragged(with e: NSEvent) {
            let there = files.filter { FileManager.default.fileExists(atPath: $0.path) }
            guard let f = from, hypot(e.locationInWindow.x - f.x, e.locationInWindow.y - f.y) > 5, !there.isEmpty else { return }
            from = nil
            Self.alive = self
            let at = convert(e.locationInWindow, from: nil)
            beginDraggingSession(with: there.enumerated().map { i, u in
                let d = NSDraggingItem(pasteboardWriter: u as NSURL)
                d.setDraggingFrame(CGRect(x: at.x - 24 + CGFloat(i * 4), y: at.y - 24, width: 48, height: 48), contents: NSWorkspace.shared.icon(forFile: u.path))
                return d
            }, event: e, source: self)
        }
        func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation { .copy }
        func draggingSession(_ s: NSDraggingSession, endedAt p: NSPoint, operation: NSDragOperation) { Self.alive = nil }
    }
}
