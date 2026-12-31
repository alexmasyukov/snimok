import AppKit

extension CGColorSpace {
    static let standard = CGColorSpace(name: CGColorSpace.sRGB)!
}

extension CGImage {
    var bounds: CGRect { CGRect(x: 0, y: 0, width: width, height: height) }

    /// Пространство, в котором копию можно нарисовать без потери цвета.
    var drawableSpace: CGColorSpace {
        colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? .standard
    }

    /// Яркость каждого пикселя, построчно.
    var grayPixels: [UInt8]? {
        var gray = [UInt8](repeating: 0, count: width * height)
        let isDrawn = gray.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext.gray(width, height, data: buffer.baseAddress) else { return false }
            ctx.draw(self, in: bounds)
            return true
        }
        return isDrawn ? gray : nil
    }

    /// Самостоятельная копия верхних строк: в отличие от `cropping`, не держит в памяти оригинал.
    func copyingTop(_ rows: Int) -> CGImage? {
        guard rows < height, let part = cropping(to: CGRect(x: 0, y: 0, width: width, height: rows)),
              let ctx = CGContext.bitmap(width, rows, drawableSpace) else { return nil }
        ctx.draw(part, in: ctx.bounds)
        return ctx.makeImage()
    }
}

extension CGContext {
    var bounds: CGRect { CGRect(x: 0, y: 0, width: width, height: height) }

    /// Обычная картинка RGBA, 8 бит на канал.
    static func bitmap(_ width: Int, _ height: Int, _ space: CGColorSpace = .standard, data: UnsafeMutableRawPointer? = nil,
                       bytesPerRow: Int = 0) -> CGContext? {
        CGContext(data: data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerRow, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// Картинка в серых тонах: байт на пиксель, строки вплотную.
    static func gray(_ width: Int, _ height: Int, data: UnsafeMutableRawPointer? = nil) -> CGContext? {
        CGContext(data: data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    }

    /// Закрашивает всю картинку, по умолчанию белым.
    func fill(with color: CGColor = CGColor(gray: 1, alpha: 1)) {
        setFillColor(color)
        fill(bounds)
    }

    /// Рисование средствами AppKit: надписи, фигуры. `flipped` — ноль сверху.
    func withAppKit(flipped: Bool = false, _ body: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: self, flipped: flipped)
        body()
        NSGraphicsContext.restoreGraphicsState()
    }

    /// То же в координатах экрана: ноль слева сверху, единицы — точки.
    func drawFlipped(scale: CGFloat, _ body: () -> Void) {
        saveGState()
        translateBy(x: 0, y: CGFloat(height))
        scaleBy(x: scale, y: -scale)
        withAppKit(flipped: true, body)
        restoreGState()
    }
}
