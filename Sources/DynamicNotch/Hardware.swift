import AppKit
import AudioToolbox
import CoreAudio
import CoreWLAN
import IOKit.ps
import NotchCore

/// Functions of macOS that have no public header. Each may be missing on some version, so each is looked up.
enum Private {
    static func sym<T>(_ lib: String, _ name: String, _ type: T.Type) -> T? {
        guard let h = dlopen("/System/Library/PrivateFrameworks/\(lib).framework/\(lib)", RTLD_LAZY) ?? dlopen("/System/Library/Frameworks/\(lib).framework/\(lib)", RTLD_LAZY),
              let s = dlsym(h, name) else { return nil }
        return unsafeBitCast(s, to: type)
    }
}

private func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}
private func read<T>(_ id: AudioObjectID, _ a: AudioObjectPropertyAddress, _ start: T) -> T? {
    var (a, v, n) = (a, start, UInt32(MemoryLayout<T>.size))
    return AudioObjectGetPropertyData(id, &a, 0, nil, &n, &v) == noErr ? v : nil
}
@discardableResult private func write<T>(_ id: AudioObjectID, _ a: AudioObjectPropertyAddress, _ value: T) -> Bool {
    var (a, v) = (a, value)
    var can: DarwinBoolean = false
    guard AudioObjectIsPropertySettable(id, &a, &can) == noErr, can.boolValue else { return false }
    return AudioObjectSetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<T>.size), &v) == noErr
}

/// The speaker or the microphone in use.
struct Sound {
    let input: Bool
    static let out = Sound(input: false), mic = Sound(input: true)
    private var scope: AudioObjectPropertyScope { input ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput }
    var device: AudioObjectID? {
        let s = input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice
        return read(AudioObjectID(kAudioObjectSystemObject), address(s), AudioObjectID(0)).flatMap { $0 == 0 ? nil : $0 }
    }
    private var volume: AudioObjectPropertyAddress { address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope) }
    private var muted: AudioObjectPropertyAddress { address(kAudioDevicePropertyMute, scope) }

    var level: Double? { device.flatMap { read($0, volume, Float32(0)) }.map(Double.init) }
    var isMuted: Bool { device.flatMap { read($0, muted, UInt32(0)) } == 1 }
    /// Screens over HDMI often have a volume that macOS cannot set. Then the keys stay with macOS.
    var settable: Bool {
        guard let d = device else { return false }
        var (a, can) = (volume, DarwinBoolean(false))
        return AudioObjectHasProperty(d, &a) && AudioObjectIsPropertySettable(d, &a, &can) == noErr && can.boolValue
    }
    @discardableResult func set(_ v: Double) -> Bool { device.map { write($0, volume, Float32(v.clamped(0, 1))) } ?? false }
    @discardableResult func mute(_ on: Bool) -> Bool { device.map { write($0, muted, UInt32(on ? 1 : 0)) } ?? false }
    var inUse: Bool { device.flatMap { read($0, address(kAudioDevicePropertyDeviceIsRunningSomewhere), UInt32(0)) } == 1 }
    var name: String {
        guard let d = device, let n = read(d, address(kAudioObjectPropertyName), nil as Unmanaged<CFString>?), let s = n else { return input ? "Microphone" : "Speakers" }
        return s.takeRetainedValue() as String
    }
}

extension Sound {
    /// Names of the Bluetooth headphones and speakers that are connected.
    static var wireless: Set<String> {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var (a, n) = (address(kAudioHardwarePropertyDevices), UInt32(0))
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &n) == noErr, n > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(n) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &n, &ids) == noErr else { return [] }
        return Set(ids.compactMap { d in
            guard let t = read(d, address(kAudioDevicePropertyTransportType), UInt32(0)), t == kAudioDeviceTransportTypeBluetooth || t == kAudioDeviceTransportTypeBluetoothLE,
                  let s = read(d, address(kAudioObjectPropertyName), nil as Unmanaged<CFString>?), let s else { return nil }
            return s.takeRetainedValue() as String
        })
    }
    /// Takes a moment, so never on the main thread.
    static func battery(_ device: String) -> Int? {
        let p = Process(), out = Pipe()
        (p.executableURL, p.arguments) = (URL(fileURLWithPath: "/usr/sbin/system_profiler"), ["-json", "SPBluetoothDataType"])
        (p.standardOutput, p.standardError) = (out, FileHandle.nullDevice)
        guard (try? p.run()) != nil else { return nil }
        let d = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return bluetoothBattery(d, device: device)
    }
}

