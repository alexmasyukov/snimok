import AppKit
import Carbon.HIToolbox

/// Оверлей на настоящем экране: появление, чистый снимок под ним, совпадение с файлом, подсветка кнопок.
extension LiveTest {
    /// Список окон получен при запуске, когда своих окон ещё нет. Оверлей всё равно не должен попасть в снимок.
    func firstShotAfterLaunch(_ screen: NSScreen) async throws {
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
                                           own: .hiding(overlay.windowIDs))
        overlay.close()
        black.orderOut(nil)
        let light = shot.rgba[(shot.height / 2 * shot.width + shot.width / 2) * 4]
        check("первый снимок после запуска без белого слоя", light < 10, "яркость \(light), приложение было в списке: \(known)")
    }

    /// Виден сразу, снимок под ним чистый, закрывается по Esc.
    func overlay(_ screen: NSScreen, rect: CGRect) async throws {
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
        let under = try await Capture.image(of: screen, rect: rect, own: .hiding(overlay.windowIDs))
        check("весь экран забелён без готовой области", shaded.rgba != clean.rgba)
        check("оверлей не попадает в снимок", under.rgba == clean.rgba)
        shaded.write(to: report.deletingPathExtension().appendingPathExtension("png"))
        try await Task.sleep(for: .milliseconds(400))
        try await compareWithExport(overlay, screen: screen)
        (NSApp.keyWindow?.firstResponder as? Canvas)?.clearSelection()
        let key = NSApp.keyWindow
        check("оверлей получает клавиатуру", key is FloatingPanel && key?.frame == screen.frame)
        if let key { NSApp.sendEvent(.key(kVK_Escape, "\u{1b}", in: key)) }
        check("Esc доходит до редактора", got == [.cancel] && canvas != nil && canvas?.selection == nil)
        overlay.close()
    }

    /// Область выбрана раньше, чем готов снимок, да ещё и на втором экране: команда ждёт его и приходит один раз.
    func earlyCommand(_ screen: NSScreen) async throws {
        var got: [(CanvasCommand, CGSize)] = []
        var overlay: Overlay!
        overlay = Overlay(screens: [screen, screen], mode: .pick, hint: "") { command, canvas, _ in
            let crop = canvas.croppedBase()
            got.append((command, CGSize(width: crop?.width ?? 0, height: crop?.height ?? 0)))
            overlay.close()
        }
        let ids = overlay.windowIDs
        let panels = NSApp.windows.filter { ids.contains(CGWindowID($0.windowNumber)) }
        guard panels.count == 2, let canvas = panels[1].contentView?.all(Canvas.self).first else { return check("команда ждёт снимок", false) }
        CanvasDriver(canvas: canvas, window: panels[1]).drag([(100, 100), (300, 250)])
        let early = got.count
        try await overlay.load()
        let s = screen.backingScaleFactor
        check("команда раньше снимка ждёт его, экраны снимаются вместе", early == 0 && got.count == 1 && got.first?.0 == .picked
                && got.first?.1 == CGSize(width: 200 * s, height: 150 * s) && !panels[0].isVisible, "\(got)")
    }

    /// То, что видно на экране, должно совпасть с тем, что сохранится.
    func compareWithExport(_ overlay: Overlay, screen: NSScreen) async throws {
        guard let window = NSApp.keyWindow, let canvas = window.firstResponder as? Canvas else {
            return check("экран совпадает с файлом", false, "нет холста")
        }
        let hand = CanvasDriver(canvas: canvas, window: window)
        let area = CGRect(x: screen.frame.midX - 300, y: screen.frame.height / 2 - 220, width: 600, height: 440).integral
        let x = area.minX, y = area.minY
        hand.drag([(x, y), (area.maxX, area.maxY)])
        canvas.setLineWidth(5)
        for (tool, color, points) in [
            (Tool.pixelate, 0, [(60, 60), (330, 200)]), (.arrow, 0, [(80, 380), (260, 260)]), (.line, 1, [(300, 400), (420, 250)]),
            (.rect, 3, [(440, 60), (560, 150)]), (.ellipse, 4, [(440, 180), (560, 280)]),
            (.pen, 5, [(80, 230), (120, 290), (170, 220), (220, 300)]), (.marker, 2, [(40, 330), (400, 330)]),
        ] as [(Tool, Int, [CanvasDriver.Point])] {
            canvas.setTool(tool)
            canvas.setColor(Tool.colors[color])
            hand.drag(points.map { (x + $0.0, y + $0.1) })
        }
        canvas.setTool(.text)
        canvas.setColor(Tool.colors[0])
        hand.type("Надпись\nвторая", at: (x + 300, y + 350))
        canvas.setTool(.move)
        try await hoverWithRealMouse(window, screen: screen)
        guard let export = canvas.render() else { return check("экран совпадает с файлом", false, "нет картинки") }
        try await Task.sleep(for: .milliseconds(300))
        // Края с рамкой и ручками в сравнение не входят.
        let inner = area.insetBy(dx: 12, dy: 12), s = screen.backingScaleFactor
        let seen = try await Capture.image(of: screen, rect: inner)
        guard let saved = export.cropping(to: CGRect(x: 12 * s, y: 12 * s, width: inner.width * s, height: inner.height * s)) else { return }
        let off = seen.difference(from: saved, over: 60)
        check("экран совпадает с файлом", canvas.annotations.count == 8 && off < 0.002,
              String(format: "фигур %d, отличается %.5f", canvas.annotations.count, off))
        for (name, image) in [("seen", seen), ("saved", saved)] {
            image.write(to: report.deletingLastPathComponent().appendingPathComponent("live-\(name).png"), scale: s)
        }
    }

    /// Двигает настоящий указатель по кнопкам и возвращает его на место.
    func hoverWithRealMouse(_ window: NSWindow, screen: NSScreen) async throws {
        let all = window.contentView!.all(IconButton.self).filter { !$0.isHiddenOrHasHiddenAncestor && $0.isEnabled }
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
}
