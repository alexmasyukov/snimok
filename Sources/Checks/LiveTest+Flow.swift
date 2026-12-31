import AppKit
import Carbon.HIToolbox

/// Путь пользователя целиком: хоткей → область → буфер, текст, видео или прокрутка.
extension LiveTest {
    func shotFlow(_ screen: NSScreen, rect: CGRect) async throws {
        var area: CGRect?
        let flow = ShotFlow(onVideoArea: { area = $1 })

        /// Нажимает хоткей, дожидается снимка и выделяет область.
        func pick(_ action: Action) async throws -> CanvasDriver? {
            flow.start(action, pressed: Date())
            guard let window = NSApp.keyWindow, let canvas = window.firstResponder as? Canvas else { return nil }
            try await wait { canvas.image != nil }
            let hand = CanvasDriver(canvas: canvas, window: window)
            if action != .screen { hand.drag([(rect.minX, rect.minY), (rect.maxX, rect.maxY)]) }
            return hand
        }

        try await pick(.area)?.key(kVK_ANSI_C, .command)
        let closed = !flow.isPicking
        await Exporter.finish()
        let copied = Output.board.data(forType: .png).flatMap(NSBitmapImageRep.init)
        let scale = Int(screen.backingScaleFactor)
        check("скриншот области попадает в буфер", closed && Toast.text == "Скопировано"
                && copied?.pixelsWide == Int(rect.width) * scale && copied?.pixelsHigh == Int(rect.height) * scale,
              "\(copied?.pixelsWide ?? 0)×\(copied?.pixelsHigh ?? 0)")

        let whole = try await pick(.screen)
        let everything = whole?.canvas.selection == whole?.canvas.bounds
        whole?.key(kVK_Escape)
        check("весь экран выделяется сразу, Esc закрывает", everything && !flow.isPicking)

        _ = try await pick(.ocr)
        try await wait { Toast.text == "Текст распознан" }
        let text = Output.board.string(forType: .string) ?? ""
        check("текст попадает в буфер", text.contains("проверка Save") && Toast.text == "Текст распознан", String(text.prefix(40)))

        try await tableAndCode(screen, flow)

        _ = try await pick(.video)
        check("область для видео передаётся записи", area == rect && !flow.isPicking, "\(area ?? .null)")

        _ = try await pick(.scroll)
        let scrolling = flow.isScrolling
        try await Task.sleep(for: .milliseconds(200))
        flow.continueScroll(.area)
        let deaf = flow.isScrolling
        flow.continueScroll(.scroll)
        try await wait { !DocumentWindow.opened.isEmpty }
        let window = DocumentWindow.opened.first?.window
        let shown = window?.isVisible == true && !flow.isScrolling
        window?.close()
        check("прокрутка открывает окно с результатом", scrolling && deaf && shown && DocumentWindow.opened.isEmpty)
    }

    /// Таблица и QR-код в окне на экране: у таблицы своя клавиша, код понимает обычное распознавание.
    private func tableAndCode(_ screen: NSScreen, _ flow: ShotFlow) async throws {
        let rows = [["Месяц", "Продажи", "Возвраты"], ["Январь", "12480", "7"], ["Февраль", "9315", "0"], ["Март", "15002", "12"]]
        let table = SelfTest.picture(of: rows, .ruled, columns: [120, 120, 120])
        let code = SelfTest.code("CIQRCodeGenerator", "https://example.com/снимок")
        for (action, image, size, toast) in [(Action.table, table, CGSize(width: table.width / 2, height: table.height / 2), "Таблица распознана"),
                                             (.ocr, code, CGSize(width: 160, height: 160), "QR-код распознан")] {
            let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: screen.frame.midX - 200, y: screen.frame.midY - 100), size: size),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = .statusBar
            window.contentView = NSImageView(image: NSImage(cgImage: image, size: size))
            window.backgroundColor = .white
            window.orderFrontRegardless()
            try await Task.sleep(for: .milliseconds(200))
            flow.start(action, pressed: Date())
            guard let overlay = NSApp.keyWindow, let canvas = overlay.firstResponder as? Canvas else { return check(toast, false, "нет холста") }
            let f = window.frame, top = screen.frame.maxY - f.maxY, started = Date()
            CanvasDriver(canvas: canvas, window: overlay).drag([(f.minX, top), (f.maxX, top + f.height)])
            // После новой сборки модель таблиц готовится до полутора минут.
            try await wait(seconds: 90) { Toast.text == toast || Toast.text.contains("не ") }
            let took = Int(Date().timeIntervalSince(started) * 1000)
            window.orderOut(nil)
            let text = Output.board.string(forType: .string) ?? ""
            let right = image === code ? text == "https://example.com/снимок" && Output.board.string(forType: .html) == nil
                : text == rows.map { $0.joined(separator: "\t") }.joined(separator: "\n") && Output.board.string(forType: .html)?.contains("<td>12480</td>") == true
            check("\(toast) и попадает в буфер", Toast.text == toast && right, "\(took) мс, \(text.debugDescription)")
        }
    }

    private func wait(seconds: Int = 5, _ done: () -> Bool) async throws {
        for _ in 0..<seconds * 20 where !done() { try await Task.sleep(for: .milliseconds(50)) }
    }
}