enum Brightness {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let getter = Private.sym("DisplayServices", "DisplayServicesGetBrightness", Get.self)
    private static let setter = Private.sym("DisplayServices", "DisplayServicesSetBrightness", Set.self)
    static var builtin: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &n)
        return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 && CGDisplayIsActive($0) != 0 }
    }
    static var level: Double? {
        guard let d = builtin, let f = getter else { return nil }
        var v: Float = 0
        return f(d, &v) == 0 ? Double(v) : nil
    }
    @discardableResult static func set(_ v: Double) -> Bool {
        guard let d = builtin, let f = setter else { return false }
        return f(d, Float(v.clamped(0, 1))) == 0
    }
    /// Darker than the lowest brightness, through the picture itself. Ends with the app.
    static func dim(_ amount: Double) {
        guard amount > 0, let d = builtin else { return CGDisplayRestoreColorSyncSettings() }
        let m = Float(1 - 0.9 * amount.clamped(0, 1))
        CGSetDisplayTransferByFormula(d, 0, m, 1, 0, m, 1, 0, m, 1)
    }
}

enum NightShift {
    private static let client: NSObject? = {
        _ = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY)
        return (NSClassFromString("CBBlueLightClient") as? NSObject.Type)?.init()
    }()
    private static func call<T>(_ name: String, _ t: T.Type) -> (NSObject, Selector, T)? {
        let s = NSSelectorFromString(name)
        guard let c = client, c.responds(to: s), let i = c.method(for: s) else { return nil }
        return (c, s, unsafeBitCast(i, to: t))
    }
    static var available: Bool { client != nil }
    static var on: Bool {
        guard let (c, s, f) = call("getBlueLightStatus:", (@convention(c) (NSObject, Selector, UnsafeMutableRawPointer) -> Bool).self) else { return false }
        let b = UnsafeMutableRawPointer.allocate(byteCount: 256, alignment: 16)
        b.initializeMemory(as: UInt8.self, repeating: 0, count: 256)
        defer { b.deallocate() }
        return f(c, s, b) && b.load(fromByteOffset: 1, as: UInt8.self) != 0
    }
    static func set(_ on: Bool) {
        if let (c, s, f) = call("setEnabled:", (@convention(c) (NSObject, Selector, Bool) -> Bool).self) { _ = f(c, s, on) }
    }
}

enum Grey {
    private static let getter = Private.sym("UniversalAccess", "UAGrayscaleIsEnabled", (@convention(c) () -> Bool).self)
    private static let setter = Private.sym("UniversalAccess", "UAGrayscaleSetEnabled", (@convention(c) (Bool) -> Void).self)
    static var available: Bool { getter != nil && setter != nil }
    static var on: Bool { getter?() ?? false }
    static func set(_ on: Bool) { setter?(on) }
}

enum Radio {
    static var wifi: Bool { CWWiFiClient.shared().interface()?.powerOn() ?? false }
    static func setWifi(_ on: Bool) { try? CWWiFiClient.shared().interface()?.setPower(on) }
    private static let btGet = Private.sym("IOBluetooth", "IOBluetoothPreferenceGetControllerPowerState", (@convention(c) () -> Int32).self)
    private static let btSet = Private.sym("IOBluetooth", "IOBluetoothPreferenceSetControllerPowerState", (@convention(c) (Int32) -> Void).self)
    /// macOS ends a program that a shell started when it asks about Bluetooth, so the trial does not.
    nonisolated(unsafe) static var asksBluetooth = true
    static var bluetooth: Bool { asksBluetooth && btGet?() == 1 }
    static func setBluetooth(_ on: Bool) { btSet?(on ? 1 : 0) }
}

