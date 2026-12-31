import CoreGraphics

/// Картинка в серых тонах, где отличают нарисованное от фона.
struct Ink {
    private let width: Int
    private let height: Int
    private let gray: [UInt8]
    private let paper: Int

    init?(_ image: CGImage) {
        guard let gray = image.grayPixels else { return nil }
        // Фон — самая частая яркость.
        var count = [Int](repeating: 0, count: 256)
        for v in gray { count[Int(v)] += 1 }
        paper = count.indices.max { count[$0] < count[$1] } ?? 255
        (width, height, self.gray) = (image.width, image.height, gray)
    }

    private func isInk(_ x: Int, _ y: Int) -> Bool { abs(Int(gray[y * width + x]) - paper) > 50 }

    /// Нарисованное чёрным по белому, обрезанное впритык. Линии во всю ширину или высоту — чужая рамка, их нет.
    func cropped() -> CGImage? {
        let columns = (0..<width).filter { x in (0..<height).count { isInk(x, $0) } * 10 < height * 9 }
        let rows = (0..<height).filter { y in (0..<width).count { isInk($0, y) } * 10 < width * 9 }
        let xs = columns.filter { x in rows.contains { isInk(x, $0) } }, ys = rows.filter { y in columns.contains { isInk($0, y) } }
        guard let x0 = xs.first, let x1 = xs.last, let y0 = ys.first, let y1 = ys.last else { return nil }
        var pixels = paper < 128 ? gray.map { 255 - $0 } : gray
        let image = pixels.withUnsafeMutableBytes { CGContext.gray(width, height, data: $0.baseAddress)?.makeImage() }
        return image?.cropping(to: CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1))
    }
}
