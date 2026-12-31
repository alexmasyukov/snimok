import AppKit

enum CanvasMode {
    case edit      // выбрать область и рисовать
    case pick      // только выбрать область (OCR, прокрутка)
    case document  // готовая картинка в окне: область — вся картинка
}

enum CanvasCommand { case copy, save, saveAs, ocr, cancel, picked }

/// Холст: хранит область и пометки, разбирает мышь. Показывает их `Stage`,
/// клавиатура — в `Canvas+Keys`, ввод текста — в `Canvas+Text`.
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

    private(set) var selection: CGRect? { didSet { if selection != oldValue { showSelection() } } }
    private(set) var tool = Tool.arrow
    private(set) var color: NSColor = .systemRed
    private(set) var lineWidth: CGFloat = 4
    var sketch = Sketch()
    var selected: Int?
    var editor: NSTextView?
    let brush = Brush(frame: .zero)

    private let stage: Stage
    private let label: Pill
    private let hint = Pill(size: 14)
    private var mosaic: Mosaic?
    private var draft: Annotation?
    private var pointer: CGPoint?

    private enum Drag {
        case none
        case select(CGPoint)
        case moveSelection(CGPoint, CGRect)
        case resize(Selection.Handle, CGRect)
        case draw
        case moveAnnotation(Int, CGPoint, Bool)
    }
    private var drag = Drag.none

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

    private func showSelection() {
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

    func updateLabel() { showSelection() }

    func showSketch() {
        stage.sync(draft.map { sketch.items + [$0] } ?? sketch.items, mosaic: mosaic)
        stage.markBox(selected.map { sketch.items[$0].bounds.insetBy(dx: -4, dy: -4) })
    }

    func stateChanged() {
        showSketch()
        updateBrush()
        onStateChange?()
    }

    private func updateBrush() {
        guard tool != .move, editor == nil, let pointer, let selection, selection.contains(pointer),
              !isGrip(pointer), handle(at: pointer) == nil else {
            brush.isHidden = true
            return
        }
        brush.show(tool: tool, color: color, width: lineWidth, at: pointer)
    }

    // MARK: Команды

    func setTool(_ new: Tool) {
        finishText()
        tool = new
        if new != .move { selected = nil }
        stateChanged()
    }

    /// Цвет и толщина с прошлого раза.
    func useLastStyle() {
        setColor(Toolbar.colors[min(Settings.shared.colorIndex, Toolbar.colors.count - 1)])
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
        lineWidth = min(max(new, 1), 20)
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

    // MARK: Готовая картинка

    /// Выбранная область с пометками, в пикселях оригинала.
    func render() -> CGImage? {
        finishText()
        guard let image, let mosaic, let selection, let crop = croppedBase() else { return nil }
        let px = pixelRect(selection)
        let space = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
            ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: crop.width, height: crop.height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
        ctx.translateBy(x: 0, y: CGFloat(crop.height))
        ctx.scaleBy(x: imageScale, y: -imageScale)
        ctx.translateBy(x: -px.minX / imageScale, y: -px.minY / imageScale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        sketch.items.forEach { $0.draw(in: ctx, mosaic: mosaic) }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    /// Выбранная область без пометок.
    func croppedBase() -> CGImage? {
        selection.flatMap { image?.cropping(to: pixelRect($0)) }
    }

    private func pixelRect(_ r: CGRect) -> CGRect {
        let s = imageScale
        let x = (r.minX * s).rounded(), y = (r.minY * s).rounded()
        return CGRect(x: x, y: y, width: max(1, (r.maxX * s).rounded() - x), height: max(1, (r.maxY * s).rounded() - y))
            .intersection(CGRect(x: 0, y: 0, width: (bounds.width * s).rounded(), height: (bounds.height * s).rounded()))
    }

    // MARK: Мышь

    /// Точка мыши в пределах холста, выровненная по пикселям: слои остаются чёткими.
    private func point(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        func snap(_ v: CGFloat, _ limit: CGFloat) -> CGFloat { (min(max(v, 0), limit) * imageScale).rounded() / imageScale }
        return CGPoint(x: snap(p.x, bounds.width), y: snap(p.y, bounds.height))
    }

    private func handle(at p: CGPoint) -> Selection.Handle? {
        mode == .edit ? selection.flatMap { Selection.handle(at: p, in: $0) } : nil
    }

    /// За что можно тащить область при любом инструменте: плашка размера и рамка между точками.
    private func isGrip(_ p: CGPoint) -> Bool {
        guard mode == .edit, let selection else { return false }
        return label.frame.insetBy(dx: -3, dy: -3).contains(p) || Selection.isBorder(p, of: selection)
    }

    override func mouseDown(with event: NSEvent) {
        onMouseDown?()
        window?.makeFirstResponder(self)
        let p = point(event)
        let hadEditor = editor != nil
        finishText()

        guard let area = selection else {
            onSelectionStart?()
            drag = .select(p)
            return
        }
        if let h = handle(at: p) {
            drag = .resize(h, area)
        } else if isGrip(p) {
            selected = nil
            drag = .moveSelection(p, area)
            NSCursor.closedHand.set()
            stateChanged()
        } else if !area.contains(p) {
            // Нарисованное не теряем из-за промаха мимо области.
            if mode != .document, annotations.isEmpty, !hadEditor {
                clearSelection()
                drag = .select(p)
            }
        } else {
            press(p, in: area, hadEditor: hadEditor)
            stateChanged()
        }
    }

    private func press(_ p: CGPoint, in area: CGRect, hadEditor: Bool) {
        switch tool {
        case .move:
            selected = annotations.lastIndex { $0.contains(p) }
            if let selected {
                drag = .moveAnnotation(selected, p, false)
            } else if mode == .edit {
                drag = .moveSelection(p, area)
            }
        case .text:
            if let i = annotations.lastIndex(where: { $0.tool == .text && $0.contains(p) }) {
                editText(i)
            } else if !hadEditor {
                beginText(at: CGPoint(x: p.x, y: (p.y - Annotation.font(width: lineWidth).pointSize / 2).rounded()), text: "")
            }
        default:
            draft = Annotation(tool: tool, color: color, width: lineWidth, points: [p])
            drag = .draw
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = point(event)
        let shift = event.modifierFlags.contains(.shift)
        pointer = p
        switch drag {
        case .none: return
        case .select(let a):
            let r = Selection.rect(from: a, to: p)
            if r.width > 2 && r.height > 2 { selection = r }
        case .moveSelection(let start, let r):
            selection = Selection.move(r, by: CGPoint(x: p.x - start.x, y: p.y - start.y), inside: bounds.size)
        case .resize(let h, let r):
            selection = Selection.resize(r, by: h, to: p)
        case .draw:
            extendDraft(to: p, shift: shift)
            showSketch()
            updateBrush()
            return
        case .moveAnnotation(let i, let last, let moved):
            let d = CGPoint(x: p.x - last.x, y: p.y - last.y)
            if moved { sketch.adjust { $0[i].offset(by: d) } } else { sketch.edit { $0[i].offset(by: d) } }
            drag = .moveAnnotation(i, p, true)
            showSketch()
        }
        brush.isHidden = true
    }

    private func extendDraft(to p: CGPoint, shift: Bool) {
        guard var d = draft else { return }
        draft = nil // точки карандаша дописываются на месте, без копии всего массива
        let start = d.points[0]
        switch d.tool {
        case .pen, .marker:
            if shift { d.points = [start, Selection.constrain(p, from: start, line: true)] } else { d.points.append(p) }
        default:
            d.points = [start, shift ? Selection.constrain(p, from: start, line: d.tool == .line || d.tool == .arrow) : p]
        }
        draft = d
    }

    override func mouseUp(with event: NSEvent) {
        let finished = drag
        drag = .none
        switch finished {
        case .select:
            showSelection() // появляются ручки и панели
            if selection != nil, mode == .pick {
                onCommand?(.picked)
                return
            }
        case .draw:
            if let d = draft, d.isMeaningful { sketch.edit { $0.append(d) } }
            draft = nil
        default: break
        }
        stateChanged()
    }

    override func rightMouseDown(with event: NSEvent) {
        if mode == .document { return }
        if selection == nil { onCommand?(.cancel) } else { clearSelection() }
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        // Над панелями курсор обычный: события доходят сюда и сквозь них.
        let top = window?.contentView?.hitTest(event.locationInWindow)
        (top === self ? cursor(at: p) : .arrow).set()
        pointer = top === self ? p : nil
        updateBrush()
    }

    override func mouseExited(with event: NSEvent) {
        pointer = nil
        updateBrush()
    }

    override func cursorUpdate(with event: NSEvent) {
        cursor(at: convert(event.locationInWindow, from: nil)).set()
    }

    private func cursor(at p: CGPoint) -> NSCursor {
        guard let selection else { return .crosshair }
        if let h = handle(at: p) {
            if h.x == 0.5 { return .resizeUpDown }
            if h.y == 0.5 { return .resizeLeftRight }
            return .crosshair
        }
        if isGrip(p) { return .openHand }
        guard selection.contains(p) else { return .arrow }
        switch tool {
        case .move: return mode == .document && !annotations.contains { $0.contains(p) } ? .arrow : .openHand
        case .text: return .iBeam
        default: return .crosshair
        }
    }

    override func scrollWheel(with event: NSEvent) {
        // В окне с длинной картинкой колесо листает её, толщина меняется с ⌥.
        if mode == .document, !event.modifierFlags.contains(.option) { return super.scrollWheel(with: event) }
        guard mode != .pick, selection != nil, event.scrollingDeltaY != 0 else { return }
        setLineWidth(lineWidth + (event.scrollingDeltaY > 0 ? 1 : -1) * (event.hasPreciseScrollingDeltas ? 0.25 : 1))
    }
}
