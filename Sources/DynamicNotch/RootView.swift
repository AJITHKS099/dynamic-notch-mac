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
    @ObservedObject var w: Widgets

    var body: some View {
        let s = model.body, n = model.place.notch
        let shape = NotchShape(top: model.open ? 9 : model.hud != nil || model.notice != nil ? 5 : 0, bottom: model.open ? 26 : 11)
        ZStack(alignment: .top) {
            // Black beside the notch, so that the two are one piece. The colour starts below it.
            shape.fill(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: min(n.height / s.height, 1)), .init(color: model.open ? model.ink : .black, location: 1)], startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(model.open ? 0.45 : 0), radius: 14, y: 5)
            // Not a Group: this has to stay the same view, so that what is new inside moves along with its edges.
            ZStack(alignment: .top) {
                if model.open {
                    VStack(spacing: 0) {
                        if let h = model.hud { HudView(hud: h, notch: n, wing: model.place.wing) } else { TabBar(model: model, agents: model.agents, calls: model.calls) }
                        Group {
                            if model.settings { SettingsView(island: island, model: model) } else if model.reading, let l = model.letter { LetterPage(letter: l) { island.openLetter() } } else { Page(model: model) }
                        }
                        .padding(EdgeInsets(top: 8, leading: 14, bottom: 13, trailing: 14))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    }
                    .transition(.opacity.combined(with: .offset(y: -12)))
                } else if let h = model.hud {
                    HudView(hud: h, notch: n, wing: model.place.wing).transition(.outOfNotch)
                } else if model.notice != nil || model.side > 0 {
                    // One view for both, so that the cover and the wave stay where they are when a message comes.
                    VStack(spacing: 0) {
                        if let t = model.notice, let c = t.count {
                            MessageRow(notice: t, count: c, wing: (s.width - n.width) / 2).frame(height: n.height).transition(.opacity)
                        } else if model.side > 0 {
                            // With a message as wide as without it, or they would move out to its edges.
                            Wings(model: model, media: media, w: w).frame(width: model.notice == nil ? nil : model.place.resting(left: model.sides.left, right: model.sides.right).width)
                                .offset(x: model.notice == nil ? 0 : (model.sides.right - model.sides.left) / 2)
                        } else { Color.clear.frame(height: n.height) }
                        if let t = model.notice {
                            NoticeView(notice: t).frame(height: t.height).transition(.opacity)
                        } else if model.singing, let now = media.now {
                            TimelineView(.periodic(from: .now, by: 0.25)) { t in
                                Sung(lines: media.lines, i: media.lines.lastIndex { $0.at <= now.position(t.date) + 0.2 }, now: now, size: 11, weight: .medium, room: s.width - 28)
                                    .foregroundStyle(media.tint)
                            }.frame(height: Model.lyricBar, alignment: .center)
                        }
                    }
                    .transition(.outOfNotch)
                }
            }
            .frame(width: s.width, height: s.height)
            .clipShape(NotchShape(top: 0, bottom: model.open ? 26 : 11))
        }
        .frame(width: s.width, height: s.height)
        .offset(x: model.shift)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: model.rest)
        // A screen without a notch shows nothing at rest.
        .opacity(model.place.real || s != model.place.idle ? 1 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .ignoresSafeArea()
    }
}

extension AnyTransition {
    /// What stands beside the notch hangs on the edges of the black shape, so it comes out from behind the notch
    /// and goes back there with them. Only the end needs a fade.
    static var outOfNotch: AnyTransition { .asymmetric(insertion: .identity, removal: .opacity) }
}

/// Left of the notch the app a message came to, right of it how many wait there.
struct MessageRow: View {
    let notice: Notice, count: Int, wing: CGFloat
    var body: some View {
        HStack(spacing: 0) {
            Group {
                if let i = notice.icon { Image(nsImage: i).resizable().interpolation(.high).frame(width: 24, height: 24) } else { Image(systemName: "message.fill").font(.system(size: 15, weight: .semibold)) }
            }.frame(width: wing)
            Spacer(minLength: 0)
            Text(count > 999 ? "999+" : "\(count)").font(.system(size: 12, weight: .bold).monospacedDigit()).contentTransition(.numericText(value: Double(count))).fixedSize()
                .padding(.horizontal, 7).frame(minWidth: 22, minHeight: 20).background(.red, in: Capsule()).frame(width: wing)
        }
    }
}

