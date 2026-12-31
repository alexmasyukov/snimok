import AppKit

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Затемнение поверх всех экранов: выбор области и редактор прямо на месте.
final class Overlay {
    private var panels: [KeyPanel] = []
    private var canvases: [Canvas] = []
    private let screens: [NSScreen]
    private var pending: (CanvasCommand, Canvas, NSScreen)?
    private var toolbars: [ObjectIdentifier: Toolbar] = [:]
    private let onCommand: (CanvasCommand, Canvas, NSScreen) -> Void

    /// Показывается сразу, прозрачным. Снимки приходят потом через `load`.
    init(screens: [NSScreen], mode: CanvasMode, hint: String, selectAllOn full: NSScreen? = nil,
         onCommand: @escaping (CanvasCommand, Canvas, NSScreen) -> Void) {
        self.onCommand = onCommand
        self.screens = screens
        for screen in screens {
            let panel = KeyPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
            panel.setFrame(screen.frame, display: false)
            // Чуть ниже меню, чтобы выпадашки открывались поверх.
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.animationBehavior = .none
            panel.hasShadow = false
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.acceptsMouseMovedEvents = true
            let canvas = Canvas(image: nil, size: screen.frame.size, scale: screen.backingScaleFactor, mode: mode, hint: hint)
            canvas.setColor(Toolbar.colors[min(Settings.shared.colorIndex, Toolbar.colors.count - 1)])
            canvas.setLineWidth(Settings.shared.lineWidth)
            let root = NSView(frame: canvas.frame)
            root.addSubview(canvas)
            panel.contentView = root
            canvas.onCommand = { [weak self, unowned canvas] in self?.handle($0, canvas, screen) }
            canvas.onSelectionStart = { [weak self, unowned canvas] in
                self?.canvases.filter { $0 !== canvas }.forEach { $0.clearSelection() }
                canvas.window?.makeKey()
            }
            if mode == .edit {
                canvas.onChange = { [weak self, unowned canvas] in self?.placeToolbar(for: canvas) }
            }
            panels.append(panel)
            canvases.append(canvas)
        }
        let mouse = NSScreen.underMouse
        for (panel, canvas) in zip(panels, canvases) {
            panel.orderFrontRegardless()
            if panel.screen == mouse || panels.count == 1 {
                panel.makeKey()
                panel.makeFirstResponder(canvas)
            }
        }
        if let full, let i = screens.firstIndex(of: full) { canvases[i].selectAllArea() }
    }

    var windowIDs: Set<CGWindowID> { Set(panels.map { CGWindowID($0.windowNumber) }) }
    var isReady: Bool { canvases.allSatisfy { $0.image != nil } }

    /// Снимает экраны под оверлеем.
    @MainActor
    func load() async throws {
        for (screen, canvas) in zip(screens, canvases) {
            canvas.image = try await Capture.image(of: screen, hidden: windowIDs)
            if let p = pending, p.1 === canvas {
                pending = nil
                onCommand(p.0, p.1, p.2)
                return
            }
        }
    }

    /// Если область выбрана раньше, чем готов снимок, команда ждёт его.
    private func handle(_ command: CanvasCommand, _ canvas: Canvas, _ screen: NSScreen) {
        if canvas.image == nil, command != .cancel {
            pending = (command, canvas, screen)
        } else {
            onCommand(command, canvas, screen)
        }
    }

    func close() {
        pending = nil
        Toolbar.closeColorPanel()
        panels.forEach { $0.orderOut(nil) }
        panels = []
        canvases = []
        toolbars = [:]
        NSCursor.arrow.set()
    }

    private func placeToolbar(for canvas: Canvas) {
        let key = ObjectIdentifier(canvas)
        let bar = toolbars[key] ?? {
            let b = Toolbar(canvas: canvas)
            canvas.superview.map(b.add)
            toolbars[key] = b
            return b
        }()
        guard let sel = canvas.selection, !canvas.isSelecting else { return bar.hide() }
        bar.place(around: sel, in: canvas.bounds.size)
    }

    /// Под областью, если не влезает — над ней, иначе внутри снизу. Результат в координатах снизу вверх.
    static func toolbarOrigin(selection: CGRect, bar: CGSize, screen: CGSize) -> CGPoint {
        let gap: CGFloat = 10
        let x = min(max(selection.maxX - bar.width, gap), screen.width - bar.width - gap)
        let top: CGFloat
        if selection.maxY + gap + bar.height + gap <= screen.height {
            top = selection.maxY + gap
        } else if selection.minY - gap - bar.height >= 34 {
            top = selection.minY - gap - bar.height
        } else {
            top = min(selection.maxY, screen.height) - gap - bar.height - (selection.maxY > screen.height - 90 ? 70 : 0)
        }
        return CGPoint(x: x, y: screen.height - top - bar.height)
    }
}

