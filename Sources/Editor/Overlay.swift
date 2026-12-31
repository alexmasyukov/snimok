import AppKit

/// Затемнение поверх всех экранов: выбор области и редактор прямо на месте.
@MainActor
final class Overlay {
    /// Всё, что относится к одному экрану.
    @MainActor
    private final class Pane {
        let screen: NSScreen
        let panel: FloatingPanel
        let canvas: Canvas
        /// Панели редактора собираются, когда понадобятся.
        lazy var toolbar: Toolbar = {
            let bar = Toolbar(canvas: canvas)
            bar.hide()
            bar.onResize = { [weak self] in self?.placeToolbar() }
            if let root = canvas.superview { bar.add(to: root) }
            isToolbarReady = true
            return bar
        }()
        private(set) var isToolbarReady = false

        init(screen: NSScreen, mode: CanvasMode, hint: String) {
            self.screen = screen
            panel = FloatingPanel(frame: screen.frame)
            // Чуть ниже меню, чтобы выпадашки открывались поверх.
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
            panel.collectionBehavior.insert(.stationary)
            panel.animationBehavior = .none
            panel.hasShadow = false
            panel.ignoresMouseEvents = false // ловим мышь и там, где окно полностью прозрачное
            panel.acceptsMouseMovedEvents = true
            canvas = Canvas(image: nil, size: screen.frame.size, scale: screen.backingScaleFactor, mode: mode, hint: hint)
            canvas.useLastStyle()
            let root = NSView(frame: canvas.frame)
            root.addSubview(canvas)
            panel.contentView = root
            guard mode == .edit else { return }
            canvas.onSelectionChange = { [weak self] in self?.placeToolbar() }
            canvas.onStateChange = { [weak self] in
                guard let self, isToolbarReady else { return }
                toolbar.refresh()
            }
        }

        private func placeToolbar() {
            if let selection = canvas.selection, !canvas.isSelecting {
                toolbar.place(around: selection, in: canvas.bounds.size)
            } else if isToolbarReady {
                toolbar.hide()
            }
        }
    }

    private var panes: [Pane] = []
    private var pending: (command: CanvasCommand, pane: Pane)?
    private let onCommand: (CanvasCommand, Canvas, NSScreen) -> Void

    /// Показывается сразу, прозрачным. Снимки приходят потом через `load`.
    init(screens: [NSScreen], mode: CanvasMode, hint: String, selectAllOn full: NSScreen? = nil, visible: Bool = true,
         onCommand: @escaping (CanvasCommand, Canvas, NSScreen) -> Void) {
        self.onCommand = onCommand
        panes = screens.map { Pane(screen: $0, mode: mode, hint: hint) }
        for pane in panes {
            pane.canvas.onCommand = { [weak self, unowned pane] in self?.handle($0, pane) }
            pane.canvas.onSelectionStart = { [weak self, unowned pane] in
                self?.panes.filter { $0 !== pane }.forEach { $0.canvas.clearSelection() }
                pane.panel.makeKey()
            }
        }
        guard visible else { return }
        let mouse = NSScreen.underMouse
        for pane in panes {
            pane.panel.orderFrontRegardless()
            if pane.screen == mouse || panes.count == 1 {
                pane.panel.makeKey()
                pane.panel.makeFirstResponder(pane.canvas)
            }
        }
        if let full { panes.first { $0.screen == full }?.canvas.selectAllArea() }
    }

    /// Собирает невидимый оверлей с панелями, чтобы первый настоящий не ждал загрузки значков и шрифтов.
    static func warmUp() {
        guard let screen = NSScreen.screens.first else { return }
        let overlay = Overlay(screens: [screen], mode: .edit, hint: "Подготовка", visible: false) { _, _, _ in }
        overlay.prepareToolbars()
        for pane in overlay.panes {
            pane.panel.contentView?.layoutSubtreeIfNeeded()
            pane.panel.displayIfNeeded()
        }
        overlay.close()
    }

    var windowIDs: Set<CGWindowID> { Set(panes.map { CGWindowID($0.panel.windowNumber) }) }

    /// Снимает все экраны под оверлеем одновременно.
    func load() async throws {
        let own = Capture.OwnWindows.hiding(windowIDs)
        let shots = panes.map { pane in
            Task {
                pane.canvas.image = try await Capture.image(of: pane.screen, own: own)
                runPending(on: pane)
            }
        }
        for shot in shots { try await shot.value }
    }

    /// Если область выбрана раньше, чем готов снимок, команда ждёт его.
    private func handle(_ command: CanvasCommand, _ pane: Pane) {
        if pane.canvas.image == nil, command != .cancel {
            pending = (command, pane)
        } else {
            onCommand(command, pane.canvas, pane.screen)
        }
    }

    private func runPending(on pane: Pane) {
        guard let pending, pending.pane === pane else { return }
        self.pending = nil
        onCommand(pending.command, pane.canvas, pane.screen)
    }

    func close() {
        pending = nil
        Toolbar.closeColorPanel()
        panes.forEach { $0.panel.orderOut(nil) }
        panes = []
        NSCursor.arrow.set()
    }

    /// Готовит панели заранее, пока пользователь тянет область.
    func prepareToolbars() {
        for pane in panes where pane.canvas.mode == .edit { _ = pane.toolbar }
    }
}
