import AppKit

let app = NSApplication.shared
if let i = CommandLine.arguments.firstIndex(of: "--selftest"), CommandLine.arguments.count > i + 1 {
    app.setActivationPolicy(.prohibited)
    exit(SelfTest.run(output: URL(fileURLWithPath: CommandLine.arguments[i + 1])) ? 0 : 1)
}
let live = CommandLine.arguments.firstIndex(of: "--livetest")
    .flatMap { CommandLine.arguments.count > $0 + 1 ? LiveTest(report: URL(fileURLWithPath: CommandLine.arguments[$0 + 1])) : nil }
let delegate: NSApplicationDelegate = live ?? AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
