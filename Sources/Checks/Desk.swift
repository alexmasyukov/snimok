import AppKit

extension SelfTest {
    /// Холст с готовой картинкой в невидимом окне.
    struct Desk {
        static let size = CGSize(width: 1100, height: 700)
        let image: CGImage
        let window: NSWindow
        let root: NSView
        let canvas: Canvas
        let hand: CanvasDriver
        let out: URL

        @MainActor
        init(out: URL) {
            self.out = out
            image = SelfTest.picture(Self.size, scale: 2) {
                for i in 0..<24 { SelfTest.write("Строка \(i): пример содержимого экрана, секрет 4815162342", 60, 20 + CGFloat(i) * 27, size: 16) }
            }
            window = NSWindow(contentRect: CGRect(origin: .zero, size: Self.size), styleMask: .borderless, backing: .buffered, defer: false)
            canvas = Canvas(image: image, size: Self.size, scale: 2, mode: .edit, hint: "Подсказка")
            root = NSView(frame: canvas.frame)
            root.addSubview(canvas)
            root.wantsLayer = true
            window.contentView = root
            hand = CanvasDriver(canvas: canvas, window: window)
        }

        /// Весь экран со слоями, как его видно.
        @MainActor
        func shoot(_ name: String) {
            root.layoutSubtreeIfNeeded()
            root.displayIfNeeded()
            CATransaction.flush()
            let ctx = CGContext.bitmap(Int(Self.size.width) * 2, Int(Self.size.height) * 2)!
            ctx.scaleBy(x: 2, y: 2)
            root.layer?.render(in: ctx)
            ctx.makeImage()?.write(to: out.appendingPathComponent(name))
        }
    }
}
