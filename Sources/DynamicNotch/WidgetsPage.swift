import NotchCore
import SwiftUI

struct WidgetsPage: View {
    @ObservedObject var model: Model
    @ObservedObject var w: Widgets
    /// The page a sample picture begins with.
    static var first = 0
    @State private var page: Int
    init(model: Model, w: Widgets) { (self.model, self.w) = (model, w); _page = State(initialValue: model.timerSide ? 1 : Self.first) }
    var body: some View {
        ZStack {
            Group {
                if page == 0 { front } else { second }
            }
            Button { withAnimation(.easeInOut(duration: 0.2)) { page = 1 - page } } label: {
                Image(systemName: page == 0 ? "timer" : "square.grid.2x2").font(.system(size: 17, weight: .medium)).frame(width: 46, height: 46)
                    .background(Color(white: 0.13), in: Circle()).overlay { Circle().strokeBorder(.black, lineWidth: 4) }
            }
        }
    }
    private var front: some View {
        HStack(spacing: 10) {
            VStack(spacing: 10) { ClockCard(model: model); WeatherCard(model: model, w: w) }
            VStack(spacing: 10) { TodoCard(model: model); battery }
        }
    }
    private var second: some View {
        HStack(spacing: 10) {
            VStack(spacing: 10) { stats; timer }
            RemindCard(model: model)
        }
    }
    private var battery: some View {
        let p = model.sample ? Power(level: 0.64, charging: true, plugged: true, minutes: 48) : w.power
        let v = p?.level ?? 1
        return ZStack {
            TimelineView(.animation(minimumInterval: 1 / 30)) { t in
                Canvas { c, s in
                    let at = t.date.timeIntervalSinceReferenceDate, y = s.height * (1 - v)
                    var q = Path()
                    q.move(to: CGPoint(x: 0, y: s.height))
                    for x in stride(from: 0, through: s.width + 4, by: 4) { q.addLine(to: CGPoint(x: x, y: y + sin(x / 28 + at * 1.4) * (v < 0.98 ? 3 : 0))) }
                    q.addLine(to: CGPoint(x: s.width, y: s.height))
                    c.fill(q, with: .color(v < 0.2 && p?.plugged == false ? .red.opacity(0.6) : Color(red: 0.15, green: 0.42, blue: 0.24)))
                }
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("This Mac").font(.system(size: 13, weight: .semibold))
                    Text(p == nil ? "No battery" : p!.charging ? "Charging" + left(p) : p!.plugged ? "Plugged in" : "On battery" + left(p)).font(.system(size: 12)).opacity(0.8)
                }
                Spacer()
                Text("\(Int((v * 100).rounded()))%").font(.system(size: 24, weight: .bold))
            }.padding(.horizontal, 18)
        }.card().clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
    private func left(_ p: Power?) -> String { p?.minutes.map { " · \($0 / 60):" + String(format: "%02d", $0 % 60) } ?? "" }
    private var stats: some View {
        let s = model.sample ? Stats(chip: 46, battery: 33, cpu: 0.23, memory: 0.61, disk: 0.48, down: 1_200_000, up: 90_000) : w.stats
        return VStack(spacing: 5) {
            bar("Processor", s.cpu, .blue); bar("Memory", s.memory, .purple); bar("Disk", s.disk, .orange)
            // From a cool room to where the chip slows itself down.
            if let c = s.chip { bar("Chip heat", ((c - 20) / 80).clamped(0, 1), c > 90 ? .red : c > 70 ? .orange : .teal, note: "\(Int(c.rounded()))°") }
            HStack { Label(speed(s.down), systemImage: "arrow.down"); Spacer(); if let b = s.battery { Label("\(Int(b.rounded()))°", systemImage: "battery.100percent").help("Battery temperature"); Spacer() }; Label(speed(s.up), systemImage: "arrow.up") }.font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.6)).lineLimit(1).padding(.trailing, 20)
        }.padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, maxHeight: .infinity).card()
    }
    private func speed(_ b: Double) -> String { b > 1e6 ? String(format: "%.1f MB/s", b / 1e6) : String(format: "%.0f KB/s", b / 1e3) }
    private func bar(_ n: String, _ v: Double, _ c: Color, note: String? = nil) -> some View {
        HStack(spacing: 8) {
            Text(n).font(.system(size: 11)).frame(width: 60, alignment: .leading)
            GeometryReader { g in Capsule().fill(.white.opacity(0.12)).overlay(alignment: .leading) { Capsule().fill(c).frame(width: g.size.width * v) } }.frame(height: 6)
            Text(note ?? "\(Int(v * 100))%").font(.system(size: 11).monospacedDigit()).frame(width: 34, alignment: .trailing)
        }
    }
    private var timer: some View {
        VStack(spacing: 8) {
            if let e = w.timerEnd {
                TimelineView(.periodic(from: .now, by: 0.25)) { t in
                    let n = Int(max(e.timeIntervalSince(t.date), 0).rounded(.up))
                    Text(String(format: "%d:%02d", n / 60, n % 60)).font(.system(size: 28, weight: .bold).monospacedDigit())
                }
                Pill(text: "Stop") { w.timerEnd = nil }
            } else {
                Label("Timer, minutes", systemImage: "timer").font(.system(size: 13, weight: .semibold))
                HStack { ForEach([1, 5, 10, 25], id: \.self) { m in Pill(text: "\(m)") { w.timerEnd = Date().addingTimeInterval(Double(m) * 60) } } }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).card()
    }
}

