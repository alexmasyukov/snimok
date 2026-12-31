import CoreGraphics

/// Картинка, подготовленная для Vision: увеличенная и с полями цвета фона.
struct Prepared {
    let image: CGImage
    private let scale: CGFloat
    private static let pad: CGFloat = 60

    /// Чем меньше область, тем сильнее её увеличивать.
    static func scale(for image: CGImage) -> CGFloat {
        let shortest = min(image.width, image.height)
        return shortest < 400 ? 3 : (shortest < 1200 ? 2 : 1)
    }

    init?(_ source: CGImage, scale requested: CGFloat) {
        let longest = CGFloat(max(source.width, source.height)), pad = Self.pad
        scale = max(min(requested, 8000 / longest), 0.1)
        let w = CGFloat(source.width) * scale, h = CGFloat(source.height) * scale
        guard let ctx = CGContext.bitmap(Int(w + pad * 2), Int(h + pad * 2)) else { return nil }
        ctx.setFillColor(Self.background(of: source))
        ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        ctx.interpolationQuality = .high
        ctx.draw(source, in: CGRect(x: pad, y: pad, width: w, height: h))
        guard let image = ctx.makeImage() else { return nil }
        self.image = image
    }

    /// Место из долей готовой картинки (ноль снизу) — в пиксели исходной (ноль сверху).
    func original(_ box: CGRect) -> CGRect {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        return CGRect(x: (box.minX * w - Self.pad) / scale, y: ((1 - box.maxY) * h - Self.pad) / scale,
                      width: box.width * w / scale, height: box.height * h / scale)
    }

    /// Самый частый цвет по краям картинки.
    static func background(of image: CGImage) -> CGColor {
        let n = 64
        var px = [UInt8](repeating: 0, count: n * n * 4)
        px.withUnsafeMutableBytes { buf in
            let ctx = CGContext.bitmap(n, n, data: buf.baseAddress, bytesPerRow: n * 4)
            ctx?.interpolationQuality = .none
            ctx?.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        }
        var count: [Int: (Int, Int)] = [:]
        for y in 0..<n {
            for x in 0..<n where x == 0 || y == 0 || x == n - 1 || y == n - 1 {
                let i = (y * n + x) * 4
                let key = Int(px[i] >> 4) << 8 | Int(px[i + 1] >> 4) << 4 | Int(px[i + 2] >> 4)
                count[key] = ((count[key]?.0 ?? 0) + 1, i)
            }
        }
        let i = count.values.max { $0.0 < $1.0 }!.1
        return CGColor(colorSpace: .standard, components: [
            CGFloat(px[i]) / 255, CGFloat(px[i + 1]) / 255, CGFloat(px[i + 2]) / 255, 1])!
    }
}
