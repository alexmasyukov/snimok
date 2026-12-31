import AppKit

let app = NSApplication.shared
if let i = CommandLine.arguments.firstIndex(of: "--selftest"), CommandLine.arguments.count > i + 1 {
    app.setActivationPolicy(.prohibited)
    exit(SelfTest.run(output: URL(fileURLWithPath: CommandLine.arguments[i + 1])) ? 0 : 1)
}
func argument(_ name: String) -> URL? {
    let args = CommandLine.arguments
    return args.firstIndex(of: name).flatMap { args.count > $0 + 1 ? URL(fileURLWithPath: args[$0 + 1]) : nil }
}
let delegate: NSApplicationDelegate = argument("--livetest").map { LiveTest(report: $0) }
    ?? argument("--bench").map { LiveTest(report: $0, benchmark: true) } ?? AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
