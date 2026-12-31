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

/// Одна пометка. Геометрия общая для экрана (`Stage`) и для готовой картинки (`draw`),
/// поэтому сохраняется ровно то, что видно.
struct Annotation: Equatable {
    let id = UUID()
    var tool: Tool
    var color: NSColor
    var width: CGFloat
    var points: [CGPoint]
    var text = ""

    static let markerOpacity: CGFloat = 0.4

    /// Блок не мельче 10 точек, чтобы текст под ним нельзя было прочитать.
    static func pixelBlock(width: CGFloat) -> CGFloat { max(10, (width * 2.5).rounded()) }
    static func font(width: CGFloat) -> NSFont { .systemFont(ofSize: 10 + width * 3, weight: .semibold) }

    var attributes: [NSAttributedString.Key: Any] {
        [.font: Self.font(width: width), .foregroundColor: color]
    }

    var strokeWidth: CGFloat { tool == .marker ? width * 4 : width }

    /// Прямоугольник между первой и последней точкой.
    var box: CGRect {
        guard let a = points.first, let b = points.last else { return .zero }
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    var bounds: CGRect {
        switch tool {
        case .text:
            let size = (text as NSString).boundingRect(
                with: CGSize(width: 10000, height: 10000), options: .usesLineFragmentOrigin,
                attributes: attributes).size
            return CGRect(origin: points[0], size: CGSize(width: ceil(size.width), height: ceil(size.height)))
        case .pixelate: return box
        case .arrow: return path.boundingBoxOfPath
        default: return path.boundingBoxOfPath.insetBy(dx: -strokeWidth / 2, dy: -strokeWidth / 2)
        }
    }

    /// Стрелка — готовый контур под заливку, остальное — линия, которую обводят.
    var isFilled: Bool { tool == .arrow }
    var lineJoin: CGLineJoin { tool == .rect ? .miter : .round }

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
        case .arrow: return arrowPath(from: a, to: b)
        case .line:
            p.move(to: a)
            p.addLine(to: b)
        case .ellipse: p.addEllipse(in: box)
        default: p.addRect(box)
        }
        return p
    }

    private func arrowPath(from a: CGPoint, to b: CGPoint) -> CGPath {
        let length = hypot(b.x - a.x, b.y - a.y)
        guard length > 0 else { return CGMutablePath() }
        let ux = (b.x - a.x) / length, uy = (b.y - a.y) / length
        let head = min(10 + width * 3, length), half = head * 0.45
        let neck = CGPoint(x: b.x - ux * head, y: b.y - uy * head)
        let tip = CGMutablePath()
        tip.addLines(between: [b, CGPoint(x: neck.x - uy * half, y: neck.y + ux * half),
                               CGPoint(x: neck.x + uy * half, y: neck.y - ux * half)])
        tip.closeSubpath()
        guard length > head else { return tip }
        let shaft = CGMutablePath()
        shaft.move(to: a)
        shaft.addLine(to: CGPoint(x: neck.x + ux, y: neck.y + uy))
        return shaft.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10).union(tip)
    }

    func contains(_ point: CGPoint) -> Bool {
        switch tool {
        case .text: bounds.insetBy(dx: -4, dy: -4).contains(point)
        case .pixelate: box.contains(point)
        case .arrow where path.contains(point): true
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

    func drawText(at origin: CGPoint) {
        (text as NSString).draw(with: CGRect(origin: origin, size: bounds.size), options: .usesLineFragmentOrigin,
                                attributes: attributes)
    }

    /// Рисует в готовую картинку. Контекст перевёрнут: ноль слева сверху, единицы — точки.
    func draw(in ctx: CGContext, mosaic: Mosaic) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        switch tool {
        case .move: break
        case .text: drawText(at: points[0])
        case .pixelate:
            guard let tile = mosaic.tile(block: Self.pixelBlock(width: width)) else { return }
            ctx.clip(to: box)
            ctx.interpolationQuality = .none
            ctx.translateBy(x: 0, y: tile.size.height)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(tile.image, in: CGRect(origin: .zero, size: tile.size))
        default:
            ctx.addPath(path)
            if isFilled {
                ctx.setFillColor(color.cgColor)
                ctx.fillPath()
            } else {
                if tool == .marker { ctx.setAlpha(Self.markerOpacity) }
                ctx.setStrokeColor(color.cgColor)
                ctx.setLineWidth(strokeWidth)
                ctx.setLineCap(.round)
                ctx.setLineJoin(lineJoin)
                ctx.strokePath()
            }
        }
    }
}

/// Список пометок с отменой и возвратом.
struct Sketch {
    private(set) var items: [Annotation] = []
    private var past: [[Annotation]] = []
    private var future: [[Annotation]] = []

    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    /// Изменение, которое можно отменить.
    mutating func edit(_ change: (inout [Annotation]) -> Void) {
        past.append(items)
        future = []
        change(&items)
    }

    /// Продолжение предыдущего изменения: перетаскивание, подбор толщины.
    mutating func adjust(_ change: (inout [Annotation]) -> Void) { change(&items) }

    mutating func undo() -> Bool {
        guard let last = past.popLast() else { return false }
        future.append(items)
        items = last
        return true
    }

    mutating func redo() -> Bool {
        guard let next = future.popLast() else { return false }
        past.append(items)
        items = next
        return true
    }
}
