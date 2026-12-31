import AppKit

/// Мышь: выделение, рисование, перетаскивание и вид курсора.
extension Canvas {
    /// Что сейчас тянут.
    enum Drag {
        case none
        case select(CGPoint)
        case moveSelection(CGPoint, CGRect)
        case resize(Selection.Handle, CGRect)
        case draw
        case moveAnnotation(Int, CGPoint, Bool)
    }

    /// Точка мыши в пределах холста, выровненная по пикселям: слои остаются чёткими.
    private func point(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        func snap(_ v: CGFloat, _ limit: CGFloat) -> CGFloat { (v.clamped(to: 0...limit) * imageScale).rounded() / imageScale }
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

    /// Контур толщины под курсором: только там, где клик начнёт рисовать.
    func updateBrush() {
        guard tool != .move, editor == nil, let pointer, let selection, selection.contains(pointer),
              !isGrip(pointer), handle(at: pointer) == nil else {
            brush.isHidden = true
            return
        }
        brush.show(tool: tool, color: color, width: lineWidth, at: pointer)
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
