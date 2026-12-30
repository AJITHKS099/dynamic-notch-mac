import AppKit
import NotchCore
import ScreenCaptureKit

/// Looks at the thin strip where the lyrics go, without the notch itself. The picture is only measured, never kept.
@MainActor final class Behind {
    private var filter: SCContentFilter?, made = Date.distantPast, panel = 0
    static var allowed: Bool { CGPreflightScreenCaptureAccess() }

    /// Whether there is anything to read or see in `part`, counted from the top left of `screen`. Nil when it cannot be told.
    func busy(_ part: CGRect, screen: NSScreen, without window: Int) async -> Bool? {
        guard Self.allowed else { return nil }
        do {
            if filter == nil || panel != window || Date().timeIntervalSince(made) > 60 {
                let all = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
                guard let d = all.displays.first(where: { $0.displayID == id }) else { return nil }
                filter = SCContentFilter(display: d, excludingWindows: all.windows.filter { Int($0.windowID) == window })
                (made, panel) = (Date(), window)
            }
            let c = SCStreamConfiguration()
            (c.sourceRect, c.width, c.height, c.showsCursor) = (part, Int(part.width), Int(part.height), false)
            let i = try await SCScreenshotManager.captureImage(contentFilter: filter!, configuration: c)
            var grey = [UInt8](repeating: 0, count: i.width * i.height)
            let ok = grey.withUnsafeMutableBytes { b -> Bool in
                guard let g = CGContext(data: b.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
                g.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
                return true
            }
            return ok ? hasContent(grey, width: i.width) : nil
        } catch {
            filter = nil
            return nil
        }
    }
}
