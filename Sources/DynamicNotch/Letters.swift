import AppKit
import NotchCore
import SQLite3
import SwiftUI

/// The last message, for those who go to the notch to read it.
struct Letter: Equatable {
    var app: String, title: String, text: String
    var icon: NSImage?
    var from: String?
    var at = Date()
    /// How long after its arrival the open notch still begins with it, once. A little longer than the closed one shows it.
    static let fresh = 8.0, shown = 6.0
}

/// What macOS keeps of notifications in Notification Center. Some web apps get no banner, so their words are only there.
/// Needs Full Disk Access. Only the newest entry of the one app that just made a sound is read, and nothing is kept.
enum Mailbox {
    static let usual = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Group Containers/group.com.apple.usernoted/db2/db")
    static var allowed: Bool { access(usual.path, R_OK) == 0 && (try? FileHandle(forReadingFrom: usual).close()) != nil }

    static func newest(of app: String, in file: URL = usual) -> StoredNotice? {
        var db: OpaquePointer?, q: OpaquePointer?
        defer { sqlite3_finalize(q); sqlite3_close(db) }
        guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return nil }
        sqlite3_busy_timeout(db, 200)
        guard sqlite3_prepare_v2(db, "SELECT r.data FROM record r JOIN app a ON a.app_id = r.app_id WHERE lower(a.identifier) = lower(?1) ORDER BY r.rec_id DESC LIMIT 1", -1, &q, nil) == SQLITE_OK,
              sqlite3_bind_text(q, 1, app, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK, sqlite3_step(q) == SQLITE_ROW, let b = sqlite3_column_blob(q, 0) else { return nil }
        return StoredNotice(Data(bytes: b, count: Int(sqlite3_column_bytes(q, 0))))
    }
}

/// The open notch right after a message: who wrote, and for other notices what. A click goes to the app.
struct LetterPage: View {
    let letter: Letter, open: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 12) {
                Group {
                    if let who = letter.from { FaceView(name: who, size: 42) } else if let i = letter.icon { Image(nsImage: i).resizable().interpolation(.high).frame(width: 42, height: 42) } else { Image(systemName: "message.fill").font(.system(size: 24)).frame(width: 42, height: 42) }
                }
                .overlay(alignment: .bottomTrailing) { if letter.from != nil, let i = letter.icon { Image(nsImage: i).resizable().interpolation(.high).frame(width: 20, height: 20).offset(x: 5, y: 4) } }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(letter.title).font(.system(size: 14, weight: .bold)).lineLimit(1)
                        Spacer(minLength: 8)
                        Text("Open \(letter.app)").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(over ? 0.9 : 0.5)).lineLimit(1)
                    }
                    Text(letter.text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.85)).lineLimit(3).multilineTextAlignment(.leading)
                }
            }
            .padding(11).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).card().contentShape(Rectangle())
        }.onHover { over = $0 }.help("Open \(letter.app)")
    }
}
