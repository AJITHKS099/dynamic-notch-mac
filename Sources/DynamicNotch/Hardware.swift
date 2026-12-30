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
    static var bluetooth: Bool { btGet?() == 1 }
    static func setBluetooth(_ on: Bool) { btSet?(on ? 1 : 0) }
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

struct Stats: Equatable {
    var cpu = 0.0, memory = 0.0, disk = 0.0, down = 0.0, up = 0.0
}
final class StatsReader {
    private var ticks: (busy: Double, all: Double)?
    private var net: (down: Double, up: Double, at: Date)?
    func read() -> Stats {
        var s = Stats()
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
