import AppKit
import ScreenCaptureKit

/// Поток кадров и звука ScreenCaptureKit прямо в файл. Свои окна в него не попадают.
///
/// `writer` трогает только `queue`, а `finish` — когда съёмка уже остановлена и очередь пуста.
final class ScreenStream: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let writer: VideoWriter
    private let queue = DispatchQueue(label: "local.snimok.video", qos: .userInitiated)
    private let onStop: @MainActor (Error?) -> Void
    private var stream: SCStream?

    /// Открывает файл и начинает съёмку. `onStop` вызывается, если она прервалась сама.
    @MainActor
    static func open(screen: NSScreen, area: CGRect, options: VideoOptions, folder: URL,
                     onStop: @escaping @MainActor (Error?) -> Void) async throws -> ScreenStream {
        let filter = try await Capture.withoutSelf(screen)
        let size = options.frameSize(points: area.size, scale: screen.backingScaleFactor)
        let url = try Output.newFile("Запись", options.format.rawValue, in: folder)
        let me = ScreenStream(writer: try VideoWriter(url: url, size: size, options: options), onStop: onStop)
        do {
            try await me.start(filter, configuration(area: area, size: size, options: options))
        } catch {
            me.discard()
            throw error
        }
        return me
    }

    private init(writer: VideoWriter, onStop: @escaping @MainActor (Error?) -> Void) {
        self.writer = writer
        self.onStop = onStop
    }

    private static func configuration(area: CGRect, size: CGSize, options: VideoOptions) -> SCStreamConfiguration {
        let config = SCStreamConfiguration()
        config.sourceRect = area
        config.width = Int(size.width)
        config.height = Int(size.height)
        config.scalesToFit = true
        config.captureResolution = .best
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(options.fps))
        config.queueDepth = 8
        config.pixelFormat = kCVPixelFormatType_32BGRA // щелчки система рисует только в этом формате
        // Не `itur_709`: у него другая кривая яркости, чем у метки в файле, и видео выходит светлее экрана.
        // Из sRGB в цвет файла кадры точно переводит сам кодировщик.
        config.colorSpaceName = CGColorSpace.sRGB
        config.showsCursor = options.showsCursor
        config.showMouseClicks = options.showsClicks
        config.capturesAudio = options.systemAudio
        config.excludesCurrentProcessAudio = true
        config.sampleRate = VideoWriter.sampleRate
        config.channelCount = VideoWriter.channels
        return config
    }

    @MainActor
    private func start(_ filter: SCContentFilter, _ config: SCStreamConfiguration) async throws {
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        if config.capturesAudio { try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue) }
        self.stream = stream
        try await stream.startCapture()
    }

    /// Дописывает файл до момента `end`. Если не вышло, негодный файл удаляется.
    func finish(at end: CMTime) async throws -> URL {
        try? await stream?.stopCapture()
        queue.sync {} // последние кадры ещё в очереди
        do { return try await writer.finish(at: end) } catch {
            discard()
            throw error
        }
    }

    /// Файл мы сами только что создали, поэтому удалять его безопасно.
    private func discard() { try? FileManager.default.removeItem(at: writer.url) }

    // MARK: Кадры

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sample.isValid else { return }
        if type == .audio {
            writer.add(sample)
        } else if type == .screen, let buffer = sample.imageBuffer, Self.isComplete(sample) {
            writer.add(buffer, at: sample.presentationTimeStamp)
        }
        if writer.isBroken { DispatchQueue.main.async { self.onStop(VideoWriter.Failure.stopped) } }
    }

    private static func isComplete(_ sample: CMSampleBuffer) -> Bool {
        let info = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]]
        return info?.first?[.status] as? Int == SCFrameStatus.complete.rawValue
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        // Остановка из системного меню записи — обычный конец, а не ошибка.
        let byUser = (error as? SCStreamError)?.code == .userStopped
        DispatchQueue.main.async { self.onStop(byUser ? nil : error) }
    }
}
