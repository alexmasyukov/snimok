import CoreGraphics
import CoreML
import Foundation
import os
import Vision

/// Обращения к Vision за обычным текстом. Таблицы ходят к нему сами, через `TableEngine`.
enum TextEngine {
    /// Строка текста. Место — доли картинки, ноль слева снизу.
    struct Line { let text: String, box: CGRect, confidence: Float }

    static let log = Logger(subsystem: "local.snimok", category: "ocr")
    /// Запросы идут по одному: параллельная подготовка модели только мешает сама себе.
    private static let lock = NSLock()

    /// Один проход по готовой картинке.
    static func lines(in image: CGImage) throws -> [Line] {
        try lock.withLock {
            try retrying { onCPU in try perform(image, onCPU: onCPU) }
        }
    }

    /// Vision иногда отвечает ошибкой: пока готовит модель или до самого перезапуска приложения.
    /// Отвечает он сразу, а на процессоре читает так же, поэтому туда идём без паузы. Пауза нужна,
    /// только если отказал и процессор.
    static func retrying<T>(pause: TimeInterval = 0.4, _ work: (_ onCPU: Bool) throws -> T) throws -> T {
        for onCPU in [false, true] {
            do { return try work(onCPU) } catch {
                log.error("OCR failed\(onCPU ? " on CPU" : ""): \(String(describing: error), privacy: .public)")
            }
        }
        Thread.sleep(forTimeInterval: pause)
        return try work(false)
    }

    private static func perform(_ image: CGImage, onCPU: Bool) throws -> [Line] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ru-RU", "en-US"]
        request.usesLanguageCorrection = true
        if onCPU {
            for (stage, devices) in try request.supportedComputeStageDevices {
                let cpu = devices.first { if case .cpu = $0 { true } else { false } }
                request.setComputeDevice(cpu, for: stage)
            }
        }
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { found in
            found.topCandidates(1).first.map { Line(text: $0.string, box: found.boundingBox, confidence: $0.confidence) }
        }
    }
}
