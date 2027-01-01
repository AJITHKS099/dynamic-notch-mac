import AppKit
import Contacts
import NotchCore
import SwiftUI

/// Pictures of the people who write. A banner holds only words, so they come from Contacts, on this Mac only.
@MainActor enum Faces {
    private static var known: [String: (NSImage?, Date)] = [:]
    static var status: CNAuthorizationStatus { CNContactStore.authorizationStatus(for: .contacts) }
    @discardableResult static func ask() async -> Bool { (try? await CNContactStore().requestAccess(for: .contacts)) ?? false }

    static func picture(_ name: String) async -> NSImage? {
        if let (i, at) = known[name], Date().timeIntervalSince(at) < 600 { return i }
        // The trial and its pictures must not bring up a question.
        if status == .notDetermined, !CommandLine.arguments.contains(where: { $0 == "--trial" || $0 == "--snapshot" }) { await ask() }
        guard status == .authorized else { return nil }
        let d = await Task.detached { find(name) }.value, i = d.flatMap { NSImage(data: $0) }
        known[name] = (i, Date())
        return i
    }
    nonisolated private static func find(_ name: String) -> Data? {
        let keys = [CNContactThumbnailImageDataKey, CNContactNicknameKey, CNContactOrganizationNameKey].map { $0 as CNKeyDescriptor } + [CNContactFormatter.descriptorForRequiredKeys(for: .fullName)]
        let number = initials(name).isEmpty
        let who = number ? CNContact.predicateForContacts(matching: CNPhoneNumber(stringValue: name)) : CNContact.predicateForContacts(matchingName: name)
        let all = (try? CNContactStore().unifiedContacts(matching: who, keysToFetch: keys)) ?? []
        // Contacts also gives those who are only called something similar. A wrong face is worse than none.
        let fit = number ? all : all.filter { c in [CNContactFormatter.string(from: c, style: .fullName) ?? "", c.nickname, c.organizationName].contains { samePerson($0, name) } }
        return fit.lazy.compactMap(\.thumbnailImageData).first
    }
}

/// The sender's picture, or the first letters of the name.
struct FaceView: View {
    let name: String
    var size: CGFloat = 22
    @State private var image: NSImage?
    var body: some View {
        let letters = initials(name), hue = Double(name.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % 360) / 360
        ZStack {
            Circle().fill(Color(hue: hue, saturation: 0.55, brightness: 0.62))
            if let i = image { Image(nsImage: i).resizable().interpolation(.high).scaledToFill().transition(.opacity) }
            else if letters.isEmpty { Image(systemName: "person.fill").font(.system(size: size * 0.5)) }
            else { Text(letters).font(.system(size: size * 0.42, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6) }
        }
        .frame(width: size, height: size).clipShape(Circle())
        .task(id: name) {
            image = nil
            let i = await Faces.picture(name)
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { image = i } }
        }
    }
}