private struct ClockCard: View {
    @ObservedObject var model: Model
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { t in
            let hour = Calendar.current.component(.hour, from: t.date), z = TimeZone(identifier: model.config.world) ?? .current
            ZStack {
                Lake(hour: Double(hour) + Double(Calendar.current.component(.minute, from: t.date)) / 60)
                VStack {
                    HStack(alignment: .firstTextBaseline) {
                        Text(time(t.date, .current)).font(.system(size: 27, weight: .bold))
                        Spacer()
                        Text(t.date.formatted(.dateTime.weekday(.abbreviated).day())).font(.system(size: 12, weight: .bold))
                    }
                    Spacer()
                    HStack {
                        Menu {
                            ForEach(["Asia/Tokyo", "Asia/Kolkata", "Asia/Dubai", "Europe/London", "Europe/Berlin", "America/New_York", "America/Los_Angeles", "Australia/Sydney"], id: \.self) { z in Button(city(z)) { model.config.world = z } }
                        } label: { Label(city(z.identifier), systemImage: "globe") }.menuStyle(.button).menuIndicator(.hidden).fixedSize()
                        Spacer()
                        Text(time(t.date, z))
                    }.font(.system(size: 12, weight: .medium))
                }.padding(12).shadow(color: .black.opacity(0.5), radius: 3)
            }
        }.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
    private func city(_ z: String) -> String { (z.components(separatedBy: "/").last ?? z).replacingOccurrences(of: "_", with: " ") }
    private func time(_ d: Date, _ z: TimeZone) -> String {
        let f = DateFormatter()
        (f.locale, f.timeZone, f.dateFormat) = (Locale(identifier: "en_US_POSIX"), z, model.config.clock24 ? "HH:mm" : "h:mm a")
        return f.string(from: d)
    }
}
/// Sky colours for the hour, from night over dawn to day and back.
func skyColours(_ h: Double) -> (Color, Color) {
    let k: [(Double, (Double, Double, Double), (Double, Double, Double))] = [
        (0, (0.03, 0.05, 0.14), (0.08, 0.12, 0.25)), (5, (0.07, 0.09, 0.24), (0.35, 0.25, 0.38)), (6.5, (0.3, 0.32, 0.55), (0.95, 0.55, 0.4)),
        (9, (0.25, 0.52, 0.85), (0.65, 0.82, 0.95)), (16, (0.25, 0.5, 0.85), (0.68, 0.82, 0.93)), (18.5, (0.3, 0.25, 0.5), (0.98, 0.5, 0.3)),
        (20, (0.08, 0.08, 0.25), (0.35, 0.2, 0.4)), (24, (0.03, 0.05, 0.14), (0.08, 0.12, 0.25)),
    ]
    let i = max(k.lastIndex { $0.0 <= h } ?? 0, 0), a = k[min(i, k.count - 2)], b = k[min(i, k.count - 2) + 1], t = ((h - a.0) / (b.0 - a.0)).clamped(0, 1)
    func mix(_ x: (Double, Double, Double), _ y: (Double, Double, Double)) -> Color { Color(red: x.0 + (y.0 - x.0) * t, green: x.1 + (y.1 - x.1) * t, blue: x.2 + (y.2 - x.2) * t) }
    return (mix(a.1, b.1), mix(a.2, b.2))
}
struct Lake: View {
    let hour: Double
    var body: some View {
        let (top, low) = skyColours(hour), day = hour > 6 && hour < 19
        TimelineView(.animation(minimumInterval: 1 / 20)) { t in
            Canvas { c, s in
                let at = t.date.timeIntervalSinceReferenceDate, h = s.height * 0.62, w = s.width
                c.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)), with: .linearGradient(Gradient(colors: [top, low]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
                if !day { for i in 0..<26 { let q = Double(i); c.fill(Path(ellipseIn: CGRect(x: (q * 73.7).truncatingRemainder(dividingBy: w), y: (q * 31.3).truncatingRemainder(dividingBy: h * 0.7), width: 1.6, height: 1.6)), with: .color(.white.opacity(0.4 + 0.35 * sin(at + q)))) } }
                // The sun and the moon cross from left to right.
                let part = day ? (hour - 6) / 13 : (hour < 12 ? hour + 5 : hour - 19) / 11, x = w * (0.1 + 0.8 * part), y = h * (0.9 - 0.65 * sin(.pi * part))
                c.fill(Path(ellipseIn: CGRect(x: x - 22, y: y - 22, width: 44, height: 44)), with: .radialGradient(Gradient(colors: [.white.opacity(0.5), .clear]), center: CGPoint(x: x, y: y), startRadius: 3, endRadius: 22))
                c.fill(Path(ellipseIn: CGRect(x: x - 7, y: y - 7, width: 14, height: 14)), with: .color(day ? Color(red: 1, green: 0.95, blue: 0.75) : Color(white: 0.92)))
                func ridge(_ base: Double, _ size: Double, _ step: Double, _ k: Color) {
                    var p = Path(); p.move(to: CGPoint(x: 0, y: h))
                    for x in stride(from: 0.0, through: w + 6, by: 6) { p.addLine(to: CGPoint(x: x, y: h - base - size * abs(sin(x / step) * 0.6 + sin(x / step * 2.3 + 1) * 0.4))) }
                    p.addLine(to: CGPoint(x: w, y: h)); c.fill(p, with: .color(k))
                }
                ridge(6, 26, 48, .black.opacity(0.28)); ridge(2, 16, 31, .black.opacity(0.42))
                c.fill(Path(CGRect(x: 0, y: h, width: w, height: s.height - h)), with: .linearGradient(Gradient(colors: [low, top]), startPoint: CGPoint(x: 0, y: h), endPoint: CGPoint(x: 0, y: s.height)))
                c.fill(Path(CGRect(x: 0, y: h, width: w, height: s.height - h)), with: .color(.black.opacity(0.3)))
                for i in 0..<9 { let q = Double(i), r = 6 + 9 * abs(sin(at * 0.9 + q * 1.7)); c.fill(Path(roundedRect: CGRect(x: x - r + sin(q * 3 + at) * 3, y: h + 3 + q * 4, width: r * 2, height: 1.4), cornerRadius: 0.7), with: .color(.white.opacity(0.45 - q * 0.04))) }
                for i in 0..<11 {
                    let q = Double(i), x = (q * 57 + 9).truncatingRemainder(dividingBy: w), size = 20 + (q * 7).truncatingRemainder(dividingBy: 16)
                    if x > w * 0.28, x < w * 0.7 { continue }
                    var p = Path()
                    for k in 0..<3 { let y = s.height - 6 - Double(k) * size * 0.28, r = size * (0.28 - Double(k) * 0.06); p.move(to: CGPoint(x: x - r, y: y)); p.addLine(to: CGPoint(x: x, y: y - size * 0.45)); p.addLine(to: CGPoint(x: x + r, y: y)) }
                    c.fill(p, with: .color(Color(red: 0.02, green: 0.07, blue: 0.07)))
                }
                c.fill(Path(CGRect(x: 0, y: s.height - 7, width: w, height: 7)), with: .color(Color(red: 0.02, green: 0.06, blue: 0.05)))
            }
        }
    }
}

