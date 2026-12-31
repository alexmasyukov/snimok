import AppKit

/// Короткое сообщение у края экрана, место выбирается в настройках.
enum Toast {
    enum Place: String, CaseIterable {
        case topLeft, top, topRight, left, right, bottomLeft, bottom, bottomRight

        /// Доля ширины и высоты: 0 — слева и сверху, 1 — справа и снизу.
        var unit: CGPoint {
            switch self {
            case .topLeft: CGPoint(x: 0, y: 0)
            case .top: CGPoint(x: 0.5, y: 0)
            case .topRight: CGPoint(x: 1, y: 0)
            case .left: CGPoint(x: 0, y: 0.5)
            case .right: CGPoint(x: 1, y: 0.5)
            case .bottomLeft: CGPoint(x: 0, y: 1)
            case .bottom: CGPoint(x: 0.5, y: 1)
            case .bottomRight: CGPoint(x: 1, y: 1)
            }
        }

        var title: String {
            switch self {
            case .topLeft: "Слева сверху"
            case .top: "Сверху"
            case .topRight: "Справа сверху"
            case .left: "Слева"
            case .right: "Справа"
            case .bottomLeft: "Слева снизу"
            case .bottom: "Снизу"
            case .bottomRight: "Справа снизу"
            }
        }

        /// Левый нижний угол сообщения в координатах экрана (y вверх).
        func origin(_ size: CGSize, in area: CGRect) -> CGPoint {
            let free = area.insetBy(dx: 24, dy: 24)
            return CGPoint(x: (free.minX + (free.width - size.width) * unit.x).rounded(),
                           y: (free.minY + (free.height - size.height) * (1 - unit.y)).rounded())
        }
    }

    private static var panel: NSPanel?
    static var frame: CGRect? { panel?.frame }
    private(set) static var text = ""
    static let previewText = "Уведомления будут здесь"

    /// Пока открыты настройки, на выбранном месте постоянно висит пример.
    static var isPreviewing = false {
        didSet { isPreviewing ? showPreview() : hide() }
    }

    static func showPreview() { show(previewText, seconds: .infinity) }

    /// Возвращает пример после съёмки, если его место не занято настоящим сообщением.
    static func resumePreview() { if isPreviewing, panel == nil { showPreview() } }

    static func show(_ title: String, detail: String = "", symbol: String = "checkmark.circle.fill",
                     seconds: Double? = nil) {
        panel?.orderOut(nil)
        text = title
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
        p.setFrameOrigin(Settings.shared.toastPlace.origin(size, in: area))
        p.orderFrontRegardless()
        panel = p
        let life = seconds ?? (detail.isEmpty ? 1.6 : 3)
        guard life.isFinite else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + life) { [weak p] in
            guard let p, p === panel else { return }
            hide()
            resumePreview()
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
