import AppKit
import ScreenCaptureKit

/// Запись видео: область или весь экран. Рамка и панелька с временем в видео не попадают.
final class Recorder: NSObject, SCStreamOutput, SCStreamDelegate {
    private let screen: NSScreen
    private let rect: CGRect // точки от левого верхнего угла экрана
    private let options: VideoOptions
    private let folder: URL
    private let onFinish: (Result<URL, Error>, _ interrupted: Error?) -> Void
    private let queue = DispatchQueue(label: "local.snimok.video", qos: .userInitiated)
    private let status = NSTextField(labelWithString: "Запускаю…")
    private var region: RegionPanels?
    private var stream: SCStream?
    private var writer: VideoWriter?
    private var starting: Task<Void, Error>?
    private var timer: Timer?
    private var began = Date()
    private var finished = false
    /// Экран не гаснет, пока идёт запись.
    private let awake = ProcessInfo.processInfo.beginActivity(
        options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Идёт запись видео")

    /// Без `rect` пишется весь экран.
    init(screen: NSScreen, rect: CGRect?, options: VideoOptions, folder: URL,
         onFinish: @escaping (Result<URL, Error>, _ interrupted: Error?) -> Void) {
        self.screen = screen
        self.rect = rect ?? CGRect(origin: .zero, size: screen.frame.size)
        self.options = options
        self.folder = folder
        self.onFinish = onFinish
        super.init()
        region = Self.panels(screen, self.rect, framed: rect != nil, status, target: self)
        starting = Task { @MainActor [weak self] in try await self?.start() }
        Task { @MainActor [weak self] in
            do { try await self?.starting?.value } catch { self?.finish(error) }
        }
    }

    @MainActor
    private func start() async throws {
        let size = options.frameSize(points: rect.size, scale: screen.backingScaleFactor)
        let config = SCStreamConfiguration()
        config.sourceRect = rect
        config.width = Int(size.width)
        config.height = Int(size.height)
        config.scalesToFit = true
        config.captureResolution = .best
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(options.fps))
        config.queueDepth = 8
        config.pixelFormat = kCVPixelFormatType_32BGRA // щелчки система рисует только в этом формате
        config.colorSpaceName = CGColorSpace.itur_709
        config.showsCursor = options.showsCursor
        config.showMouseClicks = options.showsClicks
        config.capturesAudio = options.systemAudio
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48_000
        config.channelCount = 2
        let filter = try await Capture.withoutSelf(screen)
        let url = try Output.newFile("Запись", options.format.rawValue, in: folder)
        writer = try VideoWriter(url: url, size: size, options: options)
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        if options.systemAudio { try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue) }
        self.stream = stream
        try await stream.startCapture()
        guard !finished else { return }
        began = Date()
        tick()
        let timer = Timer(timeInterval: 0.25, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common) // время идёт и при открытом меню
        self.timer = timer
    }

    @objc private func tick() { status.stringValue = Self.clock(Date().timeIntervalSince(began)) }

    static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(seconds)
        return s < 3600 ? String(format: "%d:%02d", s / 60, s % 60) : String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }

    /// `error` — запись остановили не мы. Всё снятое до этого сохраняется.
    func finish(_ error: Error? = nil) {
        guard !finished else { return }
        finished = true
        let end = CMClockGetTime(CMClockGetHostTimeClock())
        timer?.invalidate()
        region?.close()
        Task { @MainActor in
            var result: Result<URL, Error>
            do {
                try await starting?.value
                try? await stream?.stopCapture()
                queue.sync {} // последние кадры ещё в очереди
                guard let writer else { throw error ?? VideoWriter.Failure.noFrames }
                result = .success(try await writer.finish(at: end))
            } catch let failure {
                try? await stream?.stopCapture()
                // Пустой или битый файл, который мы сами только что создали.
                if let writer { try? FileManager.default.removeItem(at: writer.url) }
                result = .failure(error ?? failure)
            }
            ProcessInfo.processInfo.endActivity(awake)
            onFinish(result, error)
        }
    }

    static func panels(_ screen: NSScreen, _ rect: CGRect, framed: Bool, _ status: NSTextField, target: Recorder?) -> RegionPanels {
        let dot = NSImageView(image: NSImage(systemSymbolName: "record.circle.fill", accessibilityDescription: "Запись") ?? NSImage())
        dot.contentTintColor = .systemRed
        let stop = NSButton(title: "Стоп", target: target, action: #selector(stopTap))
        return RegionPanels(screen: screen, rect: rect, color: framed ? .systemRed : nil, status: status, width: 84, views: [dot, status, stop])
    }

    @objc private func stopTap() { finish() }

    // MARK: Кадры

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sample.isValid, let writer else { return }
        if type == .audio {
            writer.add(sample)
        } else if type == .screen, let buffer = sample.imageBuffer,
                  let info = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                  info.first?[.status] as? Int == SCFrameStatus.complete.rawValue {
            writer.add(buffer, at: sample.presentationTimeStamp)
        }
        if writer.isBroken { DispatchQueue.main.async { self.finish(VideoWriter.Failure.stopped) } }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        // Остановка из системного меню записи — обычный конец, а не ошибка.
        let byUser = (error as? SCStreamError)?.code == .userStopped
        DispatchQueue.main.async { self.finish(byUser ? nil : error) }
    }
}