struct NoticeView: View {
    let notice: Notice
    var body: some View {
        if notice.bare { EmptyView() } else if notice.detail.isEmpty, notice.icon == nil { Text(notice.text).font(.system(size: 13, weight: .medium)).lineLimit(1).padding(.horizontal, 18) } else {
            HStack(spacing: 10) {
                // The app itself is above already when the messages are counted.
                if let who = notice.from { FaceView(name: who, size: 28) } else if notice.count == nil, let i = notice.icon { Image(nsImage: i).resizable().interpolation(.high).frame(width: 28, height: 28) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(notice.text).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    if !notice.detail.isEmpty { Text(notice.detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.75)).lineLimit(2).multilineTextAlignment(.leading) }
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 15)
        }
    }
}

/// Left of the notch what it is, right of it how much.
struct HudView: View {
    let hud: Hud, notch: CGSize, wing: CGFloat
    var body: some View {
        let v = hud.muted ? 0 : hud.level
        HStack(spacing: 0) {
            Group {
                if hud.link || hud.kind == .bluetooth || hud.kind == .airdrop { LinkSign(hud: hud).id("\(hud.kind)\(hud.text ?? "")") } else { Image(systemName: hud.icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(hud.tint).contentTransition(.symbolEffect(.replace)) }
            }.frame(width: wing)
            Spacer(minLength: 0)
            Group { if let t = hud.text { Text(t).font(.system(size: 11, weight: .semibold)).foregroundStyle(hud.tint).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 5).frame(width: wing) } else { HStack(spacing: 6) {
                Capsule().fill(.white.opacity(0.22)).frame(width: 30, height: 5)
                    .overlay(alignment: .leading) { Capsule().fill(hud.tint).frame(width: max(30 * v, v > 0 ? 5 : 0), height: 5) }
                Text("\(Int((v * 100).rounded()))").font(.system(size: 11, weight: .semibold).monospacedDigit()).contentTransition(.numericText(value: v)).fixedSize().frame(width: 22, alignment: .leading)
            }.frame(width: wing) } }
        }
        .frame(height: notch.height)
        .frame(maxWidth: .infinity)
    }
}

/// Two bars that drop in and come to rest. A little later than the pause, since some players stop for a blink between songs.
struct PauseSign: View {
    let size: CGFloat
    @State private var there = false
    var body: some View {
        HStack(spacing: size * 0.28) {
            ForEach(0..<2, id: \.self) { i in
                Capsule().frame(width: size * 0.26, height: size).scaleEffect(y: there ? 1 : 0.15).offset(y: there ? 0 : -size * 0.5)
                    .animation(.spring(response: 0.42, dampingFraction: 0.5).delay(0.25 + Double(i) * 0.09), value: there)
            }
        }.opacity(there ? 1 : 0).animation(.easeOut(duration: 0.15).delay(0.25), value: there).onAppear { there = true }
    }
}

/// Wi-Fi, Bluetooth and AirDrop: rings go out when something connects. When it goes, the sign sinks and fades.
struct LinkSign: View {
    let hud: Hud
    @State private var moved = false
    var body: some View {
        ZStack {
            if !hud.muted {
                ForEach(0..<2, id: \.self) { i in
                    Circle().stroke(hud.tint, lineWidth: 1.4).frame(width: 30, height: 30).scaleEffect(moved ? 1 : 0.35).opacity(moved ? 0 : 0.9)
                        .animation(.easeOut(duration: 0.9).delay(0.15 + Double(i) * 0.35), value: moved)
                }
            }
            Group {
                if hud.kind == .bluetooth, let i = NSImage(named: NSImage.bluetoothTemplateName) { Image(nsImage: i).renderingMode(.template).resizable().scaledToFit().frame(height: 16) }
                else { Image(systemName: hud.icon).symbolRenderingMode(.monochrome).font(.system(size: 14, weight: .semibold)) }
            }
            .foregroundStyle(hud.tint)
            .scaleEffect(hud.muted ? (moved ? 0.85 : 1.1) : (moved ? 1 : 0.4)).opacity(hud.muted && moved ? 0.5 : 1).offset(y: hud.muted && moved ? 1.5 : 0)
            .animation(.spring(response: 0.45, dampingFraction: 0.55).delay(0.1), value: moved)
        }
        .onAppear { moved = true }
    }
}

