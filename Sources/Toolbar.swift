import AppKit

/// Панели редактора: инструменты, действия и две выпадашки — цвет с толщиной и настройки.
final class Toolbar: NSObject {
    static let colors: [NSColor] = ([.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemBlue,
                                     .systemPurple, .black, .white] as [NSColor])
        .map { $0.usingColorSpace(.sRGB)! }
    private static let mainTools: [Tool] = [.arrow, .pen, .line, .rect, .ellipse, .text, .pixelate]
    private static let rareTools: [Tool] = [.move, .marker]
    static let scales = 0.8...2.0

    let tools: Bar
    let actions: Bar
    let palette: Bar
    let options: Bar
    var all: [Bar] { [tools, actions, palette, options] }
    /// Панели сменили размер, их пора расставить заново.
    var onResize: (() -> Void)?
    private unowned let canvas: Canvas
    private let toolButtons = Toolbar.mainTools.map { IconButton($0.symbol, $0.title, tag: $0.rawValue) }
    private let swatches = Toolbar.colors.map { Swatch(color: $0, side: 24) }
    private let current: Swatch
    private let more = IconButton("ellipsis", "Ещё")
    private let gear = IconButton("gearshape", "Настройки")
    private let retina = CheckRow("Масштабировать для Retina",
                                  tip: "Картинка получается того же размера, что на экране: пикселей по ширине и высоте вдвое меньше")
    private let undoButton = IconButton("arrow.uturn.backward", "Отменить (⌘Z)")
    private let width = SliderRow("Толщина", tip: "Толщина линии и размер текста (колесо мыши)", range: 1...20)
    private let size = SliderRow("Панели", tip: "Размер кнопок и панелей", range: Toolbar.scales)

