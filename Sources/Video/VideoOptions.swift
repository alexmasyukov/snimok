import AVFoundation

/// Настройки записи видео.
struct VideoOptions: Equatable, JSONStorable {
    enum Format: String, Codable, CaseIterable, Identifiable {
        case mp4, mov
        var id: String { rawValue }
        var type: AVFileType { self == .mp4 ? .mp4 : .mov }
    }

    enum Codec: String, Codable, CaseIterable, Identifiable {
        case h264, hevc
        var id: String { rawValue }
        var type: AVVideoCodecType { self == .h264 ? .h264 : .hevc }
        var title: String { self == .h264 ? "H.264, открывается везде" : "HEVC, файл меньше" }
        /// Больше этого кодировщик не берёт.
        var limit: CGSize { self == .h264 ? CGSize(width: 4096, height: 2304) : CGSize(width: 8192, height: 4320) }
    }

    enum Quality: String, Codable, CaseIterable, Identifiable {
        case low, medium, high
        var id: String { rawValue }
        var title: String {
            switch self {
            case .low: "Низкое"
            case .medium: "Среднее"
            case .high: "Высокое"
            }
        }
        /// Бит на пиксель кадра. Это потолок: на неподвижном экране выходит намного меньше.
        /// Низкое пишется без удвоения Retina, и на каждый пиксель ему нужно больше, чем среднему.
        var density: Double {
            switch self {
            case .low: 0.08
            case .medium: 0.06
            case .high: 0.12
            }
        }
    }

    var format = Format.mp4
    var codec = Codec.h264
    var quality = Quality.high
    var fps = 30
    var showsCursor = true
    var showsClicks = true
    var systemAudio = false

    /// Размер кадра в пикселях: чётный и посильный кодировщику. Низкое качество — без удвоения Retina.
    func frameSize(points: CGSize, scale: CGFloat) -> CGSize {
        let k = quality == .low ? 1 : scale
        let w = points.width * k, h = points.height * k
        // Вертикальный кадр проверяется по тем же сторонам, только повёрнутым.
        let fit = min(1, max(codec.limit.width, codec.limit.height) / max(w, h), min(codec.limit.width, codec.limit.height) / min(w, h))
        func even(_ v: CGFloat) -> CGFloat { max(2, (v * fit / 2).rounded(.down) * 2) }
        return CGSize(width: even(w), height: even(h))
    }

    func bitrate(_ size: CGSize) -> Int {
        let perFrame = size.width * size.height * quality.density * (codec == .hevc ? 0.6 : 1)
        return max(400_000, Int(perFrame * 30 * (fps > 30 ? 1.5 : 1)))
    }
}
