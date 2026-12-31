import AppKit

enum CanvasMode {
    case edit      // выбрать область и рисовать
    case pick      // только выбрать область (OCR, прокрутка)
    case document  // готовая картинка в окне: область — вся картинка
}

enum CanvasCommand { case copy, save, saveAs, ocr, cancel, picked }

/// Холст: хранит область и пометки, выполняет команды. Показывает их `Stage`, остальное в расширениях:
/// `+Mouse`, `+Keys`, `+Text` и `+Export`.
final class Canvas: NSView {
    let mode: CanvasMode
    let imageScale: CGFloat

    /// Появляется чуть позже самого холста: до этого сквозь него виден живой экран.
    var image: CGImage? {
        didSet {
            mosaic = image.map { Mosaic(image: $0, scale: imageScale) }
            stage.show(image)
            showSketch()
        }
    }

    var onCommand: ((CanvasCommand) -> Void)?
    /// Область сдвинулась или сменила размер, панелям пора переехать.
    var onSelectionChange: (() -> Void)?
    /// Сменился инструмент, цвет, толщина или история.
    var onStateChange: (() -> Void)?
    var onSelectionStart: (() -> Void)?
    var onMouseDown: (() -> Void)?

    var selection: CGRect? { didSet { if selection != oldValue { showSelection() } } }
    private(set) var tool = Tool.arrow
    private(set) var color: NSColor = .systemRed
    private(set) var lineWidth: CGFloat = 4
    var sketch = Sketch()
    var selected: Int?
    var editor: NSTextView?
    let brush = Brush(frame: .zero)

    private let stage: Stage
    let label: Pill
    private let hint = Pill(size: 14)
    private(set) var mosaic: Mosaic?
    // Состояние мыши, им распоряжается `Canvas+Mouse`.
    var drag = Drag.none
    var draft: Annotation?
    var pointer: CGPoint?

    var annotations: [Annotation] { sketch.items }
    var canUndo: Bool { sketch.canUndo }
    var canRedo: Bool { sketch.canRedo }
    var isSelecting: Bool { if case .select = drag { true } else { false } }
    var labelFrame: CGRect? { selection == nil || mode == .document ? nil : label.frame }

    init(image: CGImage?, size: CGSize, scale: CGFloat, mode: CanvasMode, hint: String = "") {
        self.mode = mode
        self.image = image
        imageScale = scale
        stage = Stage(size: size, scale: scale)
        label = Pill(size: 12, grip: mode == .edit)
        super.init(frame: CGRect(origin: .zero, size: size))
        wantsLayer = true
        layerContentsRedrawPolicy = .never // сам холст ничего не рисует
        self.hint.text = hint
        self.hint.setFrameOrigin(CGPoint(x: ((size.width - self.hint.frame.width) / 2).rounded(), y: (size.height * 0.12).rounded()))
        brush.isHidden = true
        [stage, label, self.hint, brush].forEach(addSubview)
        if mode == .document { selection = bounds }
        mosaic = image.map { Mosaic(image: $0, scale: scale) }
        stage.show(image)
        stage.markBox(nil)
        showSelection()
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Показ

    func showSelection() {
        let editing = mode == .edit && !isSelecting
        stage.layoutSelection(selection, framed: mode != .document,
                              handles: editing ? selection.map { r in Selection.handles.map { Selection.position(of: $0, in: r) } } ?? [] : [])
        hint.isHidden = selection != nil || hint.text.isEmpty
        label.isHidden = selection == nil || mode == .document
        if let r = selection, !label.isHidden {
            // Показываем размер будущей картинки, а он зависит от настройки Retina.
            let s = Output.scale(for: imageScale)
            label.text = "\(Int((r.width * s).rounded())) × \(Int((r.height * s).rounded()))"
            let y = r.minY - label.frame.height - 8
            label.setFrameOrigin(CGPoint(x: min(max(r.minX, 4), bounds.maxX - label.frame.width - 4), y: y < 4 ? r.minY + 8 : y))
        }
        onSelectionChange?()
    }

    func showSketch() {
        stage.sync(draft.map { sketch.items + [$0] } ?? sketch.items, mosaic: mosaic)
        stage.markBox(selected.map { sketch.items[$0].bounds.insetBy(dx: -4, dy: -4) })
    }

    func stateChanged() {
        showSketch()
        updateBrush()
        onStateChange?()
    }

    // MARK: Команды

    func setTool(_ new: Tool) {
        finishText()
        tool = new
        if new != .move { selected = nil }
        // Мозаика считается сейчас, а не в начале первого движения мыши.
        if new == .pixelate { _ = mosaic?.tile(block: Annotation.pixelBlock(width: lineWidth)) }
        stateChanged()
    }

    /// Цвет и толщина с прошлого раза.
    func useLastStyle() {
        setColor(Tool.colors[Settings.shared.colorIndex.clamped(to: 0...Tool.colors.count - 1)])
        setLineWidth(Settings.shared.lineWidth)
    }

    func setColor(_ new: NSColor) {
        color = new
        if let selected { sketch.edit { $0[selected].color = new } }
        editor?.textColor = new
        editor?.insertionPointColor = new
        stateChanged()
    }

    func setLineWidth(_ new: CGFloat) {
        lineWidth = new.clamped(to: Settings.lineWidths)
        Settings.shared.lineWidth = lineWidth
        if let selected { sketch.adjust { $0[selected].width = lineWidth } }
        if editor != nil {
            editor?.font = Annotation.font(width: lineWidth)
            fitEditor()
        }
        brush.flashNumber()
        stateChanged()
    }

    /// Взять стиль существующей надписи, чтобы продолжить её править.
    func adoptStyle(of a: Annotation) {
        lineWidth = a.width
        color = a.color
    }

    func selectAllArea() { selection = bounds }

    func clearSelection() {
        guard mode != .document else { return }
        discardText()
        selected = nil
        sketch = Sketch()
        selection = nil
        stateChanged()
    }

    func undo() {
        finishText()
        guard sketch.undo() else { return }
        selected = nil
        stateChanged()
    }

    func redo() {
        finishText()
        guard sketch.redo() else { return }
        selected = nil
        stateChanged()
    }

    func deleteSelected() {
        guard let i = selected else { return }
        selected = nil
        sketch.edit { $0.remove(at: i) }
        stateChanged()
    }

    func nudge(_ dx: CGFloat, _ dy: CGFloat) {
        let d = CGPoint(x: dx, y: dy)
        if let selected {
            sketch.edit { $0[selected].offset(by: d) }
            stateChanged()
        } else if mode == .edit, let r = selection {
            selection = Selection.move(r, by: d, inside: bounds.size)
        }
    }
}
