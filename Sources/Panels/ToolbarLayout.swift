import CoreGraphics

/// Где стоят панели редактора вокруг выбранной области. Координаты от левого верхнего угла экрана.
struct ToolbarLayout {
    let tools: CGRect
    let actions: CGRect

    /// `label` — плашка размера, её панели тоже не закрывают.
    init(selection s: CGRect, tools t: CGSize, actions a: CGSize, label: CGRect, screen: CGSize) {
        let gap: CGFloat = 8
        let safe = CGRect(origin: .zero, size: screen).insetBy(dx: gap, dy: gap)
        // Снизу, иначе сверху, иначе внутри у нижнего края.
        let x = min(max(s.maxX - t.width, safe.minX), safe.maxX - t.width)
        var y = s.maxY + gap
        if y + t.height > safe.maxY { y = min(s.minY, label.isNull ? s.minY : label.minY) - gap - t.height }
        if y < safe.minY { y = min(s.maxY, screen.height) - gap - t.height }
        let bar = CGRect(origin: CGPoint(x: x, y: y), size: t)
        // Справа, иначе слева, иначе внутри у правого края, но никогда не поверх инструментов.
        let top = min(max(s.maxY - a.height, safe.minY), safe.maxY - a.height)
        let right = min(max(s.maxX - gap - a.width, safe.minX), safe.maxX - a.width)
        let aligned = min(max(s.minY, safe.minY), safe.maxY - a.height)
        let inside = CGRect(origin: CGPoint(x: right, y: top), size: a)
        let places = [
            CGPoint(x: s.maxX + gap, y: top), CGPoint(x: s.maxX + gap, y: aligned),
            CGPoint(x: s.minX - gap - a.width, y: top), inside.origin,
            CGPoint(x: right, y: bar.minY - gap - a.height), CGPoint(x: right, y: bar.maxY + gap),
            CGPoint(x: max(bar.maxX, label.maxX) + gap, y: aligned),
            CGPoint(x: min(bar.minX, label.minX) - gap - a.width, y: aligned),
        ].map { CGRect(origin: $0, size: a) }.filter { safe.contains($0) && !$0.intersects(bar) }
        tools = bar
        actions = places.first { !$0.intersects(label) } ?? places.first ?? inside
    }
}
