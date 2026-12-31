import AppKit
import CoreMedia

/// Идущая запись: рамка, панелька с временем и кнопкой «Стоп». Сами кадры пишет `ScreenStream`.
@MainActor
final class Recorder {
    private let hud: RegionPanels
    private let onFinish: (Result<URL, Error>, _ interrupted: Error?) -> Void
    private var opening: Task<ScreenStream, Error>?
    private var timer: Timer?
    private var began = Date()
    private var finished = false
    /// Экран не гаснет, пока идёт запись.
    private let awake = ProcessInfo.processInfo.beginActivity(
        options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Идёт запись видео")

    /// Без `area` пишется весь экран.
    init(screen: NSScreen, area: CGRect?, options: VideoOptions, folder: URL,
         onFinish: @escaping (Result<URL, Error>, _ interrupted: Error?) -> Void) {
        self.onFinish = onFinish
        var stop: () -> Void = {}
        hud = Self.panels(screen, area) { stop() }
        stop = { [weak self] in self?.finish() }
        let opening = Task { [weak self] in
            try await ScreenStream.open(screen: screen, area: area ?? CGRect(origin: .zero, size: screen.frame.size),
                                        options: options, folder: folder) { self?.finish($0) }
        }
        self.opening = opening
        Task { [weak self] in
            do {
                _ = try await opening.value
                self?.startClock()
            } catch { self?.finish(error) }
        }
    }

    /// `error` — запись остановили не мы. Всё снятое до этого сохраняется.
    func finish(_ error: Error? = nil) {
        guard !finished, let opening else { return }
        finished = true
        let end = CMClockGetTime(CMClockGetHostTimeClock())
        timer?.invalidate()
        hud.close()
        Task {
            let result: Result<URL, Error>
            do { result = .success(try await opening.value.finish(at: end)) } catch let failure { result = .failure(error ?? failure) }
            ProcessInfo.processInfo.endActivity(awake)
            onFinish(result, error)
        }
    }

    private func startClock() {
        guard !finished else { return }
        began = Date()
        showTime()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.showTime() }
        }
        RunLoop.main.add(timer, forMode: .common) // время идёт и при открытом меню
        self.timer = timer
    }

    private func showTime() { hud.status = Self.clock(Date().timeIntervalSince(began)) }

    static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(seconds)
        return s < 3600 ? String(format: "%d:%02d", s / 60, s % 60) : String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }

    static func panels(_ screen: NSScreen, _ area: CGRect?, onStop: @escaping () -> Void) -> RegionPanels {
        let dot = NSImageView(image: NSImage(systemSymbolName: "record.circle.fill", accessibilityDescription: "Запись") ?? NSImage())
        dot.contentTintColor = .systemRed
        return RegionPanels(screen: screen, area: area, color: .systemRed, icon: dot, text: "Запускаю…", width: 84,
                            buttons: [ActionButton("Стоп", onClick: onStop)])
    }
}