/// macOS has no call that tells programs about Focus. Its own log says it at the moment of the change, and names nobody.
final class FocusWatch: @unchecked Sendable {
    private var process: Process?, input: Pipe?, buffer = Data(), log = FocusLog()
    var heard: @MainActor (Bool) -> Void = { _ in }
    func start() {
        let p = Process(), out = Pipe(), inn = Pipe()
        // The shell ends the log when the app is gone, however it went.
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "/usr/bin/log stream --style ndjson --predicate 'process == \"donotdisturbd\" AND category == \"StateProvider\" AND (eventMessage BEGINSWITH \"Calculate DND state for snapshot\" OR eventMessage BEGINSWITH \"State was updated: reason=\")' <&- & p=$!; cat >/dev/null; kill $p"]
        (p.standardOutput, p.standardInput, p.standardError) = (out, inn, FileHandle.nullDevice)
        out.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            self.take(d)
        }
        if (try? p.run()) != nil { (process, input) = (p, inn) }
    }
    func stop() { try? input?.fileHandleForWriting.close(); process = nil }
    private func take(_ d: Data) {
        buffer.append(d)
        while let i = buffer.firstIndex(of: 10) {
            let line = String(decoding: buffer[buffer.startIndex..<i], as: UTF8.self)
            buffer = Data(buffer[(i + 1)...])
            if let on = log.read(line) { DispatchQueue.main.async { self.heard(on) } }
        }
    }
}

/// Where the menus and icons of the menu bar are. Needs the Accessibility permission. Asks other programs, so never on the main thread.
enum MenuBar {
    static func items(front: pid_t?) -> [CGRect]? {
        guard AXIsProcessTrusted() else { return nil }
        let homes = ["com.apple.MenuBarAgent", "com.apple.controlcenter", "com.apple.systemuiserver", "com.apple.TextInputMenuAgent", "com.apple.Spotlight"]
        let others = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy != .prohibited || homes.contains($0.bundleIdentifier ?? "") }
        var out = front.map { frames($0, "AXMenuBar") } ?? []
        for a in others where a.processIdentifier != ProcessInfo.processInfo.processIdentifier { out += frames(a.processIdentifier, "AXExtrasMenuBar") }
        return out
    }
    private static func value(_ e: AXUIElement, _ k: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil
    }
    private static func frames(_ pid: pid_t, _ bar: String) -> [CGRect] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let b = value(app, bar), CFGetTypeID(b) == AXUIElementGetTypeID(), let kids = value(b as! AXUIElement, "AXChildren") as? [AXUIElement] else { return [] }
        return kids.compactMap { k in
            guard let p = value(k, "AXPosition"), let s = value(k, "AXSize"), CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
            var (at, size) = (CGPoint.zero, CGSize.zero)
            guard AXValueGetValue(p as! AXValue, .cgPoint, &at), AXValueGetValue(s as! AXValue, .cgSize, &size), at.y < 40 else { return nil }
            return CGRect(origin: at, size: size)
        }
    }
}
extension Signals {
    static func read() -> Signals {
        let p = Power.read()
        return Signals(plugged: p?.plugged, battery: p?.level, saver: ProcessInfo.processInfo.isLowPowerModeEnabled, micOff: Sound.mic.isMuted || Sound.mic.level == 0, wifi: Radio.wifi, link: WifiLink.shared.connected, bluetooth: Radio.asksBluetooth ? Radio.bluetooth : nil, airdrop: AirDrop.mode)
    }
}

enum Spaces {
    private typealias Main = @convention(c) () -> Int32
    private typealias Copy = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private static let main = Private.sym("SkyLight", "SLSMainConnectionID", Main.self)
    private static let copy = Private.sym("SkyLight", "SLSCopyManagedDisplaySpaces", Copy.self)
    /// The desktop on show belongs to a fullscreen app.
    static var fullscreen: Bool {
        guard let c = main?(), let a = copy?(c)?.takeRetainedValue() as? [[String: Any]] else { return false }
        return (a.first?["Current Space"] as? [String: Any])?["type"] as? Int == 4
    }
}

struct Power: Equatable {
    var level = 1.0, charging = false, plugged = false, minutes: Int?
    static func read() -> Power? {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        for s in IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef] {
            guard let d = IOPSGetPowerSourceDescription(info, s)?.takeUnretainedValue() as? [String: Any],
                  let n = d[kIOPSCurrentCapacityKey] as? Double, let m = d[kIOPSMaxCapacityKey] as? Double, m > 0 else { continue }
            let c = d[kIOPSIsChargingKey] as? Bool ?? false
            let t = d[c ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int
            return Power(level: n / m, charging: c, plugged: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue, minutes: t.flatMap { $0 > 0 ? $0 : nil })
        }
        return nil
    }
}

