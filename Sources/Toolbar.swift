import AppKit

/// Светлая плашка с кнопками.
final class Bar: NSView {
    init(_ views: [NSView], vertical: Bool = false) {
        super.init(frame: .zero)
        appearance = NSAppearance(named: .aqua)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.98, alpha: 1).cgColor
        layer?.cornerRadius = 8
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor(white: 0, alpha: 0.2).cgColor
        shadow = {
            let s = NSShadow()
            s.shadowColor = NSColor(white: 0, alpha: 0.3)
            s.shadowBlurRadius = 6
            s.shadowOffset = CGSize(width: 0, height: -1)
            return s
        }()
        let stack = NSStackView(views: views)
        stack.orientation = vertical ? .vertical : .horizontal
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 3, left: 3, bottom: 3, right: 3)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        setFrameSize(fittingSize)
    }

    required init?(coder: NSCoder) { fatalError() }

    // Клик по плашке мимо кнопки не должен начинать новую область под ней.
    override func mouseDown(with event: NSEvent) {}
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Панели редактора: инструменты, действия и выпадашка с цветом и толщиной.
final class Toolbar: NSObject {
    static let colors: [NSColor] = ([.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemBlue,
                                     .systemPurple, .black, .white] as [NSColor])
        .map { $0.usingColorSpace(.sRGB)! }
    private static let mainTools: [Tool] = [.arrow, .pen, .line, .rect, .ellipse, .text, .pixelate]
    private static let rareTools: [Tool] = [.move, .marker]
    private static let idle = NSColor(white: 0.12, alpha: 1)

    let tools: Bar
    let actions: Bar
    let palette: Bar
    private unowned let canvas: Canvas
    private var toolButtons: [NSButton] = []
    private var swatches: [Swatch] = []
    private let current: Swatch
    private let more = Toolbar.button("ellipsis", "Ещё")
    private var moreSymbol = "ellipsis"
    private let number = NSTextField(labelWithString: "4")
    private let undoButton = Toolbar.button("arrow.uturn.backward", "Отменить (⌘Z)")
    private let slider = NSSlider(value: 4, minValue: 1, maxValue: 20, target: nil, action: nil)

