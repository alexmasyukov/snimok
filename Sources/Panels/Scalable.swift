import AppKit

/// Деталь панели, размер которой настраивает пользователь.
protocol Scalable: NSView {
    func resize(_ k: CGFloat)
}

/// Стороны вида, которые растут вместе с панелью.
@MainActor
struct ScalableSize {
    private let width: NSLayoutConstraint
    private let height: NSLayoutConstraint?
    private let base: CGSize

    init(_ view: NSView, _ w: CGFloat, _ h: CGFloat? = nil) {
        base = CGSize(width: w, height: h ?? 0)
        width = view.widthAnchor.constraint(equalToConstant: w)
        height = h.map { view.heightAnchor.constraint(equalToConstant: $0) }
        width.isActive = true
        height?.isActive = true
    }

    func resize(_ k: CGFloat) {
        width.constant = max(1, (base.width * k).rounded())
        height?.constant = (base.height * k).rounded()
    }
}
