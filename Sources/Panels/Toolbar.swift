import AppKit

/// Панели редактора: инструменты, действия и две выпадашки — цвет с толщиной и настройки.
@MainActor
final class Toolbar: NSObject {
    private static let mainTools: [Tool] = [.arrow, .pen, .line, .rect, .ellipse, .text, .pixelate]
    private static let rareTools: [Tool] = [.move, .marker]

    private(set) var tools: Bar!
    private(set) var actions: Bar!
    private(set) var palette: Bar!
    private(set) var options: Bar!
    var all: [Bar] { [tools, actions, palette, options] }
    /// Панели сменили размер, их пора расставить заново.
    var onResize: (() -> Void)?

    private unowned let canvas: Canvas
    private var toolButtons: [(tool: Tool, button: IconButton)] = []
    private var swatches: [Swatch] = []
    private var current: Swatch!
    private var more: IconButton!
    private var gear: IconButton!
    private var undo: IconButton!
    private var retina: CheckRow!
    private var width: SliderRow!
    private var size: SliderRow!

    init(canvas: Canvas, verticalActions: Bool = true) {
        self.canvas = canvas
        super.init()
        tools = makeTools()
        actions = makeActions(vertical: verticalActions)
        palette = makePalette()
        options = makeOptions()
        hideDropdowns()
        canvas.onMouseDown = { [weak self] in self?.hideDropdowns() }
        all.forEach { $0.resize(Settings.shared.panelScale) }
        showScale()
        refresh()
    }

    // MARK: Сборка

    private func makeTools() -> Bar {
        // Повторный клик по выбранному инструменту возвращает к перемещению.
        toolButtons = Self.mainTools.map { tool in
            (tool, IconButton(tool) { [unowned canvas] in canvas.setTool(canvas.tool == tool ? .move : tool) })
        }
        current = Swatch(color: canvas.color, side: 28) { [unowned self] in toggle(palette) }
        current.toolTip = "Цвет и толщина"
        more = IconButton("ellipsis", "Ещё") { [unowned self] in showMore() }
        undo = IconButton("arrow.uturn.backward", "Отменить (⌘Z)") { [unowned canvas] in canvas.undo() }
        gear = IconButton("gearshape", "Настройки") { [unowned self] in toggle(options) }
        return Bar(toolButtons.map(\.button) + [current, more, Divider(), undo, gear])
    }

    private func makeActions(vertical: Bool) -> Bar {
        func button(_ symbol: String, _ tip: String, _ command: CanvasCommand) -> IconButton {
            IconButton(symbol, tip) { [unowned canvas] in canvas.onCommand?(command) }
        }
        return Bar([
            button("text.viewfinder", "Распознать текст", .ocr),
            button("doc.on.doc", "Копировать (⌘C)", .copy),
            button("square.and.arrow.down", "Сохранить (⌘S)", .save),
            button("xmark", "Закрыть (Esc)", .cancel),
        ], vertical: vertical)
    }

    private func makePalette() -> Bar {
        swatches = Tool.colors.enumerated().map { i, color in
            Swatch(color: color, side: 24) { [unowned self] in
                Settings.shared.colorIndex = i
                canvas.setColor(color)
                hideDropdowns()
            }
        }
        let custom = IconButton("paintpalette", "Другой цвет") { [unowned self] in showColorPanel() }
        let row = NSStackView(views: swatches + [custom])
        row.spacing = 1
        let widths = Settings.lineWidths
        width = SliderRow("Толщина", tip: "Толщина линии и размер текста (колесо мыши)",
                          range: widths.lowerBound...widths.upperBound) { [unowned canvas] in canvas.setLineWidth($0) }
        return Bar([row, width], dropdown: true)
    }

