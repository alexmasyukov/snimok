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

    /// Ждёт условие, но не дольше пяти секунд.
    private func wait(_ done: () -> Bool) async throws {
        for _ in 0..<100 where !done() { try await Task.sleep(for: .milliseconds(50)) }
    }
}
