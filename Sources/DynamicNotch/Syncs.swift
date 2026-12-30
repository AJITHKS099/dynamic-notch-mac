import Foundation
import NotchCore

/// Every time the person put the lyrics right, the newest first. The words are kept with it, so that
/// a song stays in time even when the lyrics site offers another version later.
struct Sync: Codable, Equatable, Identifiable {
    var id = UUID()
    var song: String, title: String, artist: String
    /// Seconds the lines were moved, later or earlier.
    var shift: Double
    var at = Date()
    var lines: [LyricLine]
}

@MainActor final class Syncs: ObservableObject {
    @Published private(set) var all: [Sync]
    private static var file: URL { Store.dir.appendingPathComponent("syncs.json") }
    init() { all = (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode([Sync].self, from: $0) } ?? [] }

    /// The length belongs to it, since two videos of one song can start differently. A second more or less is the same one.
    func latest(_ title: String, _ artist: String, _ length: Double) -> Sync? {
        all.first { s in s.song.hasPrefix(title + "|" + artist + "|") && abs((Double(s.song.split(separator: "|").last ?? "") ?? -9) - length) <= 1.5 }
    }
    static func key(_ title: String, _ artist: String, _ length: Double) -> String { "\(title)|\(artist)|\(Int(length.rounded()))" }
    func add(_ s: Sync) { all.insert(s, at: 0); if all.count > 300 { all.removeLast() }; save() }
    func remove(_ s: Sync) { all.removeAll { $0.id == s.id }; save() }
    private func save() { if let d = try? JSONEncoder().encode(all) { try? d.write(to: Self.file, options: .atomic) } }
}
/// "+3.2 s" for later, "−0.5 s" for earlier.
func shiftText(_ s: Double) -> String { (s < 0 ? "−" : "+") + String(format: "%.1f s", abs(s)) }