private struct WeatherCard: View {
    @ObservedObject var model: Model
    @ObservedObject var w: Widgets
    @State private var asks = false
    @State private var city = ""
    var body: some View {
        let x = model.sample ? Weather(place: "London", now: 20, high: 20, low: 15, code: 61, day: true) : w.weather
        ZStack {
            Plain(weather: x)
            if asks || (x == nil && model.config.city.isEmpty) {
                Field(hint: "Your city, then Return", text: $city) {
                    model.config.city = city.trimmingCharacters(in: .whitespaces)
                    asks = false
                }.padding(14)
            } else {
                VStack(alignment: .leading) {
                    Text(x.map { "\(Int($0.now.rounded()))°" } ?? "–").font(.system(size: 27, weight: .bold))
                    Spacer()
                    HStack {
                        Text(x.map { "\($0.words) · \($0.place)" } ?? w.trouble ?? "Looking…").lineLimit(1)
                        Spacer()
                        if let x { Text("H \(Int(x.high.rounded()))°  L \(Int(x.low.rounded()))°") }
                    }.font(.system(size: 12, weight: .medium))
                }.padding(12).shadow(color: .black.opacity(0.5), radius: 3).contentShape(Rectangle())
                    .onTapGesture { city = model.config.city; asks = true }.help("Click to change the city")
            }
        }.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
/// An open plain that shows the weather, with rabbits when it is dry.
struct Plain: View {
    let weather: Weather?
    var body: some View {
        let w = weather ?? Weather(code: 2), grey = w.words != "Sunny" && w.words != "Clear" && w.words != "Partly cloudy", snow = w.words == "Snow"
        let (top, low) = grey ? (Color(white: w.day ? 0.38 : 0.1), Color(white: w.day ? 0.62 : 0.22)) : skyColours(w.day ? 12 : 1)
        TimelineView(.animation(minimumInterval: 1 / 30)) { t in
            Canvas { c, s in
                let at = t.date.timeIntervalSinceReferenceDate, W = s.width, H = s.height
                c.fill(Path(CGRect(origin: .zero, size: s)), with: .linearGradient(Gradient(colors: [top, low]), startPoint: .zero, endPoint: CGPoint(x: 0, y: H * 0.7)))
                if !grey { c.fill(Path(ellipseIn: CGRect(x: W * 0.5, y: 9, width: 20, height: 20)), with: .color(w.day ? Color(red: 1, green: 0.95, blue: 0.75) : Color(white: 0.9))) }
                for i in 0..<(w.words == "Sunny" || w.words == "Clear" ? 2 : 5) {
                    let q = Double(i), x = (q * 97 + at * (3 + q)).truncatingRemainder(dividingBy: W + 90) - 80, y = 6 + (q * 13).truncatingRemainder(dividingBy: 26)
                    for (dx, dy, r) in [(0.0, 7.0, 11.0), (15, 2, 15), (33, 6, 12)] { c.fill(Path(ellipseIn: CGRect(x: x + dx, y: y + dy, width: r * 2, height: r * 1.3)), with: .color(.white.opacity(grey ? 0.16 : 0.5))) }
                }
                func hill(_ y: Double, _ a: Double, _ l: Double, _ k: Color) {
                    var p = Path(); p.move(to: CGPoint(x: 0, y: H))
                    for x in stride(from: 0.0, through: W + 8, by: 8) { p.addLine(to: CGPoint(x: x, y: H * y + sin(x / l) * a)) }
                    p.addLine(to: CGPoint(x: W, y: H)); c.fill(p, with: .color(k))
                }
                let light = w.day ? 1.0 : 0.35
                hill(0.58, 4, 60, snow ? Color(white: 0.75 * light) : Color(red: 0.32 * light, green: 0.52 * light, blue: 0.3 * light))
                hill(0.7, 5, 85, snow ? Color(white: 0.88 * light) : Color(red: 0.22 * light, green: 0.42 * light, blue: 0.16 * light))
                if !w.wet, !snow {
                    for i in 0..<2 {
                        // Sits, then hops on.
                        let q = Double(i), u = at / 2.6 + q * 5, hop = u.truncatingRemainder(dividingBy: 1), go = max(hop - 0.6, 0) / 0.4
                        let x = ((u.rounded(.down) + go) * 17 + q * 90).truncatingRemainder(dividingBy: W + 40) - 20, y = H * (0.72 + q * 0.07) - sin(go * .pi) * 6
                        let k = Color(red: 0.72 * light, green: 0.58 * light, blue: 0.42 * light)
                        c.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 15, height: 10)), with: .color(k))
                        c.fill(Path(ellipseIn: CGRect(x: x + 11, y: y - 4, width: 8, height: 7)), with: .color(k))
                        c.fill(Path(ellipseIn: CGRect(x: x + 12, y: y - 12, width: 2.6, height: 10)), with: .color(k))
                        c.fill(Path(ellipseIn: CGRect(x: x + 15, y: y - 12, width: 2.6, height: 10)), with: .color(k))
                        c.fill(Path(ellipseIn: CGRect(x: x - 2, y: y + 2, width: 5, height: 5)), with: .color(.white.opacity(light)))
                    }
                }
                if w.wet { for i in 0..<46 { let q = Double(i), x = (q * 37.7).truncatingRemainder(dividingBy: W), y = (q * 23.1 + at * 210).truncatingRemainder(dividingBy: H + 12) - 12; var p = Path(); p.move(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x - 1.6, y: y + 10)); c.stroke(p, with: .color(.white.opacity(0.4)), lineWidth: 1) } }
                if snow { for i in 0..<40 { let q = Double(i), x = (q * 37.7 + sin(at + q) * 5).truncatingRemainder(dividingBy: W), y = (q * 23.1 + at * 18).truncatingRemainder(dividingBy: H + 6) - 6; c.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 3, height: 3)), with: .color(.white.opacity(0.85))) } }
                if w.words == "Storm", (at / 5).truncatingRemainder(dividingBy: 1) < 0.02 { c.fill(Path(CGRect(origin: .zero, size: s)), with: .color(.white.opacity(0.45))) }
                c.fill(Path(CGRect(origin: .zero, size: s)), with: .linearGradient(Gradient(colors: [.clear, .black.opacity(0.4)]), startPoint: CGPoint(x: 0, y: H * 0.5), endPoint: CGPoint(x: 0, y: H)))
            }
        }
    }
}

