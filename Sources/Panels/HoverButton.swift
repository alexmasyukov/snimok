import AppKit

/// Кнопка панели: подсвечивается под мышью, темнеет при нажатии и не отбирает клавиатуру у холста.
class HoverButton: NSButton {
    private(set) lazy var hover = Hover(self) { [weak self] in self?.paint() }

    init(tip: String) {
        super.init(frame: .zero)
        toolTip = tip
        refusesFirstResponder = true
        wantsLayer = true
        target = self
        action = #selector(click)
        _ = hover // зона слежения нужна сразу, а не с первого наведения
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Наведение или нажатие изменилось.
    func paint() {}
    @objc func click() {}

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func viewDidHide() { super.viewDidHide(); hover.sync() }
    override func mouseDown(with event: NSEvent) { hover.press { super.mouseDown(with: event) } }
}
