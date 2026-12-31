import AppKit

/// Скриншот с прокруткой: рамка вокруг области, пользователь крутит сам, кадры склеиваются на ходу.
final class ScrollCapture {
    private let screen: NSScreen
    private let rect: CGRect // точки от левого верхнего угла экрана
    private let stitcher = Stitcher()
    private var frame: NSPanel?
    private var controls: KeyPanel?
    private let status = NSTextField(labelWithString: "Прокручивай содержимое вниз")
    private var task: Task<Void, Never>?
    private let onFinish: (CGImage?) -> Void
    private var finished = false

    init(screen: NSScreen, rect: CGRect, onFinish: @escaping (CGImage?) -> Void) {
        self.screen = screen
        self.rect = rect
        self.onFinish = onFinish
        showFrame()
        showControls()
        task = Task { [weak self] in await self?.loop() }
    }

    private func loop() async {
        var failures = 0
        while !Task.isCancelled {
            do {
                let image = try await Capture.image(of: screen, rect: rect, hidingSelf: true)
                let stitcher = self.stitcher
                let step = await Task.detached(priority: .userInitiated) { stitcher.add(image) }.value
                failures = 0
                await MainActor.run { self.show(step) }
            } catch {
                failures += 1
                if failures > 5 {
                    await MainActor.run {
                        Toast.error("Съёмка прервалась", error)
                        self.finish(save: true)
                    }
                    return
                }
            }
            try? await Task.sleep(for: .milliseconds(60))
        }
    }

    private func show(_ step: Stitcher.Step) {
        guard !finished else { return }
        if stitcher.totalHeight >= Stitcher.maxHeight { return finish(save: true) }
        switch step {
        case .lost:
            status.stringValue = "Слишком быстро: вернись немного назад"
            status.textColor = .systemOrange
        case .moved:
            status.stringValue = "Снято \(stitcher.totalHeight) px по высоте"
            status.textColor = .white
        case .first, .same: break
        }
    }

    func finish(save: Bool) {
        guard !finished else { return }
        finished = true
        let running = task
        running?.cancel()
        frame?.orderOut(nil)
        controls?.orderOut(nil)
        Task { @MainActor in
            await running?.value // последний кадр ещё может склеиваться
            onFinish(save ? stitcher.result() : nil)
        }
    }

    private func showFrame() {
        let line: CGFloat = 2
        let r = CGRect(x: screen.frame.minX + rect.minX, y: screen.frame.maxY - rect.maxY,
                       width: rect.width, height: rect.height).insetBy(dx: -line, dy: -line)
        let p = NSPanel(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .popUpMenu
        p.isOpaque = false
        p.backgroundColor = .clear
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let v = NSView(frame: CGRect(origin: .zero, size: r.size))
        v.wantsLayer = true
        v.layer?.borderColor = NSColor.controlAccentColor.cgColor
        v.layer?.borderWidth = line
        p.contentView = v
        p.orderFrontRegardless()
        frame = p
    }

    private func showControls() {
        status.textColor = .white
        status.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        status.widthAnchor.constraint(equalToConstant: 280).isActive = true
        let done = NSButton(title: "Готово", target: self, action: #selector(doneTap))
        done.keyEquivalent = "\r"
        let cancel = NSButton(title: "Отмена", target: self, action: #selector(cancelTap))
        cancel.keyEquivalent = "\u{1b}"
        let row = NSStackView(views: [status, cancel, done])
        row.spacing = 8
        row.edgeInsets = NSEdgeInsets(top: 10, left: 14, bottom: 10, right: 12)
        row.appearance = NSAppearance(named: .darkAqua)
        row.wantsLayer = true
        row.layer?.backgroundColor = NSColor(white: 0.1, alpha: 0.95).cgColor
        row.layer?.cornerRadius = 10
        let size = row.fittingSize
        let p = KeyPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false)
        p.level = .popUpMenu
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = row
        let o = Overlay.toolbarOrigin(selection: rect, bar: size, screen: screen.frame.size)
        p.setFrameOrigin(CGPoint(x: screen.frame.minX + o.x, y: screen.frame.minY + o.y))
        p.orderFrontRegardless()
        p.makeKey()
        controls = p
    }

    @objc private func doneTap() { finish(save: true) }
    @objc private func cancelTap() { finish(save: false) }
}
