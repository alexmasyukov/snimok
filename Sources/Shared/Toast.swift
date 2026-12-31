import AppKit

/// Короткое сообщение у края экрана, место выбирается в настройках.
@MainActor
enum Toast {
    private static var panel: FloatingPanel?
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
        let row = content(title, detail, symbol), size = row.fittingSize
        let origin = Settings.shared.toastPlace.origin(size, in: NSScreen.current.visibleFrame)
        let shown = FloatingPanel(frame: CGRect(origin: origin, size: size), content: row, clickThrough: true)
        shown.orderFrontRegardless()
        panel = shown
        let life = seconds ?? (detail.isEmpty ? 1.6 : 3)
        guard life.isFinite else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + life) { [weak shown] in
            guard let shown, shown === panel else { return }
            hide()
            resumePreview()
        }
    }

    /// Обычно распознавание мгновенное. Если затянулось, значит, система готовит модель: говорит, чего ждать.
    static func whileSlow<T: Sendable>(_ title: String, _ work: () async throws -> T) async rethrows -> T {
        let notice = Task {
            try await Task.sleep(for: .seconds(1))
            show(title, detail: "Первый раз после установки или обновления это может занять минуту-полторы. Результат сам попадёт в буфер.",
                 symbol: "hourglass", seconds: 120)
        }
        defer { notice.cancel() }
        return try await work()
    }

    private static func content(_ title: String, _ detail: String, _ symbol: String) -> NSView {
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
        row.wantsLayer = true
        row.layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.92).cgColor
        row.layer?.cornerRadius = 12
        return row
    }

    static func hide() {
        panel?.orderOut(nil)
        panel = nil
    }

    static func error(_ title: String, _ error: Error? = nil) {
        show(title, detail: error?.localizedDescription ?? "", symbol: "exclamationmark.triangle.fill")
    }
}
