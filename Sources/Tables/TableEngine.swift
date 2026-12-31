import CoreGraphics
import CoreML
import Foundation
import os
import Vision

/// Обращения к Vision для таблиц. С обычным распознаванием не делит ни кода, ни очереди.
@available(macOS 26.0, *)
enum TableEngine {
    static let log = Logger(subsystem: "local.snimok", category: "tables")
    /// Строка текста. Место — доли картинки, ноль слева снизу.
    struct Line { let text: String, box: CGRect, confidence: Float }

    private static let languages = ["ru-RU", "en-US"]

    /// Строение таблиц и первое чтение ячеек.
    static func tables(in image: CGImage) async throws -> [DocumentObservation.Container.Table] {
        var request = RecognizeDocumentsRequest()
        request.textRecognitionOptions.recognitionLanguages = languages.map(Locale.Language.init(identifier:))
        request.textRecognitionOptions.automaticallyDetectLanguage = false
        request.textRecognitionOptions.useLanguageCorrection = true
        do { return try await request.perform(on: image).first?.document.tables ?? [] } catch {
            report(error)
            for (stage, devices) in request.supportedComputeStageDevices { request.setComputeDevice(cpu(devices), for: stage) }
            return try await request.perform(on: image).first?.document.tables ?? []
        }
    }

    /// Новый `RecognizeTextRequest` читает так же, но на коротких строках вдвое медленнее.
    static func lines(in image: CGImage) throws -> [Line] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = languages
        request.usesLanguageCorrection = true
        do { try VNImageRequestHandler(cgImage: image).perform([request]) } catch {
            report(error)
            for (stage, devices) in try request.supportedComputeStageDevices { request.setComputeDevice(cpu(devices), for: stage) }
            try VNImageRequestHandler(cgImage: image).perform([request])
        }
        return (request.results ?? []).compactMap { found in
            found.topCandidates(1).first.map { Line(text: $0.string, box: found.boundingBox, confidence: $0.confidence) }
        }
    }

    /// Движок ответил ошибкой: то же самое повторяется на процессоре.
    private static func report(_ error: Error) { log.error("tables failed: \(String(describing: error), privacy: .public)") }

    private static func cpu(_ devices: [MLComputeDevice]) -> MLComputeDevice? {
        devices.first { if case .cpu = $0 { true } else { false } }
    }
}
