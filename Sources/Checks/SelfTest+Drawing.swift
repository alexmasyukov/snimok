import AppKit

/// Картинки для проверок.
extension SelfTest {
    /// Белая картинка, на которой можно рисовать в точках от левого верхнего угла.
    static func picture(_ size: CGSize, scale: CGFloat, _ draw: () -> Void) -> CGImage {
        let ctx = CGContext.bitmap(Int(size.width * scale), Int(size.height * scale))!
        ctx.drawFlipped(scale: scale) {
            NSColor.white.setFill()
            CGRect(origin: .zero, size: size).fill()
            draw()
        }
        return ctx.makeImage()!
    }

    static func write(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat = 13, color: NSColor = .black) {
        (s as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [
            .font: NSFont.systemFont(ofSize: size), .foregroundColor: color])
    }

    /// Светлая или тёмная страница, рисовать на ней нужно переданным цветом.
    static func page(_ size: CGSize, dark: Bool = false, _ body: (NSColor) -> Void) -> CGImage {
        picture(size, scale: 2) {
            if dark {
                NSColor(white: 0.12, alpha: 1).setFill()
                CGRect(origin: .zero, size: size).fill()
            }
            body(dark ? NSColor(white: 0.85, alpha: 1) : .black)
        }
    }

    static func draw(_ image: CGImage, _ rect: CGRect) {
        NSImage(cgImage: image, size: rect.size).draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
