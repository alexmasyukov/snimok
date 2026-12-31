import AppKit
import Carbon.HIToolbox

/// Проверка на настоящем экране, нужен доступ к записи экрана:
/// `open -n build/Снимок.app --args --livetest <файл отчёта>`. Снимает только своё тестовое окно.
final class LiveTest: NSObject, NSApplicationDelegate {
    private let report: URL
    private var lines: [String] = []

    init(report: URL) { self.report = report }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            do { try await run() } catch { check("без ошибок", false, "\(error)") }
            lines.append("END")
            try? lines.joined(separator: "\n").write(to: report, atomically: true, encoding: .utf8)
            exit(0)
        }
    }

    private func check(_ name: String, _ ok: Bool, _ info: String = "") {
        lines.append((ok ? "ok    " : "FAIL  ") + name + "  " + info)
    }

    @MainActor
    private func run() async throws {
        check("доступ к экрану", CGPreflightScreenCaptureAccess())
        let screen = NSScreen.screens[0]
        let size = CGSize(width: 520, height: 400)
        let window = NSWindow(contentRect: CGRect(x: screen.visibleFrame.midX - 260, y: screen.visibleFrame.midY - 200,
                                                  width: size.width, height: size.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.level = .floating
        window.isReleasedWhenClosed = false
        let scroll = NSScrollView(frame: CGRect(origin: .zero, size: size))
        let page = Page(frame: CGRect(x: 0, y: 0, width: size.width, height: 1600))
        scroll.documentView = page
        window.contentView = scroll
        window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(600))

        let started = Date()
        let full = try await Capture.image(of: screen)
        let scale = screen.backingScaleFactor
        check("весь экран", full.width == Int(screen.frame.width * scale) && full.height == Int(screen.frame.height * scale),
              "\(full.width)×\(full.height), \(Int(Date().timeIntervalSince(started) * 1000)) мс")

        let rect = CGRect(x: window.frame.minX, y: screen.frame.maxY - window.frame.maxY, width: size.width, height: size.height)
        let first = try await Capture.image(of: screen, rect: rect)
        let text = try await Task.detached { try OCR.recognize(first) }.value
        check("OCR с экрана", text.contains("Строка 0 проверка Save") && text.contains("Строка 5 проверка Save"),
              text.replacingOccurrences(of: "\n", with: " | ").prefix(160).description)

        let stitcher = Stitcher()
        var y: CGFloat = 0, lost = 0, drift: [String] = []
        if stitcher.add(first) == .lost { lost += 1 }
        while y < 1200 {
            y = min(y + 90, 1200)
            page.scroll(CGPoint(x: 0, y: y))
            try await Task.sleep(for: .milliseconds(80))
            let frame = try await Capture.image(of: screen, rect: rect)
            if stitcher.add(frame) == .lost { lost += 1 }
            let real = Int(scroll.contentView.bounds.minY * scale) + Int(size.height * scale)
            if stitcher.totalHeight != real { drift.append("y=\(y): \(stitcher.totalHeight) вместо \(real)") }
        }
        try await Task.sleep(for: .milliseconds(200))
        _ = stitcher.add(try await Capture.image(of: screen, rect: rect))
        let long = stitcher.result()
        // Система может не докрутить до самого конца, поэтому сверяемся с её фактическим положением.
        let expected = Int((scroll.contentView.bounds.minY + size.height) * scale)
        check("прокрутка", long?.height == expected && lost == 0 && drift.isEmpty, "высота \(long?.height ?? 0) из \(expected), положение \(scroll.contentView.bounds), потеряно \(lost), расхождения: \(drift)")
        // Настоящий оверлей: виден сразу, снимок под ним чистый, закрывается по Esc.
        let clean = try await Capture.image(of: screen, rect: rect)
        var got: [CanvasCommand] = []
        var canvas: Canvas?
        let t = Date()
        let overlay = Overlay(screens: [screen], mode: .edit, hint: "Проверка") { command, c, _ in got.append(command); canvas = c }
        CATransaction.flush()
        let shown = Int(Date().timeIntervalSince(t) * 1000)
        try await overlay.load()
        check("оверлей появляется сразу", shown < 100, "\(shown) мс, снимок готов через \(Int(Date().timeIntervalSince(t) * 1000)) мс")
        try await Task.sleep(for: .milliseconds(200))
        let shaded = try await Capture.image(of: screen, rect: rect)
        let under = try await Capture.image(of: screen, rect: rect, hidden: overlay.windowIDs)
        check("весь экран забелён без готовой области", Output.png(shaded, scale: 1) != Output.png(clean, scale: 1))
        check("оверлей не попадает в снимок", Output.png(under, scale: 1) == Output.png(clean, scale: 1))
        try? Output.png(try await Capture.image(of: screen, rect: rect), scale: 2)?
            .write(to: report.deletingPathExtension().appendingPathExtension("png"))
        try await Task.sleep(for: .milliseconds(400))
        let key = NSApp.keyWindow
        check("оверлей получает клавиатуру", key is KeyPanel && key?.frame == screen.frame)
        if let key, let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                               windowNumber: key.windowNumber, context: nil, characters: "\u{1b}",
                                               charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: UInt16(kVK_Escape)) {
            NSApp.sendEvent(esc)
        }
        check("Esc доходит до редактора", got == [.cancel] && canvas != nil && canvas?.selection == nil)
        overlay.close()
        window.orderOut(nil)
    }

    private final class Page: NSView {
        override var isFlipped: Bool { true }
        override func draw(_ dirtyRect: NSRect) {
            NSColor.white.setFill()
            bounds.fill()
            for i in 0..<53 {
                ("Строка \(i) проверка Save \(i * 7919 % 1000)" as NSString).draw(
                    at: CGPoint(x: 20, y: 8 + CGFloat(i) * 30),
                    withAttributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.black])
            }
        }
    }
}
