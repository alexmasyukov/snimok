import AppKit

/// Скриншот с прокруткой: рамка вокруг области, пользователь крутит сам, кадры склеиваются на ходу.
final class ScrollCapture {
    private let screen: NSScreen
    private let rect: CGRect // точки от левого верхнего угла экрана
    private let stitcher = Stitcher()
    private var region: RegionPanels?
    private let status = NSTextField(labelWithString: "Прокручивай содержимое вниз")
    private var task: Task<Void, Never>?
    private let onFinish: (CGImage?) -> Void
    private var finished = false

    init(screen: NSScreen, rect: CGRect, onFinish: @escaping (CGImage?) -> Void) {
        self.screen = screen
        self.rect = rect
        self.onFinish = onFinish
        showRegion()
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
        region?.close()
        Task { @MainActor in
            await running?.value // последний кадр ещё может склеиваться
            onFinish(save ? stitcher.result() : nil)
        }
    }

    private func showRegion() {
        let done = NSButton(title: "Готово", target: self, action: #selector(doneTap))
        done.keyEquivalent = "\r"
        let cancel = NSButton(title: "Отмена", target: self, action: #selector(cancelTap))
        cancel.keyEquivalent = "\u{1b}"
        region = RegionPanels(screen: screen, rect: rect, color: .controlAccentColor, status: status, width: 280,
                              views: [status, cancel, done])
        region?.controls.makeKey()
    }

    @objc private func doneTap() { finish(save: true) }
    @objc private func cancelTap() { finish(save: false) }
}
