import CoreGraphics

/// Геометрия выбранной области: ручки, растягивание, сдвиг. Без состояния и без AppKit.
enum Selection {
    /// Какие стороны тянет ручка: 0 — левая или верхняя, 1 — правая или нижняя, 0.5 — никакая.
    typealias Handle = CGPoint

    static let handles: [Handle] = [0, 0.5, 1].flatMap { x in [0, 0.5, 1].map { CGPoint(x: x, y: $0) } }
        .filter { $0 != CGPoint(x: 0.5, y: 0.5) }

    static func position(of h: Handle, in r: CGRect) -> CGPoint {
        CGPoint(x: r.minX + r.width * h.x, y: r.minY + r.height * h.y)
    }

    static func handle(at p: CGPoint, in r: CGRect) -> Handle? {
        handles.first {
            let q = position(of: $0, in: r)
            return abs(q.x - p.x) < 8 && abs(q.y - p.y) < 8
        }
    }

    static func rect(from a: CGPoint, to b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    static func resize(_ r: CGRect, by h: Handle, to p: CGPoint) -> CGRect {
        var x0 = r.minX, x1 = r.maxX, y0 = r.minY, y1 = r.maxY
        if h.x == 0 { x0 = p.x } else if h.x == 1 { x1 = p.x }
        if h.y == 0 { y0 = p.y } else if h.y == 1 { y1 = p.y }
        return CGRect(x: min(x0, x1), y: min(y0, y1), width: max(abs(x1 - x0), 4), height: max(abs(y1 - y0), 4))
    }

    static func move(_ r: CGRect, by d: CGPoint, inside size: CGSize) -> CGRect {
        CGRect(x: min(max(r.minX + d.x, 0), size.width - r.width),
               y: min(max(r.minY + d.y, 0), size.height - r.height), width: r.width, height: r.height)
    }

    /// Рамка между ручками, за которую область таскают.
    static func isBorder(_ p: CGPoint, of r: CGRect) -> Bool {
        let inner = min(4, min(r.width, r.height) / 6)
        return r.insetBy(dx: -6, dy: -6).contains(p) && !r.insetBy(dx: inner, dy: inner).contains(p)
    }

    /// Shift: ровный квадрат или круг, линия под углом, кратным 45°.
    static func constrain(_ p: CGPoint, from a: CGPoint, line: Bool) -> CGPoint {
        let dx = p.x - a.x, dy = p.y - a.y
        if line {
            let step = CGFloat.pi / 4
            let angle = (atan2(dy, dx) / step).rounded() * step
            let length = hypot(dx, dy)
            return CGPoint(x: a.x + cos(angle) * length, y: a.y + sin(angle) * length)
        }
        let side = max(abs(dx), abs(dy))
        return CGPoint(x: a.x + (dx < 0 ? -side : side), y: a.y + (dy < 0 ? -side : side))
    }
}
