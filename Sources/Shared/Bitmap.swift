import AppKit

extension CGColorSpace {
    static let standard = CGColorSpace(name: CGColorSpace.sRGB)!
}

extension CGImage {
    /// Пространство, в котором копию можно нарисовать без потери цвета.
    var drawableSpace: CGColorSpace {
        colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? .standard
    }

    /// Самостоятельная копия верхних строк: в отличие от `cropping`, не держит в памяти оригинал.
    func copyingTop(_ rows: Int) -> CGImage? {
        guard rows < height, let part = cropping(to: CGRect(x: 0, y: 0, width: width, height: rows)),
              let ctx = CGContext.bitmap(width, rows, drawableSpace) else { return nil }
        ctx.draw(part, in: CGRect(x: 0, y: 0, width: width, height: rows))
        return ctx.makeImage()
    }
}

extension CGContext {
    /// Обычная картинка RGBA, 8 бит на канал.
    static func bitmap(_ width: Int, _ height: Int, _ space: CGColorSpace = .standard, data: UnsafeMutableRawPointer? = nil,
                       bytesPerRow: Int = 0) -> CGContext? {
        CGContext(data: data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// Рисование средствами AppKit в координатах экрана: ноль слева сверху, единицы — точки.
    func drawFlipped(scale: CGFloat, _ body: () -> Void) {
        saveGState()
        translateBy(x: 0, y: CGFloat(height))
        scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: self, flipped: true)
        body()
        NSGraphicsContext.restoreGraphicsState()
        restoreGState()
    }
}
