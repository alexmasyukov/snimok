import CoreGraphics

/// Выделенная таблица, подготовленная для Vision: увеличенная и с полями цвета фона.
struct TablePicture {
    let source: CGImage
    let image: CGImage
    private let scale: CGFloat
    private static let pad: CGFloat = 60

    init?(_ source: CGImage, scale wanted: CGFloat? = nil) {
        let pad = Self.pad, shortest = min(source.width, source.height), longest = max(source.width, source.height)
        // Чем меньше область, тем сильнее её увеличивать.
        scale = min(wanted ?? (shortest < 400 ? 3 : (shortest < 1200 ? 2 : 1)), 8000 / CGFloat(longest))
        let w = CGFloat(source.width) * scale, h = CGFloat(source.height) * scale
        guard let ctx = CGContext.bitmap(Int(w + pad * 2), Int(h + pad * 2)), let paper = Self.paper(of: source) else { return nil }
        ctx.setFillColor(paper)
        ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        ctx.interpolationQuality = .high
        ctx.draw(source, in: CGRect(x: pad, y: pad, width: w, height: h))
        guard let image = ctx.makeImage() else { return nil }
        (self.source, self.image) = (source, image)
    }

    /// Кусок исходной картинки по месту в долях подготовленной (ноль снизу).
    func crop(_ box: CGRect) -> CGImage? {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let place = CGRect(x: (box.minX * w - Self.pad) / scale, y: ((1 - box.maxY) * h - Self.pad) / scale,
                           width: box.width * w / scale, height: box.height * h / scale)
        return source.cropping(to: place.integral.intersection(CGRect(x: 0, y: 0, width: source.width, height: source.height)))
    }

    /// Самый частый цвет по краю, с округлением: рамка таблицы реже фона.
    private static func paper(of image: CGImage) -> CGColor? {
        let n = 64
        var px = [UInt8](repeating: 0, count: n * n * 4)
        px.withUnsafeMutableBytes { buffer in
            let ctx = CGContext.bitmap(n, n, data: buffer.baseAddress, bytesPerRow: n * 4)
            ctx?.interpolationQuality = .none
            ctx?.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        }
        var seen: [[UInt8]: (count: Int, color: [CGFloat])] = [:]
        for i in 0..<n {
            for (x, y) in [(i, 0), (i, n - 1), (0, i), (n - 1, i)] {
                let rgb = (0..<3).map { px[(y * n + x) * 4 + $0] }
                seen[rgb.map { $0 >> 4 }, default: (0, rgb.map { CGFloat($0) / 255 })].count += 1
            }
        }
        return seen.values.max { $0.count < $1.count }.flatMap { CGColor(colorSpace: .standard, components: $0.color + [1]) }
    }
}
