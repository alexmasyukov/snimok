import AppKit

/// Короткое сообщение внизу экрана.
enum Toast {
    private static var panel: NSPanel?

    static func show(_ title: String, detail: String = "", symbol: String = "checkmark.circle.fill",
                     seconds: Double? = nil) {
        panel?.orderOut(nil)
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        icon.contentTintColor = .white
        icon.symbolConfiguration = .init(pointSize: 18, weight: .medium)
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = .white
        let column = NSStackView(views: [label])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 2
        if !detail.isEmpty {
            let d = NSTextField(wrappingLabelWithString: String(detail.prefix(300)))
            d.isSelectable = false
            d.font = .systemFont(ofSize: 12)
            d.textColor = NSColor(white: 1, alpha: 0.8)
            d.maximumNumberOfLines = 4
            d.preferredMaxLayoutWidth = 360
            d.lineBreakMode = .byTruncatingTail
            d.cell?.truncatesLastVisibleLine = true
            column.addArrangedSubview(d)
        }
        let row = NSStackView(views: [icon, column])
        row.spacing = 10
        row.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 12, right: 18)
        let size = row.fittingSize
        let p = NSPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.level = .popUpMenu
        p.isOpaque = false
        p.backgroundColor = .clear
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        row.wantsLayer = true
        row.layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.92).cgColor
        row.layer?.cornerRadius = 12
        p.contentView = row
        let area = (NSScreen.underMouse ?? NSScreen.screens[0]).visibleFrame
        p.setFrameOrigin(CGPoint(x: area.midX - size.width / 2, y: area.minY + 60))
        p.orderFrontRegardless()
        panel = p
        DispatchQueue.main.asyncAfter(deadline: .now() + (seconds ?? (detail.isEmpty ? 1.6 : 3))) { [weak p] in
            guard let p, p === panel else { return }
            p.orderOut(nil)
            panel = nil
        }
    }

    static func hide() {
        panel?.orderOut(nil)
        panel = nil
    }

    static func error(_ title: String, _ error: Error? = nil) {
        show(title, detail: error?.localizedDescription ?? "", symbol: "exclamationmark.triangle.fill")
    }
}