    private func makeOptions() -> Bar {
        size = SliderRow("Панели", tip: "Размер кнопок и панелей", range: Settings.panelScales) { [unowned self] in
            let event = NSApp.currentEvent?.type
            setScale($0, finished: event != .leftMouseDragged && event != .leftMouseDown)
        }
        retina = CheckRow("Масштабировать для Retina",
                          tip: "Картинка получается того же размера, что на экране: пикселей по ширине и высоте вдвое меньше") { [unowned canvas] in
            Settings.shared.downscaleRetina = $0
            canvas.showSelection() // на плашке размер готовой картинки
        }
        return Bar([size, retina], dropdown: true)
    }

    /// Кусок панели для настроек: помещается в окно даже при 200%.
    static func sample() -> Bar {
        let icons = [Tool.arrow, .rect, .text, .pixelate].map { IconButton($0.symbol, "") }
        icons[0].isOn = true
        return Bar(icons + [Swatch(color: Tool.colors[0], side: 28), IconButton("gearshape", "")])
    }

    func add(to root: NSView) { all.forEach(root.addSubview) }

    // MARK: Состояние

    func hide() { all.forEach { $0.isHidden = true } }

    func hideDropdowns() {
        palette.isHidden = true
        options.isHidden = true
        gear.isOn = false
    }

    func refresh() {
        for (tool, button) in toolButtons { button.isOn = tool == canvas.tool }
        // Редкий инструмент виден на кнопке «Ещё», пока он выбран.
        let rare = canvas.tool != .move && Self.rareTools.contains(canvas.tool)
        more.symbol = rare ? canvas.tool.symbol : "ellipsis"
        more.isOn = rare
        current.color = canvas.color
        for s in swatches { s.isOn = s.color == canvas.color }
        undo.isEnabled = canvas.canUndo
        retina.state = Settings.shared.downscaleRetina ? .on : .off
        width.show(canvas.lineWidth, "\(Int(canvas.lineWidth.rounded()))")
    }

    /// Сама выпадашка меняется только в конце, иначе ползунок уезжал бы из-под мыши.
    func setScale(_ k: Double, finished: Bool) {
        let old = Settings.shared.panelScale
        Settings.shared.panelScale = k
        let k = Settings.shared.panelScale, changed = k != old
        showScale()
        if changed { for bar in [tools!, actions!, palette!] { bar.resize(k) } }
        if finished { options.resize(k) }
        if changed || finished { onResize?() }
    }

    private func showScale() {
        let k = Settings.shared.panelScale
        size.show(k, "\(Int((k * 100).rounded()))%")
    }

    // MARK: Расположение

    /// Ставит панели вокруг области. Корневой вид не перевёрнут, расчёт идёт сверху вниз.
    func place(around selection: CGRect, in screen: CGSize) {
        tools.isHidden = false
        actions.isHidden = false
        let layout = ToolbarLayout(selection: selection, tools: tools.frame.size, actions: actions.frame.size,
                                   label: canvas.labelFrame ?? .null, screen: screen)
        for (bar, frame) in [(tools!, layout.tools), (actions!, layout.actions)] {
            bar.setFrameOrigin(CGPoint(x: frame.minX, y: screen.height - frame.maxY))
        }
        if NSApp.currentEvent?.type != .leftMouseDragged { placeDropdowns() }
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

    // MARK: Меню «Ещё»

    func moreMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for tool in Self.rareTools {
            let item = ActionItem(tool.title, symbol: tool.symbol) { [unowned canvas] in canvas.setTool(tool) }
            item.state = canvas.tool == tool ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let redo = ActionItem("Вернуть отменённое (⇧⌘Z)") { [unowned canvas] in canvas.redo() }
        redo.isEnabled = canvas.canRedo
        menu.addItem(redo)
        menu.addItem(ActionItem("Сохранить как… (⇧⌘S)") { [unowned canvas] in canvas.onCommand?(.saveAs) })
        return menu
    }

    private func showMore() {
        hideDropdowns()
        moreMenu().popUp(positioning: nil, at: CGPoint(x: 0, y: more.isFlipped ? more.bounds.maxY + 6 : -6), in: more)
    }

    // MARK: Свой цвет

    private func showColorPanel() {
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
