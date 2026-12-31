import AppKit

/// Деталь панели, размер которой настраивает пользователь.
protocol Scalable: NSView {
    func resize(_ k: CGFloat)
}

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

/// Стороны вида, которые растут вместе с панелью.
struct ScalableSize {
    private let width: NSLayoutConstraint
    private let height: NSLayoutConstraint?
    private let base: CGSize

    init(_ view: NSView, _ w: CGFloat, _ h: CGFloat? = nil) {
        base = CGSize(width: w, height: h ?? 0)
        width = view.widthAnchor.constraint(equalToConstant: w)
        height = h.map { view.heightAnchor.constraint(equalToConstant: $0) }
        width.isActive = true
        height?.isActive = true
    }

    func resize(_ k: CGFloat) {
        width.constant = max(1, (base.width * k).rounded())
        height?.constant = (base.height * k).rounded()
    }
}

final class IconButton: NSButton, Scalable {
    private static let idle = NSColor(white: 0.12, alpha: 1)
    private var side: ScalableSize!
    private var k: CGFloat = 1

    var symbol: String { didSet { if symbol != oldValue { updateImage() } } }
    var isOn = false { didSet { paint() } }
    override var isEnabled: Bool { didSet { paint() } }
    private(set) var hover: Hover!

    init(_ symbol: String, _ tip: String, tag: Int = 0) {
        self.symbol = symbol
        super.init(frame: .zero)
        self.tag = tag
        title = ""
        imagePosition = .imageOnly
        isBordered = false
        toolTip = tip
        refusesFirstResponder = true
        wantsLayer = true
        contentTintColor = Self.idle
        side = ScalableSize(self, 28, 28)
        hover = Hover(self) { [weak self] in self?.paint() }
        updateImage()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func paint() {
        contentTintColor = isOn ? .controlAccentColor : Self.idle
        let shade = isEnabled ? hover?.shade ?? 0 : 0
        layer?.backgroundColor = isOn ? NSColor.controlAccentColor.withAlphaComponent(0.15 + shade).cgColor
            : NSColor(white: 0, alpha: shade).cgColor
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func viewDidHide() { super.viewDidHide(); hover.sync() }

    // Возвращается, когда кнопку отпустили или закрылось её меню.
    override func mouseDown(with event: NSEvent) {
        hover.isDown = true
        super.mouseDown(with: event)
        hover.isDown = false
        hover.sync()
    }

    // Иначе высота кнопки зависит от формы значка.
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

    func resize(_ k: CGFloat) {
        self.k = k
        side.resize(k)
        layer?.cornerRadius = 5 * k
        updateImage()
    }

    private func updateImage() {
        if symbol == Tool.pixelate.symbol {
            image = Self.mosaic(side: (18 * k).rounded())
        } else {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: toolTip)?
                .withSymbolConfiguration(.init(pointSize: 15 * k, weight: .bold))
        }
    }

    /// Мозаика из клеток разной плотности, как замыленная картинка. В SF Symbols похожего значка нет.
    private static func mosaic(side: CGFloat) -> NSImage {
        let cells: [[CGFloat]] = [[1, 0.35, 0.75, 0.15], [0.25, 0.85, 0.4, 1], [0.7, 0.15, 1, 0.45], [0.35, 1, 0.25, 0.8]]
        let cell = ((side - 2) / 4 * 2).rounded() / 2, inset = (side - cell * 4) / 2
        let image = NSImage(size: CGSize(width: side, height: side), flipped: false) { rect in
            NSBezierPath(roundedRect: rect.insetBy(dx: inset, dy: inset), xRadius: side / 6, yRadius: side / 6).addClip()
            for (y, row) in cells.enumerated() {
                for (x, alpha) in row.enumerated() {
                    NSColor(white: 0, alpha: alpha).setFill()
                    CGRect(x: inset + CGFloat(x) * cell, y: inset + CGFloat(y) * cell, width: cell, height: cell).fill()
                }
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = Tool.pixelate.title
        return image
    }
}

final class Swatch: NSView, Scalable {
    private var side: ScalableSize!
    private var k: CGFloat = 1
    var color: NSColor { didSet { if color != oldValue { needsDisplay = true } } }
    var onClick: (() -> Void)?
    var isOn = false { didSet { if isOn != oldValue { needsDisplay = true } } }
    private(set) var hover: Hover!

    init(color: NSColor, side length: CGFloat) {
        self.color = color
        super.init(frame: .zero)
        side = ScalableSize(self, length, length)
        hover = Hover(self) { [weak self] in self?.needsDisplay = true }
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
        onClick?()
    }
    override func mouseUp(with event: NSEvent) {
        hover.isDown = false
        hover.sync()
    }
    override func viewDidHide() {
        super.viewDidHide()
        hover.isDown = false
        hover.sync()
    }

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

final class Divider: NSView, Scalable {
    private var size: ScalableSize!

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0, alpha: 0.15).cgColor
        size = ScalableSize(self, 1, 18)
    }

    required init?(coder: NSCoder) { fatalError() }

    func resize(_ k: CGFloat) { size.resize(k) }
}

/// Строка выпадашки: подпись, ползунок и значение.
final class SliderRow: NSStackView, Scalable {
    private let name: NSTextField
    private let number = NSTextField(labelWithString: "")
    private var sizes: [ScalableSize] = []
    let slider: NSSlider

    init(_ title: String, tip: String, range: ClosedRange<Double>) {
        name = NSTextField(labelWithString: title)
        slider = NSSlider(value: range.lowerBound, minValue: range.lowerBound, maxValue: range.upperBound, target: nil, action: nil)
        super.init(frame: .zero)
        slider.toolTip = tip
        number.alignment = .right
        [name, slider, number].forEach(addArrangedSubview)
        sizes = [ScalableSize(name, 60), ScalableSize(slider, 112), ScalableSize(number, 40)]
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ value: Double, _ text: String) {
        slider.doubleValue = value
        number.stringValue = text
    }

    func resize(_ k: CGFloat) {
        sizes.forEach { $0.resize(k) }
        spacing = (4 * k).rounded()
        slider.controlSize = k < 1.4 ? .small : .regular
        name.font = .systemFont(ofSize: 12 * k, weight: .medium)
        number.font = .monospacedDigitSystemFont(ofSize: 12 * k, weight: .bold)
    }
}

/// Строка выпадашки с галочкой.
final class CheckRow: NSButton, Scalable {
    private(set) var hover: Hover!
    private let glow = CALayer()

    init(_ title: String, tip: String) {
        super.init(frame: .zero)
        setButtonType(.switch)
        self.title = title
        toolTip = tip
        refusesFirstResponder = true
        wantsLayer = true
        layer?.addSublayer(glow)
        hover = Hover(self) { [weak self] in
            guard let self else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            glow.frame = bounds.insetBy(dx: -5, dy: -3)
            glow.backgroundColor = NSColor(white: 0, alpha: hover.shade).cgColor
            CATransaction.commit()
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func viewDidHide() { super.viewDidHide(); hover.sync() }
    override func mouseDown(with event: NSEvent) {
        hover.isDown = true
        super.mouseDown(with: event)
        hover.isDown = false
        hover.sync()
    }

    func resize(_ k: CGFloat) {
        glow.cornerRadius = 5 * k
        controlSize = k < 1.4 ? .regular : .large
        font = .systemFont(ofSize: 12 * k, weight: .medium)
    }
}
