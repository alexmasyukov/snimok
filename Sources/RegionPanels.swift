import AppKit

/// Рамка вокруг снимаемой области и панелька с состоянием и кнопками рядом с ней.
final class RegionPanels {
    private var frame: FloatingPanel?
    let controls: FloatingPanel

    /// Без `color` рамки нет: снимается весь экран.
    init(screen: NSScreen, rect: CGRect, color: NSColor?, status: NSTextField, width: CGFloat, views: [NSView]) {
        status.textColor = .white
        status.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        status.widthAnchor.constraint(equalToConstant: width).isActive = true
        let row = NSStackView(views: views)
        row.spacing = 8
        row.edgeInsets = NSEdgeInsets(top: 10, left: 14, bottom: 10, right: 12)
        row.appearance = NSAppearance(named: .darkAqua)
        row.wantsLayer = true
        row.layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.95).cgColor
        row.layer?.cornerRadius = 10
        let size = row.fittingSize
        let o = Self.origin(selection: rect, bar: size, screen: screen.frame.size)
        controls = FloatingPanel(frame: CGRect(origin: CGPoint(x: screen.frame.minX + o.x, y: screen.frame.minY + o.y), size: size), content: row)
        // Панельку можно отодвинуть, если она что-то закрыла. Клавиатуру она сама не забирает.
        controls.isMovableByWindowBackground = true
        controls.becomesKeyOnlyIfNeeded = true
        if let color { frame = Self.outline(screen, rect, color) }
        controls.orderFrontRegardless()
    }

    func close() {
        frame?.orderOut(nil)
        controls.orderOut(nil)
    }

    private static func outline(_ screen: NSScreen, _ rect: CGRect, _ color: NSColor) -> FloatingPanel {
        let line: CGFloat = 2
        let r = CGRect(x: screen.frame.minX + rect.minX, y: screen.frame.maxY - rect.maxY,
                       width: rect.width, height: rect.height).insetBy(dx: -line, dy: -line)
        let view = NSView(frame: CGRect(origin: .zero, size: r.size))
        view.wantsLayer = true
        view.layer?.borderColor = color.cgColor
        view.layer?.borderWidth = line
        let panel = FloatingPanel(frame: r, content: view, clickThrough: true)
        panel.orderFrontRegardless()
        return panel
    }

    /// Под областью, если не влезает — над ней, иначе внутри снизу. Результат в координатах снизу вверх.
    private static func origin(selection: CGRect, bar: CGSize, screen: CGSize) -> CGPoint {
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