private struct TodoCard: View {
    @ObservedObject var model: Model
    @State private var new = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Field(hint: "To do: type and press Return", text: $new) {
                let t = new.trimmingCharacters(in: .whitespaces)
                if !t.isEmpty { model.config.todos.insert(Todo(text: t), at: 0) }
                new = ""
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(model.config.todos) { t in
                        Button { withAnimation { model.config.todos.removeAll { $0.id == t.id } } } label: {
                            Label(t.text, systemImage: "circle").font(.system(size: 13)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.help("Click when it is done")
                    }
                }
            }.scrollIndicators(.never)
        }.padding(11).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(red: 0.16, green: 0.16, blue: 0.27), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
private struct RemindCard: View {
    @ObservedObject var model: Model
    @State private var new = ""
    @State private var lost = false
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label("Reminders", systemImage: "bell").font(.system(size: 13, weight: .semibold))
            Field(hint: "Call mum at 6 pm", text: $new) {
                if let r = Reminder.parse(new, now: Date()) {
                    model.config.reminders.append(r)
                    model.config.reminders.sort { $0.at < $1.at }
                    (new, lost) = ("", false)
                } else { lost = !new.isEmpty }
            }
            if lost { Text("Add a time: in 20 min, tomorrow at 9, every weekday at 8:30").font(.system(size: 11)).foregroundStyle(.orange) }
            ScrollView {
                VStack(spacing: 7) {
                    ForEach(model.config.reminders) { r in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(r.text).font(.system(size: 13)).lineLimit(1)
                                Text((r.again == .daily ? "Every day " : r.again == .weekdays ? "Weekdays " : r.again == .weekly ? "Every week " : "") + r.at.formatted(.dateTime.weekday().hour().minute())).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                            }
                            Spacer()
                            RoundButton(icon: "xmark", size: 9) { model.config.reminders.removeAll { $0.id == r.id } }
                        }
                    }
                }
            }.scrollIndicators(.never)
        }.padding(13).padding(.leading, 12).frame(maxWidth: .infinity, maxHeight: .infinity).card()
    }
}