/// What stays beside the notch: the cover and a wave, or a running timer. Nothing otherwise.
struct Wings: View {
    @ObservedObject var model: Model
    @ObservedObject var media: Media
    @ObservedObject var w: Widgets
    var body: some View {
        // The places keep their size on the way back in, when the sides are already none.
        let side = model.sides, playing = model.song, out = side.left + side.right > 0
        HStack(spacing: 0) {
            Group {
                if w.timerEnd != nil, !playing { Image(systemName: "timer").font(.system(size: 13, weight: .semibold)).foregroundStyle(.orange) } else { Art(image: media.art, size: 20, app: media.now?.bundle).opacity(media.resting ? 0.55 : 1).overlay { if media.resting, w.timerEnd != nil { PauseSign(size: 11) } }.animation(.easeOut(duration: 0.25), value: media.resting) }
            }.frame(width: side.left > 0 ? side.left : 40).opacity(out && side.left == 0 ? 0 : 1)
            Spacer(minLength: 0)
            Group {
                if let e = w.timerEnd {
                    TimelineView(.periodic(from: .now, by: 0.25)) { t in
                        let n = Int(max(e.timeIntervalSince(t.date), 0).rounded(.up))
                        Text(String(format: "%d:%02d", n / 60, n % 60)).font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundStyle(.orange)
                    }
                } else if media.resting { PauseSign(size: 14).foregroundStyle(media.tint) } else { Beats(style: model.config.beat, on: playing, tint: media.tint).frame(width: 22, height: 15) }
            }.frame(width: side.right > 0 ? side.right : 40).opacity(out && side.right == 0 ? 0 : 1)
        }.frame(height: model.place.notch.height)
    }
}

/// The line being sung. One that is too long moves along with the singing, so that every word comes by.
struct Sung: View {
    let lines: [LyricLine], i: Int?, now: Media.Now, size: CGFloat, weight: NSFont.Weight, room: CGFloat
    var leading = false
    var body: some View {
        let line = i.map { lines[$0] } ?? LyricLine(at: 0, text: ""), text = line.text.isEmpty ? "♪" : line.text
        let more = max((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).width.rounded(.up) + 2 - room, 0)
        TimelineView(.animation(minimumInterval: 1 / 60, paused: more == 0 || !now.playing)) { t in
            let next = i.flatMap { $0 + 1 < lines.count ? lines[$0 + 1].at : nil }
            Text(text).font(Font(NSFont.systemFont(ofSize: size, weight: weight))).fixedSize()
                .offset(x: -more * sungPart(line: line, next: next, at: now.position(t.date) + 0.2))
                .frame(width: room, alignment: more > 0 || leading ? .leading : .center)
        }
        .clipped()
        // Words fade at an edge only where there are more of them.
        .mask { LinearGradient(stops: [.init(color: more > 0 ? .black.opacity(0.35) : .black, location: 0), .init(color: .black, location: 0.05), .init(color: .black, location: 0.95), .init(color: more > 0 ? .black.opacity(0.35) : .black, location: 1)], startPoint: .leading, endPoint: .trailing) }
        .id(i)
    }
}

/// The tabs sit left and right of the notch, where nothing covers them.
struct TabBar: View {
    @ObservedObject var model: Model
    @ObservedObject var agents: AgentWatch
    @ObservedObject var calls: Calls
    var body: some View {
        let t = model.tabs, half = (t.count + 2) / 2
        HStack(spacing: 0) {
            row(Array(t.prefix(half)), gear: false)
            Color.clear.frame(width: model.place.notch.width + 12)
            row(Array(t.dropFirst(half)), gear: true)
        }.frame(height: model.place.notch.height)
    }
    private func row(_ t: [Tab], gear: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(t) { x in
                button(x.icon, x.name, tint: x != .calls ? .white : calls.muted ? .red : calls.mic || calls.camera ? .green : .white, on: !model.settings && !model.reading && model.tab == x, dot: x == .agents && model.shown(agents.all).contains { $0.mood == .needs }) { model.settings = false; model.tab = x }
            }
            if gear { button("gearshape.fill", "Settings", on: model.settings, dot: !model.allowed) { model.settings.toggle() } }
        }.frame(maxWidth: .infinity)
    }
    private func button(_ icon: String, _ name: String, tint: Color = .white, on: Bool, dot: Bool, _ go: @escaping () -> Void) -> some View {
        Button { withAnimation(.spring(response: 0.32, dampingFraction: 0.85), go) } label: {
            // The size, weight and full white of the menu bar's own icons, and its highlight.
            Image(systemName: icon).font(.system(size: 14, weight: .medium)).symbolRenderingMode(.monochrome).foregroundStyle(tint)
                .frame(width: 27, height: 23)
                .background(on ? .white.opacity(0.24) : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(alignment: .topTrailing) { if dot { Circle().fill(.orange).frame(width: 6, height: 6) } }
                .contentShape(Rectangle())
        }.help(name)
    }
}

