import AppKit

/// Окно с готовой картинкой (длинный скриншот): те же инструменты, но с прокруткой.
final class DocumentWindow: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let canvas: Canvas
    private let bar: Toolbar
    private let scroll = NSScrollView()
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
        window.delegate = self
        let root = NSView(frame: CGRect(origin: .zero, size: content))
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.backgroundColor = .underPageBackgroundColor
        scroll.documentView = canvas
        for v in [bar.tools, bar.actions, bar.palette] { v.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin] }
        root.addSubview(scroll)
        bar.add(to: root)
        window.contentView = root
        layoutBars()
        bar.onResize = { [weak self] in self?.layoutBars() }
        canvas.onStateChange = { [weak bar] in bar?.refresh() }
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

    /// Панели сверху по центру, картинка занимает остальное.
    private func layoutBars() {
        guard let size = window.contentView?.bounds.size else { return }
        let tools = bar.tools.frame.size, width = tools.width + 8 + bar.actions.frame.width
        window.contentMinSize = CGSize(width: width + 20, height: 240)
        if size.width < width + 20 {
            window.setContentSize(CGSize(width: width + 20, height: size.height))
            return layoutBars()
        }
        let x = ((size.width - width) / 2).rounded(), y = size.height - tools.height - 8
        bar.tools.setFrameOrigin(CGPoint(x: x, y: y))
        bar.actions.setFrameOrigin(CGPoint(x: x + tools.width + 8, y: y))
        scroll.frame = CGRect(x: 0, y: 0, width: size.width, height: y - 8)
    }

    func windowWillClose(_ notification: Notification) {
        Toolbar.closeColorPanel()
        onClose(self)
    }
}
