import AppKit

/// Окно с готовой картинкой (длинный скриншот): те же инструменты, но с прокруткой.
@MainActor
final class DocumentWindow: NSObject, NSWindowDelegate {
    /// Окна живут, пока открыты.
    private(set) static var opened: [DocumentWindow] = []

    let window: NSWindow
    private let canvas: Canvas
    private let bar: Toolbar
    private let scroll = NSScrollView()

    static func open(_ image: CGImage, scale: CGFloat) {
        let document = DocumentWindow(image, scale: scale)
        opened.append(document)
        document.window.comeForward()
        document.window.makeFirstResponder(document.canvas)
    }

    private init(_ image: CGImage, scale: CGFloat) {
        let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        canvas = Canvas(image: image, size: size, scale: scale, mode: .document)
        canvas.useLastStyle()
        bar = Toolbar(canvas: canvas, verticalActions: false)
        let barSize = Self.size(of: bar), screen = NSScreen.current.visibleFrame.size
        let content = CGSize(width: min(max(size.width, barSize.width), screen.width * 0.9),
                             height: min(size.height + barSize.height, screen.height * 0.85))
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
        for v in bar.all { v.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin] }
        root.addSubview(scroll)
        bar.add(to: root)
        window.contentView = root
        layoutBars()
        bar.onResize = { [weak self] in self?.layoutBars() }
        canvas.onStateChange = { [weak bar] in bar?.refresh() }
        canvas.onCommand = { [weak self] in self?.handle($0, scale: scale) }
        canvas.scroll(.zero)
        window.center()
    }

    private func handle(_ command: CanvasCommand, scale: CGFloat) {
        switch command {
        case .cancel: window.close()
        case .ocr: canvas.croppedBase().map(TextFlow.copyText)
        case .copy, .save, .saveAs: canvas.render().map { Exporter.export($0, scale: scale, command) }
        case .picked: break
        }
    }

    /// Место под обе панели вместе с полями.
    private static func size(of bar: Toolbar) -> CGSize {
        CGSize(width: bar.tools.frame.width + 8 + bar.actions.frame.width + 20, height: bar.tools.frame.height + 16)
    }

    /// Панели сверху по центру, картинка занимает остальное.
    private func layoutBars() {
        guard let content = window.contentView?.bounds.size else { return }
        let needed = Self.size(of: bar)
        window.contentMinSize = CGSize(width: needed.width, height: 240)
        if content.width < needed.width {
            window.setContentSize(CGSize(width: needed.width, height: content.height))
            return layoutBars()
        }
        let x = ((content.width - needed.width) / 2).rounded() + 10, y = content.height - needed.height + 8
        bar.tools.setFrameOrigin(CGPoint(x: x, y: y))
        bar.actions.setFrameOrigin(CGPoint(x: x + bar.tools.frame.width + 8, y: y))
        scroll.frame = CGRect(x: 0, y: 0, width: content.width, height: y - 8)
    }

    func windowWillClose(_ notification: Notification) {
        Toolbar.closeColorPanel()
        Self.opened.removeAll { $0 === self }
    }
}
