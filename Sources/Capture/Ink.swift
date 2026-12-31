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

    private func isInk(_ x: Int, _ y: Int, over threshold: Int = 50) -> Bool { abs(Int(gray[y * width + x]) - paper) > threshold }

    /// Нарисованное чёрным по белому, обрезанное впритык. Линии во всю ширину или высоту — рамка таблицы, их нет.
    func cropped() -> (image: CGImage, isDash: Bool)? {
        let columns = (0..<width).filter { x in (0..<height).count { isInk(x, $0) } * 10 < height * 9 }
        let rows = (0..<height).filter { y in (0..<width).count { isInk($0, y) } * 10 < width * 9 }
        let xs = columns.filter { x in rows.contains { isInk(x, $0) } }, ys = rows.filter { y in columns.contains { isInk($0, y) } }
        guard let x0 = xs.first, let x1 = xs.last, let y0 = ys.first, let y1 = ys.last else { return nil }
        let box = CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)
        let filled = ys.reduce(0) { sum, y in sum + xs.count { isInk($0, y) } }
        let isDash = box.width > box.height * 1.8 && Double(filled) > Double(box.width * box.height) * 0.8
        var copy = gray
        if paper < 128 { for i in copy.indices { copy[i] = 255 - copy[i] } }
        let image = copy.withUnsafeMutableBytes { Self.context($0.baseAddress, width, height)?.makeImage() }
        return image?.cropping(to: box).map { ($0, isDash) }
    }

    /// Сколько горизонтальных линий или полос проходит через всю ширину.
    func ruledRows() -> Int {
        var runs = 0, inside = false
        for y in 0..<height {
            let solid = (0..<width).count { isInk($0, y, over: 6) } * 100 > width * 97
            if solid, !inside { runs += 1 }
            inside = solid
        }
        return runs
    }
}
