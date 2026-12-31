import AppKit

enum Tool: Int, CaseIterable {
    case move, pen, line, arrow, rect, ellipse, marker, text, pixelate

    var symbol: String {
        ["arrow.up.and.down.and.arrow.left.and.right", "pencil", "line.diagonal", "arrow.up.right",
         "rectangle", "circle", "highlighter", "textformat", "square.grid.3x3.fill"][rawValue]
    }
    var title: String {
        ["Двигать (V)", "Карандаш (P)", "Линия (L)", "Стрелка (A)", "Прямоугольник (R)",
         "Круг (O)", "Маркер (M)", "Текст (T)", "Замылить пикселями (B)"][rawValue]
    }
    /// Коды клавиш, а не буквы: работает и в русской раскладке.
    var keyCode: UInt16 { [9, 35, 37, 0, 15, 31, 46, 17, 11][rawValue] }
}

struct Annotation {
    var tool: Tool
    var color: NSColor
    var width: CGFloat
    var points: [CGPoint]
    var text = ""

    /// Блок не мельче 10 точек, чтобы текст под ним нельзя было прочитать.
    static func pixelBlock(width: CGFloat) -> CGFloat { max(10, width * 2.5) }

    static func font(width: CGFloat) -> NSFont { .systemFont(ofSize: 10 + width * 3, weight: .semibold) }

    var attributes: [NSAttributedString.Key: Any] {
        [.font: Self.font(width: width), .foregroundColor: color]
    }

    /// Прямоугольник между первой и последней точкой.
    var box: CGRect {
        guard let a = points.first, let b = points.last else { return .zero }
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    var bounds: CGRect {
        if tool == .text {
            let size = (text as NSString).boundingRect(
                with: CGSize(width: 10000, height: 10000), options: .usesLineFragmentOrigin,
                attributes: attributes).size
            return CGRect(origin: points[0], size: CGSize(width: ceil(size.width), height: ceil(size.height)))
        }
        if tool == .pixelate { return box }
        return path.boundingBoxOfPath.insetBy(dx: -strokeWidth / 2, dy: -strokeWidth / 2)
    }

    var strokeWidth: CGFloat { tool == .marker ? width * 4 : width }

    var path: CGPath {
        let p = CGMutablePath()
        guard let a = points.first, let b = points.last else { return p }
        switch tool {
        case .pen, .marker:
            p.move(to: a)
            if points.count == 1 { p.addLine(to: a) }
            // Сглаживание: кривые через середины отрезков.
            for i in points.indices.dropFirst() {
                let prev = points[i - 1], cur = points[i]
                p.addQuadCurve(to: CGPoint(x: (prev.x + cur.x) / 2, y: (prev.y + cur.y) / 2), control: prev)
            }
            p.addLine(to: b)
        case .line, .arrow:
            p.move(to: a)
            p.addLine(to: b)
        case .ellipse: p.addEllipse(in: box)
        default: p.addRect(box)
        }
        return p
    }

    func contains(_ point: CGPoint) -> Bool {
        switch tool {
        case .text: bounds.insetBy(dx: -4, dy: -4).contains(point)
        case .pixelate: box.contains(point)
        default:
            path.copy(strokingWithWidth: max(strokeWidth, 12), lineCap: .round, lineJoin: .round, miterLimit: 10)
                .contains(point)
        }
    }

    mutating func offset(by d: CGPoint) {
        points = points.map { CGPoint(x: $0.x + d.x, y: $0.y + d.y) }
    }

    /// Слишком маленькая фигура — случайный клик.
    var isMeaningful: Bool {
        switch tool {
        case .text: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .pen, .marker: true
        default: hypot(box.width, box.height) > 3
        }
    }

    /// Рисует в перевёрнутом контексте: ноль слева сверху, единицы — точки.
    func draw(in ctx: CGContext, base: CGImage, baseScale: CGFloat) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setStrokeColor(color.cgColor)
        ctx.setFillColor(color.cgColor)
        ctx.setLineWidth(strokeWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(tool == .rect ? .miter : .round)
        switch tool {
        case .move: break
        case .text:
            (text as NSString).draw(with: bounds, options: .usesLineFragmentOrigin, attributes: attributes)
        case .pixelate: drawPixels(in: ctx, base: base, scale: baseScale)
        case .arrow: drawArrow(in: ctx)
        case .marker:
            ctx.setAlpha(0.4)
            ctx.addPath(path)
            ctx.strokePath()
        default:
            ctx.addPath(path)
            ctx.strokePath()
        }
    }

    private func drawArrow(in ctx: CGContext) {
        let a = points[0], b = points[points.count - 1]
        let length = hypot(b.x - a.x, b.y - a.y)
        guard length > 0 else { return }
        let ux = (b.x - a.x) / length, uy = (b.y - a.y) / length
        let head = min(10 + width * 3, length), half = head * 0.45
        let neck = CGPoint(x: b.x - ux * head, y: b.y - uy * head)
        if length > head {
            ctx.move(to: a)
            ctx.addLine(to: CGPoint(x: neck.x + ux, y: neck.y + uy))
            ctx.strokePath()
        }
        ctx.move(to: b)
        ctx.addLine(to: CGPoint(x: neck.x - uy * half, y: neck.y + ux * half))
        ctx.addLine(to: CGPoint(x: neck.x + uy * half, y: neck.y - ux * half))
        ctx.closePath()
        ctx.fillPath()
    }

    private func drawPixels(in ctx: CGContext, base: CGImage, scale: CGFloat) {
        let full = CGRect(x: 0, y: 0, width: base.width, height: base.height)
        let px = CGRect(x: box.minX * scale, y: box.minY * scale, width: box.width * scale,
                        height: box.height * scale).integral.intersection(full)
        guard !px.isEmpty, let crop = base.cropping(to: px) else { return }
        let block = Self.pixelBlock(width: width) * scale
        let w = max(1, Int(px.width / block)), h = max(1, Int(px.height / block))
        guard let small = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        small.interpolationQuality = .medium
        small.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let tiny = small.makeImage() else { return }
        ctx.interpolationQuality = .none
        ctx.translateBy(x: px.minX / scale, y: px.maxY / scale)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(tiny, in: CGRect(x: 0, y: 0, width: px.width / scale, height: px.height / scale))
    }
}
