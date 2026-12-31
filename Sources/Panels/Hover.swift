import AppKit

/// Следит за мышью над деталью панели и говорит, когда её перекрасить.
@MainActor
final class Hover: NSObject {
    /// Под мышью всегда одна деталь: если macOS не прислала «мышь ушла», прошлую погасит следующая.
    private static weak var current: Hover?
    private unowned let view: NSView
    private let onChange: () -> Void
    private(set) var isOver = false { didSet { if isOver != oldValue { onChange() } } }
    var isDown = false { didSet { if isDown != oldValue { onChange() } } }

    init(_ view: NSView, onChange: @escaping () -> Void) {
        self.view = view
        self.onChange = onChange
        super.init()
        view.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                            owner: self, userInfo: nil))
    }

    /// Насколько затемнить фон: наведение, нажатие.
    var shade: CGFloat { isDown ? 0.2 : isOver ? 0.1 : 0 }

    @objc func mouseEntered(_ event: NSEvent) { enter() }
    @objc func mouseExited(_ event: NSEvent) { isOver = false }

    /// Сверяется с настоящим положением мыши: после меню, нажатия или когда панель спряталась.
    func sync() {
        isDown = false
        guard let window = view.window, !view.isHiddenOrHasHiddenAncestor,
              view.bounds.contains(view.convert(window.mouseLocationOutsideOfEventStream, from: nil)) else {
            isOver = false
            return
        }
        enter()
    }

    /// `track` возвращается, когда кнопку отпустили или закрылось её меню.
    func press(_ track: () -> Void) {
        isDown = true
        track()
        sync()
    }

    private func enter() {
        if Self.current !== self { Self.current?.isOver = false }
        Self.current = self
        isOver = true
    }
}
