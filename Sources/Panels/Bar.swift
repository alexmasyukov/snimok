import AppKit

/// Светлая плашка с кнопками.
final class Bar: NSView, Scalable {
    private let stack: NSStackView
    private let isDropdown: Bool

    /// `dropdown` — выпадашка: строки прижаты влево, поля просторнее.
    init(_ views: [NSView], vertical: Bool = false, dropdown: Bool = false) {
        isDropdown = dropdown
        stack = NSStackView(views: views)
        super.init(frame: .zero)
        appearance = NSAppearance(named: .aqua)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.98, alpha: 1).cgColor
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor(white: 0, alpha: 0.2).cgColor
        shadow = {
            let s = NSShadow()
            s.shadowColor = NSColor(white: 0, alpha: 0.3)
            s.shadowBlurRadius = 6
            s.shadowOffset = CGSize(width: 0, height: -1)
            return s
        }()
        stack.orientation = vertical || dropdown ? .vertical : .horizontal
        if dropdown { stack.alignment = .leading }
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func resize(_ k: CGFloat) {
        func apply(_ views: [NSView]) {
            for v in views {
                (v as? Scalable)?.resize(k)
                if let inner = v as? NSStackView { apply(inner.arrangedSubviews) }
            }
        }
        apply(stack.arrangedSubviews)
        let pad = ((isDropdown ? 10 : 3) * k).rounded()
        stack.spacing = ((isDropdown ? 8 : 2) * k).rounded()
        stack.edgeInsets = NSEdgeInsets(top: pad, left: pad, bottom: pad, right: pad)
        layer?.cornerRadius = 8 * k
        // Правое поле NSStackView не гарантирует, поэтому ширину выпадашки считаем по самой длинной строке.
        let row = isDropdown ? (stack.arrangedSubviews.map(\.fittingSize.width).max() ?? 0) + pad * 2 : 0
        setFrameSize(CGSize(width: max(fittingSize.width, ceil(row)), height: fittingSize.height))
        layoutSubtreeIfNeeded()
    }

    // Клик по плашке мимо кнопки не должен начинать новую область под ней.
    override func mouseDown(with event: NSEvent) {}
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
