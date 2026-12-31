import AppKit
import Carbon.HIToolbox

enum CanvasMode {
    case edit      // выбрать область и рисовать
    case pick      // только выбрать область (OCR, прокрутка)
    case document  // готовая картинка в окне: область — вся картинка
}

enum CanvasCommand { case copy, save, saveAs, ocr, cancel, picked }

/// Показывает снимок, выбирает область и рисует пометки поверх.
final class Canvas: NSView, NSTextViewDelegate {
    /// Появляется чуть позже самого холста: до этого сквозь него виден живой экран.
    var image: CGImage? { didSet { needsDisplay = true } }
    let imageScale: CGFloat
    let mode: CanvasMode
    let hint: String
    var onCommand: ((CanvasCommand) -> Void)?
    var onChange: (() -> Void)?
    var onSelectionStart: (() -> Void)?
    var onMouseDown: (() -> Void)?

    private(set) var selection: CGRect?
    private(set) var annotations: [Annotation] = []
    private(set) var tool = Settings.shared.tool
    private(set) var color: NSColor = .systemRed
    private(set) var lineWidth: CGFloat = 4
    private var selected: Int?
    private var draft: Annotation?
    private var undoStack: [[Annotation]] = []
    private var redoStack: [[Annotation]] = []
    private var editor: NSTextView?
    let brush = Brush(frame: .zero)
    private var pointer: CGPoint?

    private enum Drag {
        case none
        case select(CGPoint)
        case moveSelection(CGPoint, CGRect)
        case resize(CGPoint, CGRect)
        case draw
        case moveAnnotation(Int, CGPoint, Bool)
    }
    private var drag = Drag.none

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var isSelecting: Bool { if case .select = drag { true } else { false } }

    init(image: CGImage?, size: CGSize, scale: CGFloat, mode: CanvasMode, hint: String = "") {
        self.image = image
        imageScale = scale
        self.mode = mode
        self.hint = hint
        super.init(frame: CGRect(origin: .zero, size: size))
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        if mode == .document { selection = bounds }
        brush.isHidden = true
        addSubview(brush)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Состояние

    func setTool(_ new: Tool) {
        finishText()
        tool = new
        Settings.shared.tool = new
        if new != .move { selected = nil }
        changed()
    }

    func setColor(_ new: NSColor) {
        color = new
        if let selected {
            remember()
            annotations[selected].color = new
        }
        editor?.textColor = new
        editor?.insertionPointColor = new
        changed()
    }

    func setLineWidth(_ new: CGFloat) {
        lineWidth = min(max(new, 1), 20)
        Settings.shared.lineWidth = lineWidth
        if let selected { annotations[selected].width = lineWidth }
        if editor != nil {
            editor?.font = Annotation.font(width: lineWidth)
            fitEditor()
        }
        brush.flashNumber()
        changed()
    }

    func selectAllArea() {
        selection = bounds
        changed()
    }

    func clearSelection() {
        guard mode != .document else { return }
        discardText()
        selection = nil
        selected = nil
        annotations = []
        undoStack = []
        redoStack = []
        changed()
    }

    func undo() {
        finishText()
        guard let last = undoStack.popLast() else { return }
        redoStack.append(annotations)
        annotations = last
        selected = nil
        changed()
    }

    func redo() {
        finishText()
        guard let next = redoStack.popLast() else { return }
        undoStack.append(annotations)
        annotations = next
        selected = nil
        changed()
    }

    private func remember() {
        undoStack.append(annotations)
        redoStack = []
    }

    private func changed() {
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
        updateBrush()
        onChange?()
    }

    private func updateBrush() {
        guard tool != .move, editor == nil, let pointer, let selection, selection.contains(pointer),
              grip(at: pointer) == false, handle(at: pointer) == nil else {
            brush.isHidden = true
            return
        }
        brush.show(tool: tool, color: color, width: lineWidth, at: pointer)
    }

    // MARK: Рисование

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let view = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: bounds.height)
        if let image {
            ctx.saveGState()
            ctx.concatenate(view)
            ctx.draw(image, in: bounds)
            ctx.restoreGState()
        }

        if mode != .document {
            let shade = CGMutablePath()
            shade.addRect(bounds)
            if let selection { shade.addRect(selection) }
            ctx.addPath(shade)
            ctx.setFillColor(CGColor(gray: 1, alpha: 0.45))
            ctx.fillPath(using: .evenOdd)
        }

