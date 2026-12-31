import AVFoundation

/// Пишет кадры и звук в файл. Все вызовы — с одной очереди.
final class VideoWriter {
    enum Failure: LocalizedError {
        case noFrames, stopped
        var errorDescription: String? {
            self == .noFrames ? "Система не отдала ни одного кадра" : "Файл перестал записываться"
        }
    }

    static let sampleRate = 48_000
    static let channels = 2

    let url: URL
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let audio: AVAssetWriterInput?
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let frame: CMTime
    private var began: CMTime?
    private var last: (buffer: CVPixelBuffer, time: CMTime)?

    init(url: URL, size: CGSize, options: VideoOptions) throws {
        self.url = url
        writer = try AVAssetWriter(outputURL: url, fileType: options.format.type)
        video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: options.codec.type,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: options.bitrate(size),
                AVVideoExpectedSourceFrameRateKey: options.fps,
                AVVideoMaxKeyFrameIntervalDurationKey: 2,
            ],
        ])
        video.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: nil)
        audio = options.systemAudio ? AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: Self.sampleRate,
            AVNumberOfChannelsKey: Self.channels,
            AVEncoderBitRateKey: 192_000,
        ]) : nil
        audio?.expectsMediaDataInRealTime = true
        frame = CMTime(value: 1, timescale: CMTimeScale(options.fps))
        writer.add(video)
        if let audio { writer.add(audio) }
        guard writer.startWriting() else { throw writer.error ?? Failure.stopped }
    }

    /// Файл больше не пишется, например кончилось место.
    var isBroken: Bool { writer.status == .failed }

    func add(_ buffer: CVPixelBuffer, at time: CMTime) {
        guard writer.status == .writing else { return }
        if began == nil {
            began = time
            writer.startSession(atSourceTime: time)
        }
        if let last, time <= last.time { return }
        if video.isReadyForMoreMediaData, adaptor.append(buffer, withPresentationTime: time) { last = (buffer, time) }
    }

    /// Звук раньше первого кадра отбрасывается.
    func add(_ sample: CMSampleBuffer) {
        guard let audio, let began, writer.status == .writing, audio.isReadyForMoreMediaData,
              sample.presentationTimeStamp >= began else { return }
        audio.append(sample)
    }

    /// Система шлёт кадры только при изменениях, поэтому последний повторяется в момент остановки:
    /// иначе видео с неподвижным экраном оборвалось бы раньше.
    func finish(at end: CMTime) async throws -> URL {
        guard let last else {
            writer.cancelWriting()
            throw writer.error ?? Failure.noFrames
        }
        let stop = max(end, last.time + frame)
        for _ in 0..<50 where !video.isReadyForMoreMediaData && writer.status == .writing {
            try? await Task.sleep(for: .milliseconds(10))
        }
        add(last.buffer, at: stop - frame)
        guard writer.status == .writing else { throw writer.error ?? Failure.stopped }
        writer.endSession(atSourceTime: stop)
        video.markAsFinished()
        audio?.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Failure.stopped }
        return url
    }
}
