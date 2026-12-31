import AppKit

/// Тёмная плашка с текстом: размер области и подсказка.
final class Pill: NSView {
    private let attributes: [NSAttributedString.Key: Any]
    private let pad: CGFloat
    private let grip: CGFloat

    var text = "" {
        didSet {
            guard text != oldValue else { return }
            let t = (text as NSString).size(withAttributes: attributes)
            setFrameSize(CGSize(width: ceil(t.width + pad * 2 + grip), height: ceil(t.height + pad)))
            needsDisplay = true
        }
    }

    /// `grip` — точки слева, как у ручки: за плашку можно тащить.
    init(size: CGFloat, grip: Bool = false) {
        attributes = [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium), .foregroundColor: NSColor.white]
        pad = (size * 0.6).rounded()
        self.grip = grip ? 12 : 0
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0, alpha: 0.75).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        (text as NSString).draw(at: CGPoint(x: pad + grip, y: pad / 2), withAttributes: attributes)
        guard grip > 0 else { return }
        NSColor(white: 1, alpha: 0.8).setFill()
        for col in 0..<2 {
            for row in 0..<3 {
                NSBezierPath(ovalIn: CGRect(x: 7 + CGFloat(col) * 5, y: bounds.midY - 6 + CGFloat(row) * 5,
                                            width: 2.5, height: 2.5)).fill()
            }
        }
    }
}
