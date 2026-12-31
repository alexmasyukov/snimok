import AppKit

/// Кнопка панели со значком.
final class IconButton: NSButton, Scalable {
    private static let idle = NSColor(white: 0.12, alpha: 1)
    private let onClick: () -> Void
    private var side: ScalableSize!
    private var k: CGFloat = 1

    var symbol: String { didSet { if symbol != oldValue { updateImage() } } }
    var isOn = false { didSet { paint() } }
    override var isEnabled: Bool { didSet { paint() } }
    private(set) var hover: Hover!

    init(_ symbol: String, _ tip: String, onClick: @escaping () -> Void = {}) {
        self.symbol = symbol
        self.onClick = onClick
        super.init(frame: .zero)
        target = self
        action = #selector(click)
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

    convenience init(_ tool: Tool, onClick: @escaping () -> Void = {}) {
        self.init(tool.symbol, tool.title, onClick: onClick)
    }

    @objc private func click() { onClick() }

    private func paint() {
        contentTintColor = isOn ? .controlAccentColor : Self.idle
        let shade = isEnabled ? hover?.shade ?? 0 : 0
        layer?.backgroundColor = isOn ? NSColor.controlAccentColor.withAlphaComponent(0.15 + shade).cgColor
            : NSColor(white: 0, alpha: shade).cgColor
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func viewDidHide() { super.viewDidHide(); hover.sync() }
    override func mouseDown(with event: NSEvent) { hover.press { super.mouseDown(with: event) } }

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
