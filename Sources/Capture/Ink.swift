import CoreGraphics

/// Картинка в серых тонах, где отличают нарисованное от фона.
struct Ink {
    let width: Int
    let height: Int
    private var gray: [UInt8]
    private let paper: Int

    init?(_ image: CGImage) {
        let w = image.width, h = image.height
        var gray = [UInt8](repeating: 0, count: w * h)
        let drawn = gray.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = Self.context(buffer.baseAddress, w, h) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        // Фон — самая частая яркость.
        var count = [Int](repeating: 0, count: 256)
        for v in gray { count[Int(v)] += 1 }
        paper = count.indices.max { count[$0] < count[$1] } ?? 255
        (width, height, self.gray) = (w, h, gray)
    }

    private static func context(_ data: UnsafeMutableRawPointer?, _ w: Int, _ h: Int) -> CGContext? {
        CGContext(data: data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    }

    private func isInk(_ x: Int, _ y: Int) -> Bool { abs(Int(gray[y * width + x]) - paper) > 50 }

    /// Нарисованное чёрным по белому, обрезанное впритык. Линии во всю ширину или высоту — чужая рамка, их нет.
    func cropped() -> CGImage? {
        let columns = (0..<width).filter { x in (0..<height).count { isInk(x, $0) } * 10 < height * 9 }
        let rows = (0..<height).filter { y in (0..<width).count { isInk($0, y) } * 10 < width * 9 }
        let xs = columns.filter { x in rows.contains { isInk(x, $0) } }, ys = rows.filter { y in columns.contains { isInk($0, y) } }
        guard let x0 = xs.first, let x1 = xs.last, let y0 = ys.first, let y1 = ys.last else { return nil }
        var copy = gray
        if paper < 128 { for i in copy.indices { copy[i] = 255 - copy[i] } }
        let image = copy.withUnsafeMutableBytes { Self.context($0.baseAddress, width, height)?.makeImage() }
        return image?.cropping(to: CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1))
    }
}
