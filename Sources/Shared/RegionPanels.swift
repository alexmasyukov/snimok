import AppKit

/// Рамка вокруг снимаемой области и панелька с состоянием и кнопками рядом с ней.
@MainActor
final class RegionPanels {
    let controls: FloatingPanel
    private let outline: FloatingPanel?
    private let label: NSTextField

    var status: String {
        get { label.stringValue }
        set { label.stringValue = newValue }
    }
    var isWarning = false { didSet { label.textColor = isWarning ? .systemOrange : .white } }

    /// Без `area` снимается весь экран, и рамки нет. Под текст отводится ровно `width`, чтобы панелька не дёргалась.
    init(screen: NSScreen, area: CGRect?, color: NSColor, icon: NSView? = nil, text: String, width: CGFloat, buttons: [NSButton]) {
        label = NSTextField(labelWithString: text)
        label.textColor = .white
        label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        label.widthAnchor.constraint(equalToConstant: width).isActive = true
        let row = NSStackView(views: [icon, label].compactMap { $0 } + buttons)
        row.spacing = 8
        row.edgeInsets = NSEdgeInsets(top: 10, left: 14, bottom: 10, right: 12)
        row.appearance = NSAppearance(named: .darkAqua)
        row.wantsLayer = true
        row.layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.95).cgColor
        row.layer?.cornerRadius = 10
        let bar = CGRect(origin: Self.place(row.fittingSize, near: area, in: screen.frame.size), size: row.fittingSize)
        controls = FloatingPanel(frame: screen.global(bar), content: row)
        // Панельку можно отодвинуть, если она что-то закрыла. Клавиатуру она сама не забирает.
        controls.isMovableByWindowBackground = true
        controls.becomesKeyOnlyIfNeeded = true
        outline = area.map { Self.outline(screen.global($0), color) }
        outline?.orderFrontRegardless()
        controls.orderFrontRegardless()
    }

    func close() {
        outline?.orderOut(nil)
        controls.orderOut(nil)
    }

    private static func outline(_ frame: CGRect, _ color: NSColor) -> FloatingPanel {
        let line: CGFloat = 2
        let view = NSView()
        view.wantsLayer = true
        view.layer?.borderColor = color.cgColor
        view.layer?.borderWidth = line
        return FloatingPanel(frame: frame.insetBy(dx: -line, dy: -line), content: view, clickThrough: true)
    }

    /// Под областью, если не влезает — над ней, иначе внутри снизу. Координаты от левого верхнего угла экрана.
    static func place(_ bar: CGSize, near area: CGRect?, in screen: CGSize) -> CGPoint {
        let gap: CGFloat = 10, menuBar: CGFloat = 34, dock: CGFloat = 70
        let area = area ?? CGRect(origin: .zero, size: screen)
        let x = min(max(area.maxX - bar.width, gap), screen.width - bar.width - gap)
        if area.maxY + gap + bar.height + gap <= screen.height { return CGPoint(x: x, y: area.maxY + gap) }
        if area.minY - gap - bar.height >= menuBar { return CGPoint(x: x, y: area.minY - gap - bar.height) }
        let bottom = min(area.maxY, screen.height) - (area.maxY > screen.height - 90 ? dock : 0)
        return CGPoint(x: x, y: bottom - gap - bar.height)
    }
}
