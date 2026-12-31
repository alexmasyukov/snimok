import AppKit

/// Проверка на настоящем экране, нужен доступ к записи экрана:
/// `open -n build/Снимок.app --args --livetest <файл отчёта>`. Снимает только своё тестовое окно.
@MainActor
final class LiveTest: NSObject, NSApplicationDelegate {
    let report: URL
    private let body: (LiveTest) async throws -> Void
    private var lines: [String] = []

    /// `body` выполняется, когда приложение запустилось, а отчёт появляется в конце целиком.
    init(report: URL, _ body: @escaping (LiveTest) async throws -> Void) {
        self.report = report
        self.body = body
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task {
            do { try await body(self) } catch { check("без ошибок", false, "\(error)") }
            log("END")
            try? lines.joined(separator: "\n").write(to: report, atomically: true, encoding: .utf8)
            exit(0)
        }
    }

    func log(_ line: String) { lines.append(line) }
    /// Файл или папка рядом с отчётом.
    func beside(_ name: String) -> URL { report.deletingLastPathComponent().appendingPathComponent(name) }

    /// Окно без рамки, которое снимают. Показывает его сама проверка.
    func plainWindow(_ frame: CGRect, level: NSWindow.Level, color: NSColor = .white) -> NSWindow {
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = level
        window.backgroundColor = color
        return window
    }

    func check(_ name: String, _ ok: Bool, _ info: String = "") { log((ok ? "ok    " : "FAIL  ") + name + "  " + info) }

    static func run(_ test: LiveTest) async throws { try await test.everything() }

    private func everything() async throws {
        check("доступ к экрану", ScreenAccess.isGranted)
        let screen = NSScreen.screens[0]
        try await firstShotAfterLaunch(screen)
        // Проверки двигают окно настроек, место пользователя возвращается.
        let frameKey = "NSWindow Frame " + SettingsWindow.frameName, userFrame = UserDefaults.standard.object(forKey: frameKey)
        try await settingsPlace(frameKey)
        try await settingsComeToFront()
        try await dockIcon()
        try await hotKeyLayouts()
        UserDefaults.standard.set(userFrame, forKey: frameKey)
        try await toasts()

        let size = CGSize(width: 520, height: 400)
        let window = plainWindow(CGRect(origin: CGPoint(x: screen.visibleFrame.midX - 260, y: screen.visibleFrame.midY - 200), size: size), level: .floating)
        let scroll = NSScrollView(frame: CGRect(origin: .zero, size: size))
        let page = Page(frame: CGRect(x: 0, y: 0, width: size.width, height: 1600))
        scroll.documentView = page
        window.contentView = scroll
        window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(600))

        let rect = CGRect(x: window.frame.minX, y: screen.frame.maxY - window.frame.maxY, width: size.width, height: size.height)
        let first = try await Capture.image(of: screen, rect: rect)
        try await shots(screen, first, rect: rect)
        try await stitching(screen, rect: rect, first: first, page: page, in: scroll)
        try await overlay(screen, rect: rect)
        try await earlyCommand(screen)
        try await shotFlow(screen, rect: rect)
        window.orderOut(nil)
        await saving(first)
        try await video(screen)
        try await videoFlow(screen)
    }

    /// Файл пишется в фоне, а главный поток свободен сразу.
    private func saving(_ image: CGImage) async {
        let folder = beside("live-saved")
        defer { try? FileManager.default.removeItem(at: folder) }
        Settings.shared.folder = folder
        let started = Date()
        for _ in 0..<3 { Exporter.export(image, scale: 2, .save) }
        let freed = Date().timeIntervalSince(started) * 1000, busy = Exporter.isBusy
        await Exporter.finish()
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let same = files.allSatisfy { NSBitmapImageRep(data: (try? Data(contentsOf: $0)) ?? Data())?.cgImage?.rgba == image.rgba }
        check("сохранение в фоне, ни один файл не потерян", busy && !Exporter.isBusy && files.count == 3 && same && Toast.text == "Сохранено",
              String(format: "главный поток занят %.1f мс, файлов %d", freed, files.count))
    }

    private func shots(_ screen: NSScreen, _ first: CGImage, rect: CGRect) async throws {
        let started = Date()
        let full = try await Capture.image(of: screen), scale = screen.backingScaleFactor
        check("весь экран", full.width == Int(screen.frame.width * scale) && full.height == Int(screen.frame.height * scale),
              "\(full.width)×\(full.height), \(Int(Date().timeIntervalSince(started) * 1000)) мс")
        // Мышью почти всегда попадаешь на половину точки, и система такой снимок сжимает и мылит.
        for (dx, dy, w, h) in [(0.5, 0, 300, 200), (0, 0.5, 300, 200), (10.5, 10.5, 200.5, 150.5)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            let part = try await Capture.image(of: screen, rect: CGRect(x: rect.minX + dx, y: rect.minY + dy, width: w, height: h))
            let exact = first.cropping(to: CGRect(x: dx * scale, y: dy * scale, width: w * scale, height: h * scale))!
            check("область с края \(dx)×\(dy) точки чёткая", part.difference(from: exact, over: 0) == 0, "\(part.width)×\(part.height)")
        }
        let text = try await Task.detached { OCR.text(try OCR.recognize(first)) }.value
        check("OCR с экрана", text.contains("Строка 0 проверка Save") && text.contains("Строка 5 проверка Save"),
              text.replacingOccurrences(of: "\n", with: " | ").prefix(160).description)
    }
}