struct Page: View {
    @ObservedObject var model: Model
    var body: some View {
        switch model.tab {
        case .music: MusicPage(model: model, media: model.media)
        case .web: WebPage(model: model)
        case .agents: AgentsPage(model: model, agents: model.agents)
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
    /// The player, whose icon stands in for a missing cover.
    var app: String?
    var body: some View {
        Group {
            if let i = image { Image(nsImage: i).resizable().interpolation(.high).scaledToFill() }
            else if let a = app, let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: a) { Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().interpolation(.high).scaledToFit() }
            else {
                LinearGradient(colors: [.orange, .pink, .purple], startPoint: .top, endPoint: .bottom).overlay { Image(systemName: "music.note").font(.system(size: size * 0.4)) }
            }
        }.frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous))
    }
}
/// The chosen animation. It moves by itself: macOS does not let the app hear the music.
struct Beats: View {
    let style: Beat, on: Bool, tint: Color
    /// Something like loudness for each place, 0 to 1.
    private func level(_ i: Int, _ t: Double) -> Double {
        let q = Double(i), beat = pow(0.5 + 0.5 * sin(t * 6.6), 3)
        return (0.18 + 0.52 * abs(sin(t * (2.3 + q * 0.7) + q * 1.3)) + 0.3 * beat * abs(cos(q * 0.9 + t))).clamped(0, 1)
    }
    var body: some View {
        if style == .bars { Bars(on: on, tint: tint, count: 5) } else {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !on)) { x in
                Canvas { c, s in
                    let t = x.date.timeIntervalSinceReferenceDate, m = s.height / 2
                    switch style {
                    case .bars: break
                    case .wave:
                        // Two lines that cross, the back one fainter.
                        for (k, dim) in [(1.0, 0.4), (0.0, 1.0)] {
                            var p = Path()
                            for i in stride(from: 0.0, through: s.width, by: 1) {
                                let edge = sin(.pi * i / s.width), y = m + sin(i / 3.4 - t * (6 - k * 2) + k * 2) * (m - 1.5) * edge * (on ? 0.45 + 0.55 * level(1, t * 0.6 + k) : 0.1)
                                if i == 0 { p.move(to: CGPoint(x: 0, y: y)) } else { p.addLine(to: CGPoint(x: i, y: y)) }
                            }
                            c.stroke(p, with: .color(tint.opacity(dim)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                        }
                    case .pixels:
                        let across = 5, up = 4, gap = 1.2, w = (s.width - gap * Double(across - 1)) / Double(across), h = (s.height - gap * Double(up - 1)) / Double(up)
                        for i in 0..<across {
                            let v = on ? level(i, t) * Double(up) : 1
                            for j in 0..<up {
                                // Unlit ones stay faintly there, like on a display.
                                let lit = j == 0 ? 1 : (v - Double(j)).clamped(0, 1)
                                c.fill(Path(roundedRect: CGRect(x: Double(i) * (w + gap), y: s.height - Double(j + 1) * h - Double(j) * gap, width: w, height: h), cornerRadius: 0.8), with: .color(tint.opacity(0.14 + 0.86 * lit)))
                            }
                        }
                    case .dots:
                        for i in 0..<4 {
                            let q = Double(i), hop = on ? pow(abs(sin(t * 3.6 - q * 0.6)), 1.5) : 0, r = 2.1
                            c.fill(Path(ellipseIn: CGRect(x: q * (s.width - 2 * r) / 3, y: s.height - 2 * r - hop * (s.height - 2 * r), width: 2 * r, height: 2 * r)), with: .color(tint.opacity(0.6 + 0.4 * hop)))
                        }
                    case .ripple:
                        let mid = CGPoint(x: s.width / 2, y: m)
                        for i in 0..<3 {
                            let v = on ? (t * 0.8 + Double(i) / 3).truncatingRemainder(dividingBy: 1) : Double(i + 1) / 4, r = 1.5 + v * (m - 2)
                            c.stroke(Path(ellipseIn: CGRect(x: mid.x - r * 1.4, y: mid.y - r, width: r * 2.8, height: r * 2)), with: .color(tint.opacity(1 - v)), lineWidth: 1.6)
                        }
                        c.fill(Path(ellipseIn: CGRect(x: mid.x - 1.8, y: mid.y - 1.8, width: 3.6, height: 3.6)), with: .color(tint))
                    case .pulse:
                        // Runs through like a heartbeat on a monitor.
                        let at = on ? (t * 0.9).truncatingRemainder(dividingBy: 1.25) * s.width : s.width / 2
                        var p = Path()
                        for i in stride(from: 0.0, through: s.width, by: 0.5) {
                            let d = i - at, y = m + (abs(d) < 5 ? -sin(d / 5 * .pi) * (m - 1.5) * (1 - abs(d) / 7) : 0)
                            if i == 0 { p.move(to: CGPoint(x: 0, y: y)) } else { p.addLine(to: CGPoint(x: i, y: y)) }
                        }
                        c.stroke(p, with: .color(tint), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                    }
                }
            }
        }
    }
}
struct Bars: View {
    let on: Bool, tint: Color
    var count = 4
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !on)) { t in
            Canvas { c, s in
                let n = count, w = s.width / (CGFloat(n) * 1.7), at = t.date.timeIntervalSinceReferenceDate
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
    /// Anything else than files, such as text.
    var parcel: (() -> [NSPasteboardWriting])?
    var click: () -> Void = {}
    func makeNSView(context: Context) -> Source { Source() }
    func updateNSView(_ v: Source, context: Context) { (v.files, v.parcel, v.click) = (files, parcel, click) }

    final class Source: NSView, NSDraggingSource {
        var files: [URL] = [], parcel: (() -> [NSPasteboardWriting])?, click: () -> Void = {}
        private var from: NSPoint?
        private static var alive: Source?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with e: NSEvent) { from = e.locationInWindow }
        override func mouseUp(with e: NSEvent) { if from != nil { click() }; from = nil }
        override func mouseDragged(with e: NSEvent) {
            guard let f = from, hypot(e.locationInWindow.x - f.x, e.locationInWindow.y - f.y) > 5 else { return }
            let there = parcel?() ?? files.filter { FileManager.default.fileExists(atPath: $0.path) }.map { $0 as NSURL }
            guard !there.isEmpty else { return }
            from = nil
            Self.alive = self
            let at = convert(e.locationInWindow, from: nil)
            beginDraggingSession(with: there.enumerated().map { i, u in
                let d = NSDraggingItem(pasteboardWriter: u)
                if let s = u as? NSString {
                    let l = Self.label(s as String)
                    d.setDraggingFrame(CGRect(x: at.x - 12, y: at.y - l.size.height / 2, width: l.size.width, height: l.size.height), contents: l)
                } else {
                    d.setDraggingFrame(CGRect(x: at.x - 24 + CGFloat(i * 4), y: at.y - 24, width: 48, height: 48), contents: NSWorkspace.shared.icon(forFile: (u as? NSURL)?.path ?? ""))
                }
                return d
            }, event: e, source: self)
        }
        /// The first words, on a small dark plate.
        private static func label(_ s: String) -> NSImage {
            let words = String(s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ").prefix(32)) as NSString
            let look: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white], z = words.size(withAttributes: look)
            return NSImage(size: CGSize(width: z.width + 20, height: 26), flipped: false) { r in
                NSColor(white: 0.12, alpha: 0.95).setFill()
                NSBezierPath(roundedRect: r, xRadius: 9, yRadius: 9).fill()
                words.draw(at: CGPoint(x: 10, y: (r.height - z.height) / 2), withAttributes: look)
                return true
            }
        }
        func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation { .copy }
        func draggingSession(_ s: NSDraggingSession, endedAt p: NSPoint, operation: NSDragOperation) { Self.alive = nil }
    }
}