/// The Mac's own heat sensors. Apple silicon has many on the chip; the hottest counts, as with any thermometer for processors.
enum Heat {
    private typealias Make = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
    private typealias Match = @convention(c) (CFTypeRef, CFDictionary) -> Int32
    private typealias List = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
    private typealias Prop = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
    private typealias Event = @convention(c) (CFTypeRef, Int64, Int32, Int64) -> Unmanaged<CFTypeRef>?
    private typealias Value = @convention(c) (CFTypeRef, Int32) -> Double
    private static let event = Private.sym("IOKit", "IOHIDServiceClientCopyEvent", Event.self)
    private static let value = Private.sym("IOKit", "IOHIDEventGetFloatValue", Value.self)
    private static let client: CFTypeRef? = {
        guard let make = Private.sym("IOKit", "IOHIDEventSystemClientCreate", Make.self), let match = Private.sym("IOKit", "IOHIDEventSystemClientSetMatching", Match.self), let c = make(nil)?.takeRetainedValue() else { return nil }
        // Temperature sensors, in Apple's own part of the numbering.
        _ = match(c, ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5] as CFDictionary)
        return c
    }()
    private static let sensors: [(name: String, it: CFTypeRef)] = {
        guard let c = client, let list = Private.sym("IOKit", "IOHIDEventSystemClientCopyServices", List.self), let prop = Private.sym("IOKit", "IOHIDServiceClientCopyProperty", Prop.self) else { return [] }
        return (list(c)?.takeRetainedValue() as? [CFTypeRef] ?? []).compactMap { s in (prop(s, "Product" as CFString)?.takeRetainedValue() as? String).map { ($0, s) } }
    }()
    private static func hottest(_ part: String) -> Double? {
        guard let event, let value else { return nil }
        return sensors.filter { $0.name.contains(part) }.compactMap { s in event(s.it, 15, 0, 0).map { value($0.takeRetainedValue(), 15 << 16) } }.filter { $0 > 5 && $0 < 130 }.max()
    }
    static var chip: Double? { hottest("tdie") ?? hottest("SOC") }
    static var battery: Double? { hottest("battery") }
}

struct Stats: Equatable {
    var chip: Double?, battery: Double?
    var cpu = 0.0, memory = 0.0, disk = 0.0, down = 0.0, up = 0.0
}
final class StatsReader {
    private var ticks: (busy: Double, all: Double)?
    private var net: (down: Double, up: Double, at: Date)?
    func read() -> Stats {
        var s = Stats()
        (s.chip, s.battery) = (Heat.chip, Heat.battery)
        var info = host_cpu_load_info(), n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let ok = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &n) }
        }
        if ok == KERN_SUCCESS {
            let t = info.cpu_ticks
            let (busy, all) = (Double(t.0) + Double(t.1) + Double(t.3), Double(t.0) + Double(t.1) + Double(t.2) + Double(t.3))
            if let o = ticks, all > o.all { s.cpu = ((busy - o.busy) / (all - o.all)).clamped(0, 1) }
            ticks = (busy, all)
        }
        var vm = vm_statistics64(), m = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let got = withUnsafeMutablePointer(to: &vm) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(m)) { host_statistics64(host, HOST_VM_INFO64, $0, &m) }
        }
        if got == KERN_SUCCESS {
            // What Activity Monitor calls memory used: apps, wired and compressed.
            let pages = Double(vm.internal_page_count) - Double(vm.purgeable_count) + Double(vm.wire_count) + Double(vm.compressor_page_count)
            s.memory = (pages * Double(getpagesize()) / Double(ProcessInfo.processInfo.physicalMemory)).clamped(0, 1)
        }
        if let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
           let all = v.volumeTotalCapacity, all > 0, let free = v.volumeAvailableCapacityForImportantUsage {
            s.disk = (1 - Double(free) / Double(all)).clamped(0, 1)
        }
        var list: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&list) == 0 {
            var (down, up) = (0.0, 0.0)
            var p = list
            while let i = p {
                if let a = i.pointee.ifa_addr, a.pointee.sa_family == UInt8(AF_LINK), String(cString: i.pointee.ifa_name).hasPrefix("en"), let d = i.pointee.ifa_data {
                    let x = d.assumingMemoryBound(to: if_data.self).pointee
                    down += Double(x.ifi_ibytes)
                    up += Double(x.ifi_obytes)
                }
                p = i.pointee.ifa_next
            }
            freeifaddrs(list)
            let now = Date()
            if let o = net, down >= o.down, up >= o.up {
                let t = max(now.timeIntervalSince(o.at), 0.1)
                (s.down, s.up) = ((down - o.down) / t, (up - o.up) / t)
            }
            net = (down, up, now)
        }
        return s
    }
}
