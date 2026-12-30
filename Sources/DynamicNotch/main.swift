import AppKit

setvbuf(stdout, nil, _IOLBF, 0)
MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let a = CommandLine.arguments
    if let i = a.firstIndex(of: "--snapshot"), i + 1 < a.count {
        Trial.pictures(URL(fileURLWithPath: a[i + 1]))
        exit(0)
    }
    if a.contains("--trial") { Trial.run() }
    // A second copy would show everything twice.
    let me = ProcessInfo.processInfo.processIdentifier
    if let id = Bundle.main.bundleIdentifier, NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0.processIdentifier != me }) { exit(0) }
    let island = Island()
    app.delegate = island
    withExtendedLifetime(island) { app.run() }
}
