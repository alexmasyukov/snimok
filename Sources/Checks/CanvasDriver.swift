import AppKit

/// Водит мышью и жмёт клавиши на холсте вместо человека. Координаты от левого верхнего угла холста.
@MainActor
struct CanvasDriver {
    typealias Point = (CGFloat, CGFloat)

    let canvas: Canvas
    let window: NSWindow

    func event(_ type: NSEvent.EventType, _ p: Point, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        .mouse(type, at: CGPoint(x: p.0, y: canvas.bounds.height - p.1), in: window, flags)
    }

    func press(_ p: Point, _ flags: NSEvent.ModifierFlags = []) { canvas.mouseDown(with: event(.leftMouseDown, p, flags)) }
    func pull(_ p: Point, _ flags: NSEvent.ModifierFlags = []) { canvas.mouseDragged(with: event(.leftMouseDragged, p, flags)) }
    func release(_ p: Point, _ flags: NSEvent.ModifierFlags = []) { canvas.mouseUp(with: event(.leftMouseUp, p, flags)) }
    func move(_ p: Point) { canvas.mouseMoved(with: event(.mouseMoved, p)) }

    func drag(_ points: [Point], _ flags: NSEvent.ModifierFlags = []) {
        press(points[0], flags)
        for p in points.dropFirst() { pull(p, flags) }
        release(points[points.count - 1], flags)
    }

    func click(_ p: Point) { drag([p]) }

    func key(_ code: Int, _ flags: NSEvent.ModifierFlags = []) {
        // Буква намеренно русская: сочетания должны работать в любой раскладке.
        let e = NSEvent.key(code, "ы", in: window, flags)
        if !canvas.performKeyEquivalent(with: e) { canvas.keyDown(with: e) }
    }

    /// Вводит надпись в точке, как с клавиатуры.
    func type(_ text: String, at p: Point) {
        click(p)
        canvas.editor?.insertText(text, replacementRange: NSRange(location: 0, length: 0))
    }
}
