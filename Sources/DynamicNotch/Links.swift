import AppKit
import IOBluetooth
import Network
import NotchCore

/// Whether Wi-Fi has a network, which is more than being switched on.
final class WifiLink: @unchecked Sendable {
    static let shared = WifiLink()
    private let lock = NSLock(), monitor = NWPathMonitor(requiredInterfaceType: .wifi), queue = DispatchQueue(label: "wifi")
    private var now: Bool?, up = false
    /// Nil until macOS has answered.
    var connected: Bool? { lock.lock(); defer { lock.unlock() }; return now }
    private func set(_ on: Bool) { lock.lock(); now = on; lock.unlock() }
    private init() {
        monitor.pathUpdateHandler = { [weak self] p in
            guard let self else { return }
            self.up = p.status == .satisfied
            if self.up { return self.set(true) }
            // Going from one access point to the next takes a moment, and is no loss.
            self.queue.asyncAfter(deadline: .now() + 1.5) { if !self.up { self.set(false) } }
        }
        monitor.start(queue: queue)
    }
}

/// Mice, keyboards, phones and the like as they come and go. Headphones have their own display with their battery.
@MainActor final class BluetoothWatch: NSObject {
    var heard: (Bool) -> Void = { _ in }
    private var begun = Date(), connects: IOBluetoothUserNotification?, ends: [String: IOBluetoothUserNotification] = [:]
    func start() {
        guard connects == nil, Radio.asksBluetooth else { return }
        begun = Date()
        connects = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(came(_:_:)))
    }
    private func counts(_ d: IOBluetoothDevice) -> Bool { d.deviceClassMajor != BluetoothDeviceClassMajor(kBluetoothDeviceClassMajorAudio) }
    @objc private func came(_ n: IOBluetoothUserNotification, _ d: IOBluetoothDevice) {
        guard counts(d) else { return }
        ends[d.addressString ?? ""]?.unregister()
        ends[d.addressString ?? ""] = d.register(forDisconnectNotification: self, selector: #selector(went(_:_:)))
        // macOS first names all that are there already.
        if Date().timeIntervalSince(begun) > 3 { heard(true) }
    }
    @objc private func went(_ n: IOBluetoothUserNotification, _ d: IOBluetoothDevice) {
        n.unregister()
        ends[d.addressString ?? ""] = nil
        // With Bluetooth switched off everything goes, and that is said already.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { if Radio.bluetooth { self.heard(false) } }
    }
}

extension AirDrop {
    /// Who may send to this Mac: "Everyone", "Contacts" or "Off". Nil where macOS does not say.
    nonisolated static var mode: String? {
        CFPreferencesAppSynchronize("com.apple.sharingd" as CFString)
        return (CFPreferencesCopyAppValue("DiscoverableMode" as CFString, "com.apple.sharingd" as CFString) as? String).map { $0.hasPrefix("Contacts") ? "Contacts" : $0 }
    }
}
/// Tells how sending went.
@MainActor final class AirDropWatch: NSObject, NSSharingServiceDelegate {
    static let shared = AirDropWatch()
    var heard: (Bool) -> Void = { _ in }
    nonisolated func sharingService(_ s: NSSharingService, didShareItems items: [Any]) { DispatchQueue.main.async { self.heard(true) } }
    nonisolated func sharingService(_ s: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        // Closing the window is no failure.
        if (error as NSError).code != NSUserCancelledError { DispatchQueue.main.async { self.heard(false) } }
    }
}