/// Окно с готовой картинкой (длинный скриншот): те же инструменты, но с прокруткой.
final class DocumentWindow: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let canvas: Canvas
    private let bar: Toolbar
    private let onClose: (DocumentWindow) -> Void

    init(image: CGImage, scale: CGFloat, onCommand: @escaping (CanvasCommand, Canvas, DocumentWindow) -> Void,
         onClose: @escaping (DocumentWindow) -> Void) {
        self.onClose = onClose
        let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        canvas = Canvas(image: image, size: size, scale: scale, mode: .document)
        canvas.setColor(Toolbar.colors[min(Settings.shared.colorIndex, Toolbar.colors.count - 1)])
        canvas.setLineWidth(Settings.shared.lineWidth)
        bar = Toolbar(canvas: canvas, verticalActions: false)
        let barWidth = bar.tools.frame.width + 8 + bar.actions.frame.width
        let screen = NSScreen.underMouse?.visibleFrame.size ?? CGSize(width: 1200, height: 800)
        let barHeight = bar.tools.frame.height + 16
        let content = CGSize(width: min(max(size.width, barWidth + 20), screen.width * 0.9),
                             height: min(size.height + barHeight, screen.height * 0.85))
        window = NSWindow(contentRect: CGRect(origin: .zero, size: content),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        window.title = "Скриншот с прокруткой, \(image.width) × \(image.height)"
        window.isReleasedWhenClosed = false
        window.contentMinSize = CGSize(width: barWidth + 20, height: 240)
        window.delegate = self
        let root = NSView(frame: CGRect(origin: .zero, size: content))
        let scroll = NSScrollView(frame: CGRect(x: 0, y: 0, width: content.width, height: content.height - barHeight))
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.backgroundColor = .underPageBackgroundColor
        scroll.documentView = canvas
        let x = (content.width - barWidth) / 2, y = content.height - bar.tools.frame.height - 8
        bar.tools.setFrameOrigin(CGPoint(x: x, y: y))
        bar.actions.setFrameOrigin(CGPoint(x: x + bar.tools.frame.width + 8, y: y))
        for v in [bar.tools, bar.actions, bar.palette] { v.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin] }
        root.addSubview(scroll)
        bar.add(to: root)
        window.contentView = root
        canvas.onChange = { [weak bar] in bar?.refresh() }
        canvas.onCommand = { [weak self] in
            guard let self else { return }
            onCommand($0, self.canvas, self)
        }
        canvas.scroll(.zero)
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(canvas)
    }

    func windowWillClose(_ notification: Notification) {
        Toolbar.closeColorPanel()
        onClose(self)
    }
}

/// Короткое сообщение внизу экрана.
enum Toast {
    private static var panel: NSPanel?

    static func show(_ title: String, detail: String = "", symbol: String = "checkmark.circle.fill",
                     seconds: Double? = nil) {
        panel?.orderOut(nil)
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        icon.contentTintColor = .white
        icon.symbolConfiguration = .init(pointSize: 18, weight: .medium)
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = .white
        let column = NSStackView(views: [label])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 2
        if !detail.isEmpty {
            let d = NSTextField(wrappingLabelWithString: String(detail.prefix(300)))
            d.isSelectable = false
            d.font = .systemFont(ofSize: 12)
            d.textColor = NSColor(white: 1, alpha: 0.8)
            d.maximumNumberOfLines = 4
            d.preferredMaxLayoutWidth = 360
            d.lineBreakMode = .byTruncatingTail
            d.cell?.truncatesLastVisibleLine = true
            column.addArrangedSubview(d)
        }
        let row = NSStackView(views: [icon, column])
        row.spacing = 10
        row.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 12, right: 18)
        let size = row.fittingSize
        let p = NSPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.level = .popUpMenu
        p.isOpaque = false
        p.backgroundColor = .clear
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        row.wantsLayer = true
        row.layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.92).cgColor
        row.layer?.cornerRadius = 12
        p.contentView = row
        let area = (NSScreen.underMouse ?? NSScreen.screens[0]).visibleFrame
        p.setFrameOrigin(CGPoint(x: area.midX - size.width / 2, y: area.minY + 60))
        p.orderFrontRegardless()
        panel = p
        DispatchQueue.main.asyncAfter(deadline: .now() + (seconds ?? (detail.isEmpty ? 1.6 : 3))) { [weak p] in
            guard let p, p === panel else { return }
            p.orderOut(nil)
            panel = nil
        }
    }

    static func hide() {
        panel?.orderOut(nil)
        panel = nil
    }

    static func error(_ title: String, _ error: Error? = nil) {
        show(title, detail: error?.localizedDescription ?? "", symbol: "exclamationmark.triangle.fill")
    }
}