        if let selection, let image {
            ctx.saveGState()
            ctx.clip(to: selection)
            for a in annotations { a.draw(in: ctx, base: image, baseScale: imageScale) }
            draft?.draw(in: ctx, base: image, baseScale: imageScale)
            ctx.restoreGState()
        }
        if let selected { drawFrame(annotations[selected].bounds.insetBy(dx: -4, dy: -4), in: ctx) }
        if mode != .document {
            if let selection {
                drawBorder(selection, in: ctx)
                if mode == .edit, !isSelecting { drawHandles(selection, in: ctx) }
                drawLabel(selection)
            } else {
                drawHint()
            }
        }
    }

    /// Чёрно-белый пунктир: виден и на светлом, и на тёмном фоне.
    private func drawBorder(_ rect: CGRect, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setLineWidth(1)
        ctx.setStrokeColor(CGColor(gray: 0, alpha: 1))
        ctx.stroke(rect)
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 1))
        ctx.setLineDash(phase: 0, lengths: [4, 4])
        ctx.stroke(rect)
        ctx.restoreGState()
    }

    private func drawFrame(_ rect: CGRect, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
        ctx.setLineWidth(1.5)
        ctx.setLineDash(phase: 0, lengths: [4, 3])
        ctx.stroke(rect)
        ctx.restoreGState()
    }

    private func drawHandles(_ rect: CGRect, in ctx: CGContext) {
        for (_, p) in handles(rect) {
            let r = CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillEllipse(in: r)
            ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
            ctx.setLineWidth(1.5)
            ctx.strokeEllipse(in: r)
        }
    }

    /// Плашка с размером. За неё же таскают область, поэтому слева точки, как у ручки.
    private func label(for rect: CGRect) -> (frame: CGRect, draw: (CGPoint) -> Void) {
        let size = "\(Int((rect.width * imageScale).rounded())) × \(Int((rect.height * imageScale).rounded()))"
        let s = pill(size, size: 12, leading: mode == .edit ? 12 : 0)
        let y = rect.minY - s.size.height - 8
        let origin = CGPoint(x: min(max(rect.minX, 4), bounds.maxX - s.size.width - 4), y: y < 4 ? rect.minY + 8 : y)
        return (CGRect(origin: origin, size: s.size), s.draw)
    }

    var labelFrame: CGRect? { selection.map { label(for: $0).frame } }

    private func drawLabel(_ rect: CGRect) {
        let l = label(for: rect)
        l.draw(l.frame.origin)
        guard mode == .edit else { return }
        NSColor(white: 1, alpha: 0.8).setFill()
        for col in 0..<2 {
            for row in 0..<3 {
                NSBezierPath(ovalIn: CGRect(x: l.frame.minX + 7 + CGFloat(col) * 5,
                                            y: l.frame.midY - 6 + CGFloat(row) * 5, width: 2.5, height: 2.5)).fill()
            }
        }
    }

    /// За что можно тащить область при любом инструменте: плашка размера и рамка между точками.
    private func grip(at p: CGPoint) -> Bool {
        guard mode == .edit, let selection else { return false }
        if label(for: selection).frame.insetBy(dx: -3, dy: -3).contains(p) { return true }
        let inner = min(4, min(selection.width, selection.height) / 6)
        return selection.insetBy(dx: -6, dy: -6).contains(p) && !selection.insetBy(dx: inner, dy: inner).contains(p)
    }

    private func drawHint() {
        guard !hint.isEmpty else { return }
        let s = pill(hint, size: 14)
        s.draw(CGPoint(x: bounds.midX - s.size.width / 2, y: bounds.height * 0.12))
    }

    private func pill(_ text: String, size: CGFloat, leading: CGFloat = 0) -> (size: CGSize, draw: (CGPoint) -> Void) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium), .foregroundColor: NSColor.white]
        let t = (text as NSString).size(withAttributes: attrs)
        let pad = size * 0.6
        let full = CGSize(width: t.width + pad * 2 + leading, height: t.height + pad)
        return (full, { origin in
            NSColor(white: 0, alpha: 0.75).setFill()
            NSBezierPath(roundedRect: CGRect(origin: origin, size: full), xRadius: 6, yRadius: 6).fill()
            (text as NSString).draw(at: CGPoint(x: origin.x + pad + leading, y: origin.y + pad / 2), withAttributes: attrs)
        })
    }

    /// Готовая картинка: выбранная область с пометками, в пикселях оригинала.
    func render() -> CGImage? {
        finishText()
        guard let image, let selection, let crop = croppedBase() else { return nil }
        let s = imageScale
        let px = pixelRect(selection)
        let space = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
            ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: crop.width, height: crop.height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
        ctx.translateBy(x: 0, y: CGFloat(crop.height))
        ctx.scaleBy(x: s, y: -s)
        ctx.translateBy(x: -px.minX / s, y: -px.minY / s)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        for a in annotations { a.draw(in: ctx, base: image, baseScale: s) }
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

    private func handles(_ r: CGRect) -> [(CGPoint, CGPoint)] {
        var out: [(CGPoint, CGPoint)] = []
        for fx in [0, 0.5, 1] as [CGFloat] {
            for fy in [0, 0.5, 1] as [CGFloat] where !(fx == 0.5 && fy == 0.5) {
                out.append((CGPoint(x: fx, y: fy), CGPoint(x: r.minX + r.width * fx, y: r.minY + r.height * fy)))
            }
        }
        return out
    }

    private func handle(at p: CGPoint) -> CGPoint? {
        guard mode == .edit, let selection else { return nil }
        return handles(selection).first { abs($0.1.x - p.x) < 8 && abs($0.1.y - p.y) < 8 }?.0
    }

    private func clamp(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(max(p.x, 0), bounds.width), y: min(max(p.y, 0), bounds.height))
    }

    override func mouseDown(with event: NSEvent) {
        onMouseDown?()
        window?.makeFirstResponder(self)
        let p = clamp(convert(event.locationInWindow, from: nil))
        let hadEditor = editor != nil
        finishText()

        guard let area = selection else {
            onSelectionStart?()
            drag = .select(p)
            return
        }
        if let h = handle(at: p) {
            drag = .resize(h, area)
            return
        }
        if grip(at: p) {
            selected = nil
            drag = .moveSelection(p, area)
            NSCursor.closedHand.set()
            changed()
            return
        }
        guard area.contains(p) else {
            // Нарисованное не теряем из-за промаха мимо области.
            if mode != .document, annotations.isEmpty, !hadEditor {
                clearSelection()
                drag = .select(p)
            }
            return
        }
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
                remember()
                let old = annotations.remove(at: i)
                lineWidth = old.width
                color = old.color
                beginText(at: old.points[0], text: old.text)
            } else if !hadEditor {
                beginText(at: CGPoint(x: p.x, y: p.y - Annotation.font(width: lineWidth).pointSize / 2), text: "")
            }
        default:
            draft = Annotation(tool: tool, color: color, width: lineWidth, points: [p])
            drag = .draw
        }
        changed()
    }

    override func mouseDragged(with event: NSEvent) {
        let p = clamp(convert(event.locationInWindow, from: nil))
        let shift = event.modifierFlags.contains(.shift)
        pointer = p
        switch drag {
        case .none: return
        case .select(let a):
            let r = CGRect(x: min(a.x, p.x), y: min(a.y, p.y), width: abs(a.x - p.x), height: abs(a.y - p.y))
            if r.width > 2 && r.height > 2 { selection = r }
        case .moveSelection(let start, let r):
            var o = CGPoint(x: r.minX + p.x - start.x, y: r.minY + p.y - start.y)
            o.x = min(max(o.x, 0), bounds.width - r.width)
            o.y = min(max(o.y, 0), bounds.height - r.height)
            selection = CGRect(origin: o, size: r.size)
        case .resize(let h, let r):
            var x0 = r.minX, x1 = r.maxX, y0 = r.minY, y1 = r.maxY
            if h.x == 0 { x0 = p.x } else if h.x == 1 { x1 = p.x }
            if h.y == 0 { y0 = p.y } else if h.y == 1 { y1 = p.y }
            selection = CGRect(x: min(x0, x1), y: min(y0, y1), width: max(abs(x1 - x0), 4), height: max(abs(y1 - y0), 4))
        case .draw:
            guard var d = draft else { return }
            if d.tool == .pen || d.tool == .marker {
                if shift { d.points = [d.points[0], constrain(p, from: d.points[0], tool: .line)] } else { d.points.append(p) }
            } else {
                d.points = [d.points[0], shift ? constrain(p, from: d.points[0], tool: d.tool) : p]
            }
            draft = d
        case .moveAnnotation(let i, let last, let moved):
            if !moved { remember() }
            annotations[i].offset(by: CGPoint(x: p.x - last.x, y: p.y - last.y))
            drag = .moveAnnotation(i, p, true)
        }
        needsDisplay = true
        if case .draw = drag { updateBrush() } else { brush.isHidden = true }
        onChange?()
    }

    override func mouseUp(with event: NSEvent) {
        let finished = drag
        drag = .none
        switch finished {
        case .select:
            if selection != nil, mode == .pick {
                changed()
                onCommand?(.picked)
                return
            }
        case .draw:
            if let d = draft, d.isMeaningful {
                remember()
                annotations.append(d)
            }
            draft = nil
        default: break
        }
        changed()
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
        if grip(at: p) { return .openHand }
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

    /// Shift: ровный квадрат или круг, линия под углом, кратным 45°.
    private func constrain(_ p: CGPoint, from a: CGPoint, tool: Tool) -> CGPoint {
        let dx = p.x - a.x, dy = p.y - a.y
        if tool == .line || tool == .arrow {
            let step = CGFloat.pi / 4
            let angle = (atan2(dy, dx) / step).rounded() * step
            let length = hypot(dx, dy)
            return CGPoint(x: a.x + cos(angle) * length, y: a.y + sin(angle) * length)
        }
        let side = max(abs(dx), abs(dy))
        return CGPoint(x: a.x + (dx < 0 ? -side : side), y: a.y + (dy < 0 ? -side : side))
    }

    // MARK: Текст

    private func beginText(at p: CGPoint, text: String) {
        let view = NSTextView(frame: CGRect(origin: p, size: CGSize(width: 40, height: 20)))
        view.isRichText = false
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = false
        view.textContainer?.size = CGSize(width: 10000, height: 10000)
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.allowsUndo = true
        view.font = Annotation.font(width: lineWidth)
        view.textColor = color
        view.insertionPointColor = color
        view.string = text
        view.delegate = self
        view.wantsLayer = true
        view.layer?.borderColor = NSColor.controlAccentColor.cgColor
        view.layer?.borderWidth = 1
        addSubview(view)
        editor = view
        fitEditor()
        window?.makeFirstResponder(view)
    }

    func textDidChange(_ notification: Notification) { fitEditor() }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        finishText()
        return true
    }

    private func fitEditor() {
        guard let editor else { return }
        let a = Annotation(tool: .text, color: color, width: lineWidth, points: [editor.frame.origin],
                           text: editor.string.hasSuffix("\n") || editor.string.isEmpty ? editor.string + " " : editor.string)
        editor.setFrameSize(CGSize(width: a.bounds.width + 12, height: a.bounds.height))
    }

    private func finishText() {
        guard let view = editor else { return }
        editor = nil
        let a = Annotation(tool: .text, color: color, width: lineWidth, points: [view.frame.origin], text: view.string)
        view.removeFromSuperview()
        if a.isMeaningful {
            remember()
            annotations.append(a)
        }
        window?.makeFirstResponder(self)
        changed()
    }

    private func discardText() {
        editor?.removeFromSuperview()
        editor = nil
    }

    // MARK: Клавиатура

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard flags.contains(.command), !flags.contains(.option), !flags.contains(.control) else { return false }
        let shift = flags.contains(.shift)
        if let editor {
            // Своего меню «Правка» у приложения нет, поэтому правку текста передаём сами.
            switch Int(event.keyCode) {
            case kVK_ANSI_V: editor.pasteAsPlainText(nil); return true
            case kVK_ANSI_X: editor.cut(nil); return true
            case kVK_ANSI_A: editor.selectAll(nil); return true
            case kVK_ANSI_Z: shift ? editor.undoManager?.redo() : editor.undoManager?.undo(); return true
            case kVK_ANSI_C where editor.selectedRange().length > 0: editor.copy(nil); return true
            default: break
            }
        }
        switch Int(event.keyCode) {
        case kVK_ANSI_C where selection != nil: onCommand?(.copy)
        case kVK_ANSI_S where selection != nil: onCommand?(shift ? .saveAs : .save)
        case kVK_ANSI_Z: shift ? redo() : undo()
        case kVK_ANSI_A where mode == .edit: selectAllArea()
        case kVK_ANSI_W: onCommand?(.cancel)
        default: return false
        }
        return true
    }

    override func keyDown(with event: NSEvent) {
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        switch Int(event.keyCode) {
        case kVK_Escape: onCommand?(.cancel)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if selection != nil, mode != .pick { onCommand?(.copy) }
        case kVK_Delete, kVK_ForwardDelete:
            guard let i = selected else { return }
            remember()
            selected = nil
            annotations.remove(at: i)
            changed()
        case kVK_LeftArrow: nudge(-step, 0)
        case kVK_RightArrow: nudge(step, 0)
        case kVK_UpArrow: nudge(0, -step)
        case kVK_DownArrow: nudge(0, step)
        default:
            if selection != nil, mode != .pick, let t = Tool.allCases.first(where: { $0.keyCode == event.keyCode }) {
                setTool(t)
            }
        }
    }

    private func nudge(_ dx: CGFloat, _ dy: CGFloat) {
        if let selected {
            remember()
            annotations[selected].offset(by: CGPoint(x: dx, y: dy))
        } else if mode == .edit, let r = selection {
            selection = CGRect(x: min(max(r.minX + dx, 0), bounds.width - r.width),
                               y: min(max(r.minY + dy, 0), bounds.height - r.height), width: r.width, height: r.height)
        }
        changed()
    }
}
