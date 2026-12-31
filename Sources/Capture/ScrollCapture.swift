import AppKit

/// Скриншот с прокруткой: рамка вокруг области, пользователь крутит сам, кадры склеиваются на ходу.
@MainActor
final class ScrollCapture {
    private let screen: NSScreen
    private let area: CGRect // точки от левого верхнего угла экрана
    private let worker = Worker()
    private let onFinish: (CGImage?) -> Void
    private var region: RegionPanels?
    private var task: Task<Void, Never>?
    private var finished = false

    /// Склейка не на главном потоке, кадры по одному.
    private actor Worker {
        private let stitcher = Stitcher()

        func add(_ image: CGImage) -> (step: Stitcher.Step, height: Int) { (stitcher.add(image), stitcher.totalHeight) }
        func result() -> CGImage? { stitcher.result() }
    }

    init(screen: NSScreen, area: CGRect, onFinish: @escaping (CGImage?) -> Void) {
        self.screen = screen
        self.area = area
        self.onFinish = onFinish
        region = RegionPanels(screen: screen, area: area, color: .controlAccentColor, text: "Прокручивай содержимое вниз", width: 280, buttons: [
            ActionButton("Отмена", key: "\u{1b}") { [weak self] in self?.finish(save: false) },
            ActionButton("Готово", key: "\r") { [weak self] in self?.finish(save: true) },
        ])
        region?.controls.makeKey()
        task = Task { [weak self] in await self?.loop() }
    }

    func finish(save: Bool) {
        guard !finished else { return }
        finished = true
        task?.cancel()
        region?.close()
        Task {
            await task?.value // последний кадр ещё может склеиваться
            onFinish(save ? await worker.result() : nil)
        }
    }

    private func loop() async {
        var failures = 0
        while !Task.isCancelled {
            // Кадр каждые 60 мс, а не с паузой 60 мс после склейки: так проще успеть за быстрой прокруткой.
            let next = ContinuousClock.now + .milliseconds(60)
            do {
                let (step, height) = await worker.add(try await Capture.image(of: screen, rect: area, own: .hidden))
                failures = 0
                show(step, height)
            } catch {
                failures += 1
                if failures > 5 {
                    Toast.error("Съёмка прервалась", error)
                    return finish(save: true)
                }
            }
            try? await Task.sleep(until: next, clock: .continuous)
        }
    }

    private func show(_ step: Stitcher.Step, _ height: Int) {
        guard !finished else { return }
        if height >= Stitcher.maxHeight { return finish(save: true) }
        switch step {
        case .lost: region?.status = "Слишком быстро: вернись немного назад"
        case .moved: region?.status = "Снято \(height) px по высоте"
        case .first, .same: return
        }
        region?.isWarning = step == .lost
    }
}
