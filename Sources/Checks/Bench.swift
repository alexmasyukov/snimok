import AppKit

/// Замер отклика на настоящем экране: `open -n build/Снимок.app --args --bench <файл отчёта>`.
/// Время — от события мыши до отправки кадра системе; кадр на 120 Гц длится 8,3 мс.
@MainActor
enum Bench {
    static func run(_ test: LiveTest) async throws {
        let screen = NSScreen.screens[0], size = screen.frame.size
        func ms(_ body: () -> Void) -> Double {
            let t = DispatchTime.now().uptimeNanoseconds
            body()
            return Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6
        }
        func report(_ name: String, _ values: [Double]) {
            let v = values.sorted()
            test.log(String(format: "%@: медиана %.2f мс, худшие 5%% %.2f мс", name, v[v.count / 2], v[Int(Double(v.count) * 0.95)]))
        }

        await Capture.prepare()
        Overlay.warmUp()
        var show: [Double] = [], ready: [Double] = [], close: [Double] = []
        for _ in 0..<8 {
            var overlay: Overlay!
            let t = DispatchTime.now().uptimeNanoseconds
            show.append(ms {
                overlay = Overlay(screens: [screen], mode: .edit, hint: "Замер") { _, _, _ in }
                CATransaction.flush()
            })
            try await overlay.load()
            CATransaction.flush()
            ready.append(Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6)
            close.append(ms { overlay.close(); CATransaction.flush() })
            try await Task.sleep(for: .milliseconds(80))
        }
        test.log(String(format: "Самое первое появление: фон %.1f мс, снимок %.1f мс", show[0], ready[0]))
        report("Появление фона", show)
        report("Снимок под ним готов", ready)
        report("Закрытие", close)

        let overlay = Overlay(screens: [screen], mode: .edit, hint: "Замер") { _, _, _ in }
        overlay.prepareToolbars()
        try await overlay.load()
        guard let window = NSApp.keyWindow, let canvas = window.firstResponder as? Canvas else { return test.log("нет окна") }
        let hand = CanvasDriver(canvas: canvas, window: window)
        func frame(_ body: () -> Void) -> Double {
            ms { body(); window.displayIfNeeded(); CATransaction.flush() }
        }
        /// Тянет мышь по волне через всю область в темпе экрана.
        func drag(_ name: String, from a: CGPoint, to b: CGPoint) async throws {
            var times: [Double] = []
            let down = frame { hand.press((a.x, a.y)) }
            for i in 1...90 {
                let t = CGFloat(i) / 90
                let p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t + sin(t * 20) * 30)
                times.append(frame { hand.pull((p.x, p.y)) })
                try await Task.sleep(for: .milliseconds(4))
            }
            let up = frame { hand.release((b.x, b.y)) }
            report(name, times)
            test.log(String(format: "    нажатие %.2f мс, отпускание %.2f мс", down, up))
        }
        try await drag("Выделение области", from: CGPoint(x: 60, y: 60), to: CGPoint(x: size.width - 80, y: size.height - 100))
        let a = CGPoint(x: 120, y: 140), b = CGPoint(x: size.width - 200, y: size.height - 220)
        for tool in [Tool.arrow, .pen, .marker, .rect, .pixelate] {
            canvas.setTool(tool)
            try await drag("\(tool)", from: a, to: b)
        }
        canvas.setTool(.arrow)
        var moves: [Double] = []
        for i in 0..<90 {
            moves.append(frame { hand.move((200 + CGFloat(i) * 8, 400)) })
            try await Task.sleep(for: .milliseconds(4))
        }
        report("Движение контура", moves)
        moves = (0..<40).map { i in frame { canvas.setLineWidth(CGFloat(i % 20)) } }
        report("Смена толщины", moves)
        if let grip = canvas.labelFrame {
            try await drag("Перетаскивание области", from: CGPoint(x: grip.midX, y: grip.midY), to: CGPoint(x: grip.midX + 30, y: grip.midY + 30))
        }
        // Копирование всего экрана: сколько стоит главный поток и сколько ждёт буфер обмена.
        guard let image = canvas.render() else { return test.log("нет картинки") }
        overlay.close()
        let scale = screen.backingScaleFactor
        test.log(String(format: "Сборка картинки: %.1f мс, кодирование %.1f мс", ms { _ = canvas.render() }, ms { _ = Output.png(image, scale: scale) }))
    }
}
