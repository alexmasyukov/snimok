import AppKit

/// Контур под курсором: показывает, какой толщины будет линия, а при её смене ещё и цифру.
/// Отдельный вид, чтобы при движении мыши не перерисовывать весь экран.
final class Brush: NSView {
    private var annotation = Annotation(tool: .pen, color: .red, width: 4, points: [.zero])
    private var shown: (tool: Tool, color: NSColor, width: CGFloat)?
    private(set) var showsNumber = false
    private var hideNumber: DispatchWorkItem?

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private var mark: CGSize {
        let w = annotation.width
        switch annotation.tool {
        case .text: return CGSize(width: 3, height: Annotation.font(width: w).pointSize * 1.2)
        case .pixelate: return CGSize(width: Annotation.pixelBlock(width: w), height: Annotation.pixelBlock(width: w))
        default: return CGSize(width: annotation.strokeWidth, height: annotation.strokeWidth)
        }
    }

    func show(tool: Tool, color: NSColor, width: CGFloat, at p: CGPoint) {
        annotation = Annotation(tool: tool, color: color, width: width, points: [.zero])
        // Запас справа — под цифру.
        let half = max(mark.width, mark.height) / 2 + 4
        let place = CGRect(x: p.x - half, y: p.y - half, width: half * 2 + 50, height: max(half * 2, half + 34))
        // Пока вид тот же, двигается готовая картинка без перерисовки.
        if place.size != frame.size || tool != shown?.tool || color != shown?.color || width != shown?.width {
            needsDisplay = true
        }
        shown = (tool, color, width)
        frame = place
        isHidden = false
    }

    func flashNumber() {
        showsNumber = true
        needsDisplay = true
        hideNumber?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.showsNumber = false
            self?.needsDisplay = true
        }
        hideNumber = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    override func draw(_ dirtyRect: NSRect) {
        let size = mark
        let half = max(size.width, size.height) / 2 + 4
        let r = CGRect(x: half - size.width / 2, y: half - size.height / 2, width: size.width, height: size.height)
        let square = annotation.tool == .text || annotation.tool == .pixelate
        func shape(_ grow: CGFloat) -> NSBezierPath {
            let g = r.insetBy(dx: -grow, dy: -grow)
            return square ? NSBezierPath(rect: g) : NSBezierPath(ovalIn: g)
        }
        if annotation.tool != .pixelate {
            annotation.color.withAlphaComponent(annotation.tool == .marker ? 0.4 : 0.6).setFill()
            shape(0).fill()
        }
        // Двойной контур виден на любом фоне.
        for (grow, color) in [(0.5, NSColor.black), (1.5, .white)] as [(CGFloat, NSColor)] {
            color.setStroke()
            let path = shape(grow)
            path.lineWidth = 1
            path.stroke()
        }
        guard showsNumber else { return }
        let text = "\(Int(annotation.width.rounded()))" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .bold), .foregroundColor: NSColor.white]
        let t = text.size(withAttributes: attrs)
        let pill = CGRect(x: half + size.width / 2 + 8, y: half + 8, width: t.width + 12, height: t.height + 4)
        NSColor(white: 0, alpha: 0.8).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 5, yRadius: 5).fill()
        text.draw(at: CGPoint(x: pill.minX + 6, y: pill.minY + 2), withAttributes: attrs)
    }
}