    init(canvas: Canvas, verticalActions: Bool = true) {
        self.canvas = canvas
        toolButtons = Self.mainTools.map {
            let b = Self.button($0.symbol, $0.title)
            b.tag = $0.rawValue
            if $0 == .pixelate { b.image = Self.mosaic }
            return b
        }
        current = Swatch(color: canvas.color, side: 28)
        current.toolTip = "Цвет и толщина"
        tools = Bar(toolButtons + [current, more, Self.divider(), undoButton])

        let ocr = Self.button("text.viewfinder", "Распознать текст")
        let copy = Self.button("doc.on.doc", "Копировать (⌘C)")
        let save = Self.button("square.and.arrow.down", "Сохранить (⌘S)")
        let close = Self.button("xmark", "Закрыть (Esc)")
        actions = Bar([ocr, copy, save, close], vertical: verticalActions)

        swatches = Self.colors.map { Swatch(color: $0, side: 24) }
        let custom = Self.button("paintpalette", "Другой цвет")
        let row = NSStackView(views: swatches + [custom])
        row.spacing = 1
        slider.controlSize = .small
        slider.toolTip = "Толщина линии и размер текста (колесо мыши)"
        slider.widthAnchor.constraint(equalToConstant: 190).isActive = true
        number.font = .monospacedDigitSystemFont(ofSize: 12, weight: .bold)
        number.alignment = .right
        number.widthAnchor.constraint(equalToConstant: 20).isActive = true
        let widthRow = NSStackView(views: [slider, number])
        widthRow.spacing = 6
        palette = Bar([row, widthRow], vertical: true)
        super.init()

        palette.isHidden = true
        toolButtons.forEach { wire($0, #selector(pickTool)) }
        wire(more, #selector(showMore))
        wire(undoButton, #selector(undoTap))
        wire(ocr, #selector(ocrTap))
        wire(copy, #selector(copyTap))
        wire(save, #selector(saveTap))
        wire(close, #selector(closeTap))
        wire(custom, #selector(customColor))
        slider.target = self
        slider.action = #selector(changeWidth)
        current.onClick = { [weak self] in self?.togglePalette() }
        for (i, s) in swatches.enumerated() {
            s.onClick = { [weak self] in
                Settings.shared.colorIndex = i
                self?.canvas.setColor(Self.colors[i])
                self?.palette.isHidden = true
            }
        }
        canvas.onMouseDown = { [weak self] in self?.palette.isHidden = true }
        refresh()
    }

    func add(to root: NSView) { [tools, actions, palette].forEach(root.addSubview) }

    func hide() { [tools, actions, palette].forEach { $0.isHidden = true } }

    func refresh() {
        for b in toolButtons { mark(b, on: b.tag == canvas.tool.rawValue) }
        // Редкий инструмент виден на кнопке «Ещё», пока он выбран.
        let rare = canvas.tool != .move && Self.rareTools.contains(canvas.tool)
        let symbol = rare ? canvas.tool.symbol : "ellipsis"
        if symbol != moreSymbol {
            moreSymbol = symbol
            more.image = Self.image(symbol, "Ещё")
        }
        mark(more, on: rare)
        current.color = canvas.color
        for s in swatches { s.isOn = s.color == canvas.color }
        undoButton.isEnabled = canvas.canUndo
        slider.doubleValue = canvas.lineWidth
        number.stringValue = "\(Int(canvas.lineWidth.rounded()))"
    }

    private func mark(_ b: NSButton, on: Bool) {
        b.contentTintColor = on ? .controlAccentColor : Self.idle
        b.layer?.backgroundColor = on ? NSColor.controlAccentColor.withAlphaComponent(0.15).cgColor : nil
    }

    // MARK: Расположение

    /// Ставит панели вокруг области. Корневой вид не перевёрнут, расчёт идёт сверху вниз.
    func place(around selection: CGRect, in screen: CGSize) {
        let label = canvas.labelFrame ?? .null
        tools.isHidden = false
        actions.isHidden = false
        let f = Self.frames(selection: selection, tools: tools.frame.size, actions: actions.frame.size,
                            label: label, screen: screen)
        tools.setFrameOrigin(CGPoint(x: f.tools.minX, y: screen.height - f.tools.maxY))
        actions.setFrameOrigin(CGPoint(x: f.actions.minX, y: screen.height - f.actions.maxY))
        if !palette.isHidden { placePalette() }
    }

    static func frames(selection s: CGRect, tools t: CGSize, actions a: CGSize, label: CGRect,
                       screen: CGSize) -> (tools: CGRect, actions: CGRect) {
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
        let options = [
            CGPoint(x: s.maxX + gap, y: top), CGPoint(x: s.maxX + gap, y: aligned),
            CGPoint(x: s.minX - gap - a.width, y: top), CGPoint(x: right, y: top),
            CGPoint(x: right, y: bar.minY - gap - a.height), CGPoint(x: right, y: bar.maxY + gap),
            CGPoint(x: max(bar.maxX, label.maxX) + gap, y: aligned),
            CGPoint(x: min(bar.minX, label.minX) - gap - a.width, y: aligned),
        ].map { CGRect(origin: $0, size: a) }
        return (bar, options.first { safe.contains($0) && !$0.intersects(bar) && !$0.intersects(label) }
            ?? options.first { safe.contains($0) && !$0.intersects(bar) } ?? options[3])
    }

    private func togglePalette() {
        palette.isHidden.toggle()
        if !palette.isHidden { placePalette() }
    }

    private func placePalette() {
        guard let root = tools.superview else { return }
        let anchor = current.convert(current.bounds, to: root)
        let size = palette.frame.size
        let below = tools.frame.minY - 6 - size.height
        palette.setFrameOrigin(CGPoint(
            x: min(max(anchor.midX - size.width / 2, 8), root.bounds.width - size.width - 8),
            y: below >= 8 ? below : tools.frame.maxY + 6))
    }

    // MARK: Кнопки

    private func wire(_ b: NSButton, _ action: Selector) {
        b.target = self
        b.action = action
    }

    private static func image(_ symbol: String, _ tip: String) -> NSImage {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip) ?? NSImage()
        return image.withSymbolConfiguration(.init(pointSize: 15, weight: .bold)) ?? image
    }

    /// Мозаика из клеток разной плотности, как замыленная картинка. В SF Symbols похожего значка нет.
    private static let mosaic: NSImage = {
        let cells: [[CGFloat]] = [[1, 0.35, 0.75, 0.15], [0.25, 0.85, 0.4, 1], [0.7, 0.15, 1, 0.45], [0.35, 1, 0.25, 0.8]]
        let image = NSImage(size: CGSize(width: 18, height: 18), flipped: false) { rect in
            NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3).addClip()
            for (y, row) in cells.enumerated() {
                for (x, alpha) in row.enumerated() {
                    NSColor(white: 0, alpha: alpha).setFill()
                    CGRect(x: 1 + x * 4, y: 1 + y * 4, width: 4, height: 4).fill()
                }
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = Tool.pixelate.title
        return image
    }()

    private static func button(_ symbol: String, _ tip: String) -> NSButton {
        let b = NSButton(image: image(symbol, tip), target: nil, action: nil)
        b.isBordered = false
        b.toolTip = tip
        b.refusesFirstResponder = true
        b.wantsLayer = true
        b.layer?.cornerRadius = 5
        b.contentTintColor = idle
        b.widthAnchor.constraint(equalToConstant: 28).isActive = true
        b.heightAnchor.constraint(equalToConstant: 28).isActive = true
        return b
    }

    private static func divider() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor(white: 0, alpha: 0.15).cgColor
        v.widthAnchor.constraint(equalToConstant: 1).isActive = true
        v.heightAnchor.constraint(equalToConstant: 18).isActive = true
        return v
    }

    /// Повторный клик по выбранному инструменту возвращает к перемещению.
    @objc private func pickTool(_ b: NSButton) {
        let tool = Tool(rawValue: b.tag)!
        canvas.setTool(canvas.tool == tool ? .move : tool)
    }

    func moreMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for tool in Self.rareTools {
            let item = NSMenuItem(title: tool.title, action: #selector(menuTool), keyEquivalent: "")
            item.tag = tool.rawValue
            item.image = NSImage(systemSymbolName: tool.symbol, accessibilityDescription: nil)
            item.state = canvas.tool == tool ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let redo = NSMenuItem(title: "Вернуть отменённое (⇧⌘Z)", action: #selector(redoTap), keyEquivalent: "")
        redo.isEnabled = canvas.canRedo
        menu.addItem(redo)
        menu.addItem(NSMenuItem(title: "Сохранить как… (⇧⌘S)", action: #selector(saveAsTap), keyEquivalent: ""))
        menu.items.forEach { $0.target = self }
        return menu
    }

    @objc private func showMore() {
        palette.isHidden = true
        moreMenu().popUp(positioning: nil, at: CGPoint(x: 0, y: more.isFlipped ? more.bounds.maxY + 6 : -6), in: more)
    }

    @objc private func menuTool(_ item: NSMenuItem) { canvas.setTool(Tool(rawValue: item.tag)!) }
    @objc private func changeWidth() { canvas.setLineWidth(slider.doubleValue) }
    @objc private func undoTap() { canvas.undo() }
    @objc private func redoTap() { canvas.redo() }
    @objc private func ocrTap() { canvas.onCommand?(.ocr) }
    @objc private func copyTap() { canvas.onCommand?(.copy) }
    @objc private func saveTap() { canvas.onCommand?(.save) }
    @objc private func saveAsTap() { canvas.onCommand?(.saveAs) }
    @objc private func closeTap() { canvas.onCommand?(.cancel) }

    @objc private func customColor() {
        palette.isHidden = true
        let panel = NSColorPanel.shared
        panel.hidesOnDeactivate = false
        panel.showsAlpha = false
        panel.level = NSWindow.Level(rawValue: (tools.window?.level.rawValue ?? 0) + 1)
        panel.color = canvas.color
        panel.setTarget(self)
        panel.setAction(#selector(customColorChanged))
        panel.orderFront(nil)
    }

    @objc private func customColorChanged(_ panel: NSColorPanel) { canvas.setColor(panel.color) }

    static func closeColorPanel() {
        guard NSColorPanel.sharedColorPanelExists else { return }
        NSColorPanel.shared.setTarget(nil)
        NSColorPanel.shared.orderOut(nil)
    }
}

private final class Swatch: NSView {
    var color: NSColor { didSet { if color != oldValue { needsDisplay = true } } }
    var onClick: (() -> Void)?
    var isOn = false { didSet { if isOn != oldValue { needsDisplay = true } } }

    init(color: NSColor, side: CGFloat) {
        self.color = color
        super.init(frame: .zero)
        widthAnchor.constraint(equalToConstant: side).isActive = true
        heightAnchor.constraint(equalToConstant: side).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick?() }

    override func draw(_ dirtyRect: NSRect) {
        let inset = (bounds.width - 15) / 2
        let dot = NSBezierPath(ovalIn: bounds.insetBy(dx: inset, dy: inset))
        color.setFill()
        dot.fill()
        NSColor(white: 0, alpha: 0.3).setStroke()
        dot.lineWidth = 1
        dot.stroke()
        if isOn {
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 2, dy: 2))
            NSColor.controlAccentColor.setStroke()
            ring.lineWidth = 2
            ring.stroke()
        }
    }
}
