import AVFoundation

/// Размер кадра и файлы во всех сочетаниях формата, кодека и качества.
extension SelfTest {
    static func video(_ out: URL) {
        var o = VideoOptions()
        let screen = CGSize(width: 1728, height: 1117), big = CGSize(width: 3008, height: 1692)
        let high = o.frameSize(points: screen, scale: 2), fit = o.frameSize(points: big, scale: 2)
        o.quality = .low
        let low = o.frameSize(points: screen, scale: 2)
        o.quality = .high
        o.codec = .hevc
        let hevc = o.frameSize(points: big, scale: 2)
        check("размер кадра чётный и посильный кодеку", high == CGSize(width: 3456, height: 2234) && low == CGSize(width: 1728, height: 1116)
                && fit == CGSize(width: 4096, height: 2304) && hevc == CGSize(width: 6016, height: 3384), "\(high) \(low) \(fit) \(hevc)")
        check("время записи", Recorder.clock(65) == "1:05" && Recorder.clock(3725) == "1:02:05")

        for format in VideoOptions.Format.allCases { for codec in VideoOptions.Codec.allCases { for quality in VideoOptions.Quality.allCases {
            let options = VideoOptions(format: format, codec: codec, quality: quality, fps: 60)
            let url = out.appendingPathComponent("video-\(codec)-\(quality).\(format)")
            let done = DispatchSemaphore(value: 0)
            // Пишется до сигнала, читается после него.
            nonisolated(unsafe) var result = (ok: false, info: "")
            Task.detached {
                do { result = try await stillVideo(url, options) } catch { result.info = "\(error)" }
                done.signal()
            }
            done.wait()
            check("видео \(format) \(codec) \(quality)", result.ok, result.info)
        } } }
    }

    /// Экран замер на третьем кадре, а остановили запись через две секунды: файл должен длиться две.
    private nonisolated static func stillVideo(_ url: URL, _ options: VideoOptions) async throws -> (Bool, String) {
        try? FileManager.default.removeItem(at: url)
        let size = options.frameSize(points: CGSize(width: 65, height: 81), scale: 2)
        let writer = try VideoWriter(url: url, size: size, options: options)
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
        for i in 0..<3 { writer.add(buffer!, at: CMTime(value: 6000 + Int64(i), timescale: 60)) }
        _ = try await writer.finish(at: CMTime(value: 6120, timescale: 60))
        let asset = AVURLAsset(url: url), track = try await asset.loadTracks(withMediaType: .video)[0]
        let seconds = try await asset.load(.duration).seconds, real = try await track.load(.naturalSize)
        let kind = try await track.load(.formatDescriptions)[0].mediaSubType
        return (abs(seconds - 2) < 0.05 && real == size && kind == (options.codec == .h264 ? .h264 : .hevc), "\(seconds) с, \(real), \(kind)")
    }
}
