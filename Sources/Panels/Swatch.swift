import AppKit

/// Кружок цвета.
final class Swatch: NSView, Scalable {
    private let onClick: () -> Void
    private let length: CGFloat
    private lazy var side = ScalableSize(self, length, length)
    private var k: CGFloat = 1
    var color: NSColor { didSet { if color != oldValue { needsDisplay = true } } }
    var isOn = false { didSet { if isOn != oldValue { needsDisplay = true } } }
    private(set) lazy var hover = Hover(self) { [weak self] in self?.needsDisplay = true }

    init(color: NSColor, side length: CGFloat, onClick: @escaping () -> Void = {}) {
        self.color = color
        self.onClick = onClick
        self.length = length
        super.init(frame: .zero)
        _ = hover // зона слежения нужна сразу
        resize(1)
    }

    required init?(coder: NSCoder) { fatalError() }

    func resize(_ k: CGFloat) {
        self.k = k
        side.resize(k)
        needsDisplay = true
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        hover.isDown = true
        onClick()
    }
    override func mouseUp(with event: NSEvent) { hover.sync() }
    override func viewDidHide() { super.viewDidHide(); hover.sync() }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0, alpha: hover.shade).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 5 * k, yRadius: 5 * k).fill()
        let inset = (bounds.width - 15 * k) / 2
        let dot = NSBezierPath(ovalIn: bounds.insetBy(dx: inset, dy: inset))
        color.setFill()
        dot.fill()
        NSColor(white: 0, alpha: 0.3).setStroke()
        dot.lineWidth = 1
        dot.stroke()
        if isOn {
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 2 * k, dy: 2 * k))
            NSColor.controlAccentColor.setStroke()
            ring.lineWidth = 2 * k
            ring.stroke()
        }
    }
}
