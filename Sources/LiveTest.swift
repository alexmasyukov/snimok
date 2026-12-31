import AppKit
import Carbon.HIToolbox

/// Проверка на настоящем экране, нужен доступ к записи экрана:
/// `open -n build/Снимок.app --args --livetest <файл отчёта>`. Снимает только своё тестовое окно.
final class LiveTest: NSObject, NSApplicationDelegate {
    let report: URL
    private var lines: [String] = []

    private let benchmark: Bool

    init(report: URL, benchmark: Bool = false) {
        self.report = report
        self.benchmark = benchmark
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            do { if benchmark { lines += try await Bench.run() } else { try await run() } } catch { check("без ошибок", false, "\(error)") }
            lines.append("END")
            try? lines.joined(separator: "\n").write(to: report, atomically: true, encoding: .utf8)
            exit(0)
        }
    }

    func check(_ name: String, _ ok: Bool, _ info: String = "") {
        lines.append((ok ? "ok    " : "FAIL  ") + name + "  " + info)
    }

    @MainActor
    private func run() async throws {
        check("доступ к экрану", CGPreflightScreenCaptureAccess())
        let screen = NSScreen.screens[0]
        try await firstShotAfterLaunch(screen)
        // Проверки двигают окно настроек, место пользователя возвращается.
        let frameKey = "NSWindow Frame " + SettingsWindow.frameName, userFrame = UserDefaults.standard.object(forKey: frameKey)
        try await settingsPlace(frameKey)
        try await settingsComeToFront()
        try await dockIcon()
        UserDefaults.standard.set(userFrame, forKey: frameKey)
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

        try await toasts(screen)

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

        try await stitching(screen, rect: rect, first: first, page: page, in: scroll)
        try await overlay(screen, rect: rect)
        window.orderOut(nil)
        try await video(screen)
    }

    /// Сообщения встают на выбранное место, пример живёт вместе с настройками.
    @MainActor
    private func toasts(_ screen: NSScreen) async throws {
        let place = Settings.shared.toastPlace
        let area = (NSScreen.underMouse ?? screen).visibleFrame
        var wrong: [String] = []
        for p in Toast.Place.allCases {
            Settings.shared.toastPlace = p
            Toast.show("Проверка")
            try await Task.sleep(for: .milliseconds(60))
            let f = Toast.frame ?? .zero
            if f.isEmpty || !area.contains(f) || f.origin != p.origin(f.size, in: area) { wrong.append("\(p) \(f)") }
        }
        Settings.shared.toastPlace = .top
        Toast.isPreviewing = true
        Toast.show("Проверка", seconds: 0.1)
        try await Task.sleep(for: .milliseconds(300))
        let back = Toast.text == Toast.previewText
        Toast.hide()
        let hidden = Toast.frame == nil
        Toast.resumePreview()
        let resumed = Toast.frame != nil
        Toast.isPreviewing = false
        check("пример уведомления висит, пока открыты настройки", back && hidden && resumed && Toast.frame == nil)
        Settings.shared.toastPlace = place
        check("уведомление встаёт в каждую из 8 точек", wrong.isEmpty, wrong.joined(separator: ", "))
    }

    /// Прокрутка своего окна шагами и склейка настоящих кадров.
    @MainActor
    private func stitching(_ screen: NSScreen, rect: CGRect, first: CGImage, page: NSView, in scroll: NSScrollView) async throws {
        let size = rect.size, scale = screen.backingScaleFactor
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
    }

    /// Виден сразу, снимок под ним чистый, закрывается по Esc.
    @MainActor
    private func overlay(_ screen: NSScreen, rect: CGRect) async throws {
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
        try await compareWithExport(overlay, screen: screen)
        (NSApp.keyWindow?.firstResponder as? Canvas)?.clearSelection()
        let key = NSApp.keyWindow
        check("оверлей получает клавиатуру", key is FloatingPanel && key?.frame == screen.frame)
        if let key, let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                               windowNumber: key.windowNumber, context: nil, characters: "\u{1b}",
                                               charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: UInt16(kVK_Escape)) {
            NSApp.sendEvent(esc)
        }
        check("Esc доходит до редактора", got == [.cancel] && canvas != nil && canvas?.selection == nil)
        overlay.close()
    }

    /// Список окон получен при запуске, когда своих окон ещё нет. Оверлей всё равно не должен попасть в снимок.
    @MainActor
    private func firstShotAfterLaunch(_ screen: NSScreen) async throws {
        await Capture.prepare()
        let known = Capture.knowsSelf
        // Чёрное окно выше обычных, чтобы съёмка не посчитала список устаревшим из-за него.
        let rect = CGRect(x: screen.frame.midX - 100, y: screen.frame.midY - 100, width: 200, height: 200)
        let black = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        black.isReleasedWhenClosed = false
        black.level = .statusBar
        black.backgroundColor = .black
        black.orderFrontRegardless()
        let overlay = Overlay(screens: [screen], mode: .edit, hint: "") { _, _, _ in }
        CATransaction.flush()
        let shot = try await Capture.image(of: screen, rect: CGRect(x: rect.minX + 50, y: screen.frame.height - rect.maxY + 50, width: 100, height: 100),
                                           hidden: overlay.windowIDs)
        overlay.close()
        black.orderOut(nil)
        let p = SelfTest.bytes(shot), i = (shot.height / 2 * shot.width + shot.width / 2) * 4
        check("первый снимок после запуска без белого слоя", p[i] < 10, "яркость \(p[i]), приложение было в списке: \(known)")
    }

    /// Первый раз по центру, потом там, где оставили.
    @MainActor
    private func settingsPlace(_ key: String) async throws {
        UserDefaults.standard.removeObject(forKey: key)
        let area = (NSScreen.underMouse ?? NSScreen.screens[0]).visibleFrame
        let first = SettingsWindow()
        first.show()
        try await Task.sleep(for: .milliseconds(300))
        let f = first.window.frame
        check("настройки открываются по центру", abs(f.midX - area.midX) <= 1 && abs(f.midY - area.midY) <= 1, "\(f) на \(area)")
        first.window.setFrameOrigin(CGPoint(x: f.minX - 150, y: f.minY + 20))
        let moved = first.window.frame
        first.window.close()
        first.window.setFrameAutosaveName("")
        let second = SettingsWindow()
        second.show()
        try await Task.sleep(for: .milliseconds(200))
        check("настройки помнят своё место", second.window.frame == moved, "\(second.window.frame), оставили \(moved)")
        second.window.close()
        second.window.setFrameAutosaveName("")
    }

    /// Значок в Dock появляется и прячется, а окно настроек остаётся впереди.
    @MainActor
    private func dockIcon() async throws {
        let hidden = NSApp.activationPolicy() == .accessory
        let settings = SettingsWindow()
        settings.show()
        try await Task.sleep(for: .milliseconds(200))
        Dock.apply(hidden: false)
        try await Task.sleep(for: .milliseconds(400))
        let shown = NSApp.activationPolicy() == .regular && NSApp.mainMenu?.items.isEmpty == false && settings.window.isKeyWindow
        Dock.apply(hidden: true)
        try await Task.sleep(for: .milliseconds(400))
        check("значок в Dock включается и прячется", hidden && shown && NSApp.activationPolicy() == .accessory
                && NSApp.mainMenu?.items.isEmpty != false && settings.window.isVisible && settings.window.isKeyWindow,
              "до \(hidden), со значком \(shown), после: режим \(NSApp.activationPolicy().rawValue), меню \(NSApp.mainMenu?.items.count ?? 0), окно \(settings.window.isKeyWindow)")
        settings.window.close()
        settings.window.setFrameAutosaveName("")
    }

    /// Окно настроек каждый раз выходит вперёд, даже если активно другое приложение.
    @MainActor
    private func settingsComeToFront() async throws {
        let app = SettingsWindow()
        var result = ""
        for _ in 0..<6 {
            NSApp.deactivate()
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.activate()
            try await Task.sleep(for: .milliseconds(250))
            app.show()
            try await Task.sleep(for: .milliseconds(350))
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
            let top = list.first { $0[kCGWindowLayer as String] as? Int == 0 }?[kCGWindowNumber as String] as? Int
            let w = app.window
            result += top == w.windowNumber ? (w.isKeyWindow ? "+" : "k") : "-"
            if result.count % 2 == 0 { w.close() } // то открываем заново, то поверх уже открытого
        }
        app.window.close()
        app.window.setFrameAutosaveName("")
        check("настройки всегда впереди и с клавиатурой", result == "++++++", result)
    }

    /// То, что видно на экране, должно совпасть с тем, что сохранится.
    @MainActor
    private func compareWithExport(_ overlay: Overlay, screen: NSScreen) async throws {
        guard let window = NSApp.keyWindow, let canvas = window.firstResponder as? Canvas else {
            return check("экран совпадает с файлом", false, "нет холста")
        }
        func send(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
            let e = NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: screen.frame.height - y), modifierFlags: [], timestamp: 0,
                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            switch type {
            case .leftMouseDown: canvas.mouseDown(with: e)
            case .leftMouseDragged: canvas.mouseDragged(with: e)
            default: canvas.mouseUp(with: e)
            }
        }
        func drag(_ p: [(CGFloat, CGFloat)]) {
            send(.leftMouseDown, p[0].0, p[0].1)
            for q in p.dropFirst() { send(.leftMouseDragged, q.0, q.1) }
            send(.leftMouseUp, p.last!.0, p.last!.1)
        }
        let area = CGRect(x: screen.frame.midX - 300, y: screen.frame.height / 2 - 220, width: 600, height: 440).integral
        let x = area.minX, y = area.minY
        drag([(x, y), (area.maxX, area.maxY)])
        canvas.setLineWidth(5)
        for (tool, color, p) in [
            (Tool.pixelate, 0, [(60, 60), (330, 200)]), (.arrow, 0, [(80, 380), (260, 260)]), (.line, 1, [(300, 400), (420, 250)]),
            (.rect, 3, [(440, 60), (560, 150)]), (.ellipse, 4, [(440, 180), (560, 280)]),
            (.pen, 5, [(80, 230), (120, 290), (170, 220), (220, 300)]), (.marker, 2, [(40, 330), (400, 330)]),
        ] as [(Tool, Int, [(CGFloat, CGFloat)])] {
            canvas.setTool(tool)
            canvas.setColor(Toolbar.colors[color])
            drag(p.map { (x + $0.0, y + $0.1) })
        }
        canvas.setTool(.text)
        canvas.setColor(Toolbar.colors[0])
        send(.leftMouseDown, x + 300, y + 350)
        send(.leftMouseUp, x + 300, y + 350)
        canvas.editor?.insertText("Надпись\nвторая", replacementRange: NSRange(location: 0, length: 0))
        canvas.setTool(.move)
        try await hoverWithRealMouse(window, screen: screen)
        guard let export = canvas.render() else { return check("экран совпадает с файлом", false, "нет картинки") }
        try await Task.sleep(for: .milliseconds(300))
        // Края с рамкой и ручками в сравнение не входят.
        let inner = area.insetBy(dx: 12, dy: 12), s = screen.backingScaleFactor
        let seen = try await Capture.image(of: screen, rect: inner)
        guard let saved = export.cropping(to: CGRect(x: 12 * s, y: 12 * s, width: inner.width * s, height: inner.height * s)) else { return }
        let a = SelfTest.bytes(seen), b = SelfTest.bytes(saved)
        let bad = a.count == b.count ? zip(a, b).reduce(0) { $0 + (abs(Int($1.0) - Int($1.1)) > 60 ? 1 : 0) } : -1
        check("экран совпадает с файлом", canvas.annotations.count == 8 && bad >= 0 && Double(bad) / Double(a.count) < 0.002,
              "фигур \(canvas.annotations.count), отличается \(bad) из \(a.count)")
        for (name, image) in [("seen", seen), ("saved", saved)] {
            try? Output.png(image, scale: s)?.write(to: report.deletingLastPathComponent().appendingPathComponent("live-\(name).png"))
        }
    }

    /// Двигает настоящий указатель по кнопкам и возвращает его на место.
    @MainActor
    private func hoverWithRealMouse(_ window: NSWindow, screen: NSScreen) async throws {
        func icons(_ v: NSView) -> [IconButton] { v.subviews.flatMap { ($0 as? IconButton).map { [$0] } ?? icons($0) } }
        let all = icons(window.contentView!).filter { !$0.isHiddenOrHasHiddenAncestor && $0.isEnabled }
        let top = NSScreen.screens[0].frame.height
        // Перенос указателя сам событий не шлёт, поэтому движение досылается отдельно.
        func warp(_ p: CGPoint) {
            CGWarpMouseCursorPosition(CGPoint(x: p.x, y: top - p.y))
            CGAssociateMouseAndMouseCursorPosition(1)
            if CGPreflightPostEventAccess() {
                CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: p.x, y: top - p.y),
                        mouseButton: .left)?.post(tap: .cghidEventTap)
            } else if let e = NSEvent.mouseEvent(with: .mouseMoved, location: window.convertPoint(fromScreen: p), modifierFlags: [],
                                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                context: nil, eventNumber: 0, clickCount: 0, pressure: 0) {
                NSApp.postEvent(e, atStart: false)
            }
        }
        let home = NSEvent.mouseLocation
        var wrong: [String] = []
        for b in all {
            let r = window.convertToScreen(b.convert(b.bounds, to: nil))
            warp(CGPoint(x: r.midX, y: r.midY))
            try await Task.sleep(for: .milliseconds(80))
            if all.filter(\.hover.isOver) != [b] { wrong.append(b.toolTip ?? "?") }
        }
        warp(CGPoint(x: screen.frame.midX, y: screen.frame.midY))
        try await Task.sleep(for: .milliseconds(80))
        let left = all.filter(\.hover.isOver).count
        warp(home)
        check("кнопка под указателем подсвечивается", !all.isEmpty && wrong.isEmpty && left == 0,
              "настоящие события: \(CGPreflightPostEventAccess()), кнопок \(all.count), мимо: \(wrong), осталось \(left)")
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
