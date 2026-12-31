import AppKit

/// Черта между кнопками.
final class Divider: NSView, Scalable {
    private lazy var size = ScalableSize(self, 1, 18)

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0, alpha: 0.15).cgColor
        resize(1)
    }

    required init?(coder: NSCoder) { fatalError() }

    func resize(_ k: CGFloat) { size.resize(k) }
}

/// Строка выпадашки: подпись, ползунок и значение.
final class SliderRow: NSStackView, Scalable {
    private let name: NSTextField
    private let number = NSTextField(labelWithString: "")
    private let sizes: [ScalableSize]
    private let onChange: (Double) -> Void
    let slider: NSSlider

    init(_ title: String, tip: String, range: ClosedRange<Double>, onChange: @escaping (Double) -> Void) {
        self.onChange = onChange
        name = NSTextField(labelWithString: title)
        slider = NSSlider(value: range.lowerBound, minValue: range.lowerBound, maxValue: range.upperBound, target: nil, action: nil)
        sizes = [ScalableSize(name, 60), ScalableSize(slider, 112), ScalableSize(number, 40)]
        super.init(frame: .zero)
        slider.toolTip = tip
        slider.target = self
        slider.action = #selector(change)
        number.alignment = .right
        [name, slider, number].forEach(addArrangedSubview)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func change() { onChange(slider.doubleValue) }

    func show(_ value: Double, _ text: String) {
        slider.doubleValue = value
        number.stringValue = text
    }

    func resize(_ k: CGFloat) {
        sizes.forEach { $0.resize(k) }
        spacing = (4 * k).rounded()
        slider.controlSize = k < 1.4 ? .small : .regular
        name.font = .systemFont(ofSize: 12 * k, weight: .medium)
        number.font = .monospacedDigitSystemFont(ofSize: 12 * k, weight: .bold)
    }
}

/// Строка выпадашки с галочкой.
final class CheckRow: HoverButton, Scalable {
    private let glow = CALayer()
    private let onChange: (Bool) -> Void

    init(_ title: String, tip: String, onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        super.init(tip: tip)
        setButtonType(.switch)
        self.title = title
        layer?.addSublayer(glow)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func click() { onChange(state == .on) }

    override func paint() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glow.frame = bounds.insetBy(dx: -5, dy: -3)
        glow.backgroundColor = NSColor(white: 0, alpha: hover.shade).cgColor
        CATransaction.commit()
    }

    func resize(_ k: CGFloat) {
        glow.cornerRadius = 5 * k
        controlSize = k < 1.4 ? .regular : .large
        font = .systemFont(ofSize: 12 * k, weight: .medium)
    }
}
