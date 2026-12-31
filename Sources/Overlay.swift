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
    init(screens: [NSScreen], mode: CanvasMode, hint: String, selectAllOn full: NSScreen? = nil, visible: Bool = true,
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
            panel.ignoresMouseEvents = false // ловим мышь и там, где окно полностью прозрачное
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
                canvas.onSelectionChange = { [weak self, unowned canvas] in self?.placeToolbar(for: canvas) }
                canvas.onStateChange = { [weak self, unowned canvas] in self?.toolbars[ObjectIdentifier(canvas)]?.refresh() }
            }
            panels.append(panel)
            canvases.append(canvas)
        }
        guard visible else { return }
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

    /// Собирает невидимый оверлей с панелями, чтобы первый настоящий не ждал загрузки значков и шрифтов.
    static func warmUp() {
        guard let screen = NSScreen.screens.first else { return }
        let overlay = Overlay(screens: [screen], mode: .edit, hint: "Подготовка", visible: false) { _, _, _ in }
        overlay.prepareToolbars()
        overlay.panels.forEach {
            $0.contentView?.layoutSubtreeIfNeeded()
            $0.displayIfNeeded()
        }
        overlay.close()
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

    private func toolbar(for canvas: Canvas) -> Toolbar {
        let key = ObjectIdentifier(canvas)
        if let ready = toolbars[key] { return ready }
        let bar = Toolbar(canvas: canvas)
        bar.hide()
        bar.onResize = { [weak self, unowned canvas] in self?.placeToolbar(for: canvas) }
        canvas.superview.map(bar.add)
        toolbars[key] = bar
        return bar
    }

    /// Готовит панели заранее, пока пользователь тянет область.
    func prepareToolbars() {
        for canvas in canvases where canvas.mode == .edit { _ = toolbar(for: canvas) }
    }

    private func placeToolbar(for canvas: Canvas) {
        let key = ObjectIdentifier(canvas)
        guard let sel = canvas.selection, !canvas.isSelecting else {
            toolbars[key]?.hide()
            return
        }
        let bar = toolbar(for: canvas)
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