    init(canvas: Canvas, verticalActions: Bool = true) {
        self.canvas = canvas
        current = Swatch(color: canvas.color, side: 28)
        current.toolTip = "Цвет и толщина"
        tools = Bar(toolButtons + [current, more, Divider(), undoButton, gear])

        let ocr = IconButton("text.viewfinder", "Распознать текст")
        let copy = IconButton("doc.on.doc", "Копировать (⌘C)")
        let save = IconButton("square.and.arrow.down", "Сохранить (⌘S)")
        let close = IconButton("xmark", "Закрыть (Esc)")
        actions = Bar([ocr, copy, save, close], vertical: verticalActions)

        let custom = IconButton("paintpalette", "Другой цвет")
        let row = NSStackView(views: swatches + [custom])
        row.spacing = 1
        palette = Bar([row, width], dropdown: true)
        options = Bar([size, retina], dropdown: true)
        super.init()

        hideDropdowns()
        toolButtons.forEach { wire($0, #selector(pickTool)) }
        wire(more, #selector(showMore))
        wire(gear, #selector(toggleOptions))
        wire(retina, #selector(changeRetina))
        wire(undoButton, #selector(undoTap))
        wire(ocr, #selector(ocrTap))
        wire(copy, #selector(copyTap))
        wire(save, #selector(saveTap))
        wire(close, #selector(closeTap))
        wire(custom, #selector(customColor))
        width.slider.target = self
        width.slider.action = #selector(changeWidth)
        size.slider.target = self
        size.slider.action = #selector(changeSize)
        current.onClick = { [weak self] in self.map { $0.toggle($0.palette) } }
        for (i, s) in swatches.enumerated() {
            s.onClick = { [weak self] in
                Settings.shared.colorIndex = i
                self?.canvas.setColor(Self.colors[i])
                self?.hideDropdowns()
            }
        }
        canvas.onMouseDown = { [weak self] in self?.hideDropdowns() }
        all.forEach { $0.resize(Settings.shared.panelScale) }
        showScale()
        refresh()
    }

    func add(to root: NSView) { all.forEach(root.addSubview) }

    func hide() { all.forEach { $0.isHidden = true } }

    func hideDropdowns() {
        palette.isHidden = true
        options.isHidden = true
        gear.isOn = false
    }

    func refresh() {
        for b in toolButtons { b.isOn = b.tag == canvas.tool.rawValue }
        // Редкий инструмент виден на кнопке «Ещё», пока он выбран.
        let rare = canvas.tool != .move && Self.rareTools.contains(canvas.tool)
        more.symbol = rare ? canvas.tool.symbol : "ellipsis"
        more.isOn = rare
        current.color = canvas.color
        for s in swatches { s.isOn = s.color == canvas.color }
        undoButton.isEnabled = canvas.canUndo
        retina.state = Settings.shared.downscaleRetina ? .on : .off
        width.show(canvas.lineWidth, "\(Int(canvas.lineWidth.rounded()))")
    }

    /// Кусок панели для настроек: помещается в окно даже при 200%.
    static func sample() -> Bar {
        let icons = [Tool.arrow, .rect, .text, .pixelate].map { IconButton($0.symbol, "") }
        icons[0].isOn = true
        return Bar(icons + [Swatch(color: colors[0], side: 28), IconButton("gearshape", "")])
    }

    // MARK: Размер

    /// Сама выпадашка меняется только в конце, иначе ползунок уезжал бы из-под мыши.
    func setScale(_ k: CGFloat, finished: Bool) {
        let old = Settings.shared.panelScale
        Settings.shared.panelScale = k
        let k = Settings.shared.panelScale, changed = k != old
        showScale()
        if changed { [tools, actions, palette].forEach { $0.resize(k) } }
        if finished { options.resize(k) }
        if changed || finished { onResize?() }
    }

    private func showScale() {
        let k = Settings.shared.panelScale
        size.show(k, "\(Int((k * 100).rounded()))%")
    }

    @objc private func changeSize() {
        setScale(size.slider.doubleValue, finished: NSApp.currentEvent?.type != .leftMouseDragged
            && NSApp.currentEvent?.type != .leftMouseDown)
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
        if NSApp.currentEvent?.type != .leftMouseDragged { placeDropdowns() }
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

    /// Открыта всегда только одна выпадашка.
    func toggle(_ dropdown: Bar) {
        let open = dropdown.isHidden
        hideDropdowns()
        guard open else { return }
        dropdown.isHidden = false
        gear.isOn = dropdown === options
        placeDropdowns()
    }

    private func placeDropdowns() {
        guard let root = tools.superview else { return }
        for (dropdown, button) in [(palette, current), (options, gear)] as [(Bar, NSView)] where !dropdown.isHidden {
            let anchor = button.convert(button.bounds, to: root), size = dropdown.frame.size
            let below = tools.frame.minY - 6 - size.height
            dropdown.setFrameOrigin(CGPoint(
                x: min(max(anchor.midX - size.width / 2, 8), root.bounds.width - size.width - 8),
                y: below >= 8 ? below : tools.frame.maxY + 6))
        }
    }

    @objc private func toggleOptions() { toggle(options) }

    @objc private func changeRetina() {
        Settings.shared.downscaleRetina = retina.state == .on
        canvas.updateLabel()
    }

    // MARK: Кнопки

    private func wire(_ b: NSButton, _ action: Selector) {
        b.target = self
        b.action = action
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
        hideDropdowns()
        moreMenu().popUp(positioning: nil, at: CGPoint(x: 0, y: more.isFlipped ? more.bounds.maxY + 6 : -6), in: more)
    }

    @objc private func menuTool(_ item: NSMenuItem) { canvas.setTool(Tool(rawValue: item.tag)!) }
    @objc private func changeWidth() { canvas.setLineWidth(width.slider.doubleValue) }
    @objc private func undoTap() { canvas.undo() }
    @objc private func redoTap() { canvas.redo() }
    @objc private func ocrTap() { canvas.onCommand?(.ocr) }
    @objc private func copyTap() { canvas.onCommand?(.copy) }
    @objc private func saveTap() { canvas.onCommand?(.save) }
    @objc private func saveAsTap() { canvas.onCommand?(.saveAs) }
    @objc private func closeTap() { canvas.onCommand?(.cancel) }

    @objc private func customColor() {
        hideDropdowns()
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
