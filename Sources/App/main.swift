import AppKit

let app = NSApplication.shared
let delegate: NSApplicationDelegate
switch Launch.mode {
case .selfTest:
    app.setActivationPolicy(.prohibited)
    exit(MainActor.assumeIsolated { SelfTest.run(output: Launch.output, part: Launch.value(of: "--part")) } ? 0 : 1)
case .liveTest: delegate = MainActor.assumeIsolated { LiveTest(report: Launch.output, LiveTest.run) }
case .bench: delegate = MainActor.assumeIsolated { LiveTest(report: Launch.output, Bench.run) }
case .app: delegate = MainActor.assumeIsolated { AppDelegate() }
}
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
