import AppKit

/// Всё, что видно на холсте, кроме плашек и панелей. Каждая деталь — отдельный слой,
/// который двигает видеокарта: при движении мыши меняются только нужные слои, экран не перерисовывается.
final class Stage: NSView {
    /// Отключает анимации слоёв, иначе они догоняли бы мышь с опозданием.
    private final class NoActions: NSObject, CALayerDelegate, Sendable {
        static let shared = NoActions()
        func action(for layer: CALayer, forKey event: String) -> CAAction? { NSNull() }
    }

    private let scale: CGFloat
    private let backdrop = CALayer()
    private let shade = (0..<4).map { _ in CALayer() }
    private let ink = CALayer()
    private let edges = (0..<4).map { _ in CAShapeLayer() }
    private let handles = (0..<8).map { _ in CALayer() }
    private let mark = CAShapeLayer()
    private var drawn: [UUID: (value: Annotation, layer: CALayer)] = [:]

    init(size: CGSize, scale: CGFloat) {
        self.scale = scale
        super.init(frame: CGRect(origin: .zero, size: size))
        let host = CALayer()
        let root = CALayer()
        layer = host
        wantsLayer = true
        root.frame = CGRect(origin: .zero, size: size)
        root.isGeometryFlipped = true
        root.delegate = NoActions.shared
        host.addSublayer(root)

        for s in shade { s.backgroundColor = CGColor(gray: 1, alpha: 0.45) }
        ink.masksToBounds = true
        // Чёрно-белый пунктир: виден и на светлом, и на тёмном фоне.
        for e in edges {
            e.backgroundColor = CGColor(gray: 0, alpha: 1)
            e.strokeColor = CGColor(gray: 1, alpha: 1)
            e.lineWidth = 1
            e.lineDashPattern = [4, 4]
        }
        for h in handles {
            h.bounds = CGRect(x: 0, y: 0, width: 9, height: 9)
            h.cornerRadius = 4.5
            h.backgroundColor = CGColor(gray: 1, alpha: 1)
            h.borderWidth = 1.5
            h.borderColor = NSColor.controlAccentColor.cgColor
        }
        mark.fillColor = nil
        mark.strokeColor = NSColor.controlAccentColor.cgColor
        mark.lineWidth = 1.5
        mark.lineDashPattern = [4, 3]
        for l in [backdrop] + shade + [ink] + edges + handles + [mark] { add(l, to: root) }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func add(_ layer: CALayer, to parent: CALayer) {
        layer.delegate = NoActions.shared
        layer.contentsScale = scale
        parent.addSublayer(layer)
    }

    // MARK: Снимок

    /// Длинные картинки режутся на куски: у видеокарты есть предел размера текстуры.
    func show(_ image: CGImage?) {
        backdrop.sublayers?.forEach { $0.removeFromSuperlayer() }
        guard let image else { return }
        let step = 8192
        for y in stride(from: 0, to: image.height, by: step) {
            let part = CGRect(x: 0, y: y, width: image.width, height: min(step, image.height - y))
            let l = CALayer()
            add(l, to: backdrop)
            l.contents = image.height <= step ? image : image.cropping(to: part)
            l.isOpaque = true
            l.frame = CGRect(x: 0, y: part.minY / scale, width: part.width / scale, height: part.height / scale)
        }
    }

    // MARK: Область

    /// `framed` — рисовать ли затемнение и рамку: в окне с готовой картинкой их нет.
    func layoutSelection(_ selection: CGRect?, framed: Bool, handles points: [CGPoint]) {
        if framed { layoutShade(around: selection) }
        ink.isHidden = selection == nil
        for e in edges { e.isHidden = !framed || selection == nil }
        if let s = selection {
            ink.bounds = s
            ink.position = CGPoint(x: s.midX, y: s.midY)
            if framed { layoutEdges(s) }
        }
        for (i, h) in handles.enumerated() {
            h.isHidden = i >= points.count
            if i < points.count { h.position = points[i] }
        }
    }

    /// Четыре полосы вокруг области. Пока её нет, первая закрывает весь экран.
    private func layoutShade(around selection: CGRect?) {
        let full = bounds, s = selection ?? CGRect(x: 0, y: full.maxY, width: full.width, height: 0)
        shade[0].frame = CGRect(x: 0, y: 0, width: full.width, height: s.minY)
        shade[1].frame = CGRect(x: 0, y: s.maxY, width: full.width, height: full.height - s.maxY)
        shade[2].frame = CGRect(x: 0, y: s.minY, width: s.minX, height: s.height)
        shade[3].frame = CGRect(x: s.maxX, y: s.minY, width: full.width - s.maxX, height: s.height)
    }

    /// Стороны рамки толщиной в точку: верх, низ, лево, право.
    private func layoutEdges(_ s: CGRect) {
        func place(_ edge: CAShapeLayer, _ frame: CGRect, horizontal: Bool) {
            let line = CGMutablePath()
            line.move(to: horizontal ? CGPoint(x: 0, y: 0.5) : CGPoint(x: 0.5, y: 0))
            line.addLine(to: horizontal ? CGPoint(x: frame.width, y: 0.5) : CGPoint(x: 0.5, y: frame.height))
            edge.path = line
            edge.frame = frame
        }
        place(edges[0], CGRect(x: s.minX, y: s.minY - 0.5, width: s.width, height: 1), horizontal: true)
        place(edges[1], CGRect(x: s.minX, y: s.maxY - 0.5, width: s.width, height: 1), horizontal: true)
        place(edges[2], CGRect(x: s.minX - 0.5, y: s.minY, width: 1, height: s.height), horizontal: false)
        place(edges[3], CGRect(x: s.maxX - 0.5, y: s.minY, width: 1, height: s.height), horizontal: false)
    }

    /// Пунктир вокруг выбранной пометки.
    func markBox(_ rect: CGRect?) {
        mark.isHidden = rect == nil
        if let rect { mark.path = CGPath(rect: rect, transform: nil) }
    }

    // MARK: Пометки

    /// Обновляет только слои изменившихся пометок.
    func sync(_ items: [Annotation], mosaic: Mosaic?) {
        var stale = Set(drawn.keys)
        for (i, item) in items.enumerated() {
            stale.remove(item.id)
            let old = drawn[item.id], layer = old?.layer ?? make(item)
            // Замыливание могло появиться раньше снимка, тогда его слой ещё пустой.
            if old?.value != item || (item.tool == .pixelate && layer.sublayers == nil) {
                update(layer, item, old: old?.value, mosaic: mosaic)
                drawn[item.id] = (item, layer)
            }
            if layer.zPosition != CGFloat(i) { layer.zPosition = CGFloat(i) }
        }
        for id in stale { drawn.removeValue(forKey: id)?.layer.removeFromSuperlayer() }
    }

    private func make(_ a: Annotation) -> CALayer {
        let layer = a.tool == .text || a.tool == .pixelate ? CALayer() : CAShapeLayer()
        add(layer, to: ink)
        return layer
    }

    private func update(_ layer: CALayer, _ a: Annotation, old: Annotation?, mosaic: Mosaic?) {
        switch a.tool {
        case .text: updateText(layer, a, old: old)
        case .pixelate: updateMosaic(layer, a, old: old, mosaic)
        default: (layer as? CAShapeLayer).map { updateShape($0, a) }
        }
    }

    private func updateText(_ layer: CALayer, _ a: Annotation, old: Annotation?) {
        let frame = a.bounds
        // При перетаскивании картинка с текстом та же, меняется только место.
        if old?.text != a.text || old?.width != a.width || old?.color != a.color {
            layer.contents = picture(of: a, size: frame.size)
        }
        layer.frame = frame
    }

    /// Окошко в замыленную копию снимка.
    private func updateMosaic(_ layer: CALayer, _ a: Annotation, old: Annotation?, _ mosaic: Mosaic?) {
        layer.masksToBounds = true
        layer.frame = a.box
        layer.bounds = a.box
        guard let tile = mosaic?.tile(block: Annotation.pixelBlock(width: a.width)) else { return }
        let content = layer.sublayers?.first ?? {
            let l = CALayer()
            add(l, to: layer)
            l.magnificationFilter = .nearest
            return l
        }()
        if old?.width != a.width || content.contents == nil { content.contents = tile.image }
        content.frame = CGRect(origin: .zero, size: tile.size)
    }

    private func updateShape(_ shape: CAShapeLayer, _ a: Annotation) {
        shape.path = a.path
        shape.fillColor = a.isFilled ? a.color.cgColor : nil
        guard !a.isFilled else { return }
        shape.strokeColor = a.color.cgColor
        shape.lineWidth = a.strokeWidth
        shape.lineCap = .round
        shape.lineJoin = a.lineJoin == .miter ? .miter : .round
        shape.opacity = a.tool == .marker ? Float(Annotation.markerOpacity) : 1
    }

    private func picture(of a: Annotation, size: CGSize) -> CGImage? {
        let ctx = CGContext.bitmap(max(1, Int(size.width * scale)), max(1, Int(size.height * scale)))
        ctx?.drawFlipped(scale: scale) { a.drawText(at: .zero) }
        return ctx?.makeImage()
    }
}
