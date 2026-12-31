import CoreGraphics
import CoreML
import Foundation
import os
import Vision

/// Найденный кусок текста и его место: пиксели картинки, ноль слева сверху.
struct TextPiece {
    let text: String
    let box: CGRect
}

/// Распознавание текста через Apple Vision. Всё происходит на этом Mac, без сети.
///
/// Vision теряет мелкий текст, выделенный впритык, поэтому картинка сначала
/// увеличивается и получает поля цвета фона. Если первый проход ничего не нашёл,
/// пробуются другие масштабы.
enum OCR {
    static let languages = ["ru-RU", "en-US"]

    static func recognize(_ image: CGImage) throws -> [TextPiece] {
        var lastError: Error?
        var succeeded = false
        for scale in [Prepared.scale(for: image)] + [2, 4, 1].filter({ $0 != Prepared.scale(for: image) }) {
            guard let prepared = Prepared(image, scale: scale) else { continue }
            do {
                let found = try pass(prepared.image).map { TextPiece(text: $0.text, box: prepared.original($0.box)) }
                succeeded = true
                if !found.isEmpty { return found }
            } catch {
                lastError = error
            }
        }
        // Ошибку движка нельзя выдавать за «текста нет».
        if !succeeded, let lastError { throw lastError }
        return []
    }

    /// Собирает куски в строки: сверху вниз, слева направо.
    static func rows(_ pieces: [TextPiece]) -> [[TextPiece]] {
        var rows: [[TextPiece]] = []
        for piece in pieces.sorted(by: { $0.box.midY < $1.box.midY }) {
            if let anchor = rows.last?.first,
               abs(anchor.box.midY - piece.box.midY) < min(anchor.box.height, piece.box.height) * 0.5 {
                rows[rows.count - 1].append(piece)
            } else {
                rows.append([piece])
            }
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX } }
    }

    static func text(_ pieces: [TextPiece]) -> String {
        rows(pieces).map { $0.map(\.text).joined(separator: " ") }.joined(separator: "\n")
    }

    static let log = Logger(subsystem: "local.snimok", category: "ocr")
    /// Запросы идут по одному: параллельная подготовка модели только мешает сама себе.
    private static let lock = NSLock()

    /// Один проход по готовой картинке. Места — доли картинки, ноль слева снизу, как у Vision.
    static func pass(_ image: CGImage) throws -> [(text: String, box: CGRect, confidence: Float)] {
        try lock.withLock {
            try retrying { attempt in try perform(image, onCPU: attempt == 2) }
        }
    }

    /// Vision иногда отвечает ошибкой, пока готовит модель. Второй заход обычно проходит, третий идёт на CPU.
    static func retrying<T>(pause: TimeInterval = 0.4, _ work: (Int) throws -> T) throws -> T {
        for attempt in 0..<2 {
            do { return try work(attempt) } catch {
                log.error("OCR attempt \(attempt) failed: \(String(describing: error), privacy: .public)")
                Thread.sleep(forTimeInterval: pause)
            }
        }
        return try work(2)
    }

    private static func perform(_ image: CGImage, onCPU: Bool) throws -> [(text: String, box: CGRect, confidence: Float)] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = languages
        request.usesLanguageCorrection = true
        if onCPU {
            for (stage, devices) in try request.supportedComputeStageDevices {
                for device in devices {
                    if case .cpu = device { request.setComputeDevice(device, for: stage) }
                }
            }
        }
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? []).compactMap { found in
            found.topCandidates(1).first.map { ($0.string, found.boundingBox, $0.confidence) }
        }
    }
}
