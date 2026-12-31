import AppKit

/// Скриншот с прокруткой: рамка вокруг области, пользователь крутит сам, кадры склеиваются на ходу.
final class ScrollCapture {
    private let screen: NSScreen
    private let rect: CGRect // точки от левого верхнего угла экрана
    private let stitcher = Stitcher()
    private var frame: FloatingPanel?
    private var controls: FloatingPanel?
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
        let v = NSView(frame: CGRect(origin: .zero, size: r.size))
        v.wantsLayer = true
        v.layer?.borderColor = NSColor.controlAccentColor.cgColor
        v.layer?.borderWidth = line
        let p = FloatingPanel(frame: r, content: v, clickThrough: true)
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
        let o = Self.controlsOrigin(selection: rect, bar: size, screen: screen.frame.size)
        let p = FloatingPanel(frame: CGRect(origin: CGPoint(x: screen.frame.minX + o.x, y: screen.frame.minY + o.y), size: size), content: row)
        p.orderFrontRegardless()
        p.makeKey()
        controls = p
    }

    /// Под областью, если не влезает — над ней, иначе внутри снизу. Результат в координатах снизу вверх.
    private static func controlsOrigin(selection: CGRect, bar: CGSize, screen: CGSize) -> CGPoint {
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

    @objc private func doneTap() { finish(save: true) }
    @objc private func cancelTap() { finish(save: false) }
}
