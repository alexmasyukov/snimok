import CoreGraphics
import CoreML
import CoreText
import Foundation
import os
import Vision

/// Распознавание текста через Apple Vision. Всё происходит на этом Mac, без сети.
///
/// Vision теряет мелкий текст, выделенный впритык, поэтому картинка сначала
/// увеличивается и получает поля цвета фона. Если первый проход ничего не нашёл,
/// пробуются другие масштабы.
enum OCR {
    static let languages = ["ru-RU", "en-US"]

    static func recognize(_ image: CGImage) throws -> String {
        let shortest = min(image.width, image.height)
        let first: CGFloat = shortest < 400 ? 3 : (shortest < 1200 ? 2 : 1)
        var lastError: Error?
        var succeeded = false
        for scale in [first, 2, 4, 1] as [CGFloat] {
            guard let prepared = prepare(image, scale: scale) else { continue }
            do {
                let text = try pass(prepared)
                succeeded = true
                if !text.isEmpty { return text }
            } catch {
                lastError = error
            }
        }
        // Ошибку движка нельзя выдавать за «текста нет».
        if !succeeded, let lastError { throw lastError }
        return ""
    }

    /// Первое распознавание после установки, обновления или чистки кэшей macOS длится
    /// до полутора минут: система готовит модель. Делаем это заранее, в фоне.
    static func warmUp() {
        guard let ctx = CGContext(data: nil, width: 400, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 120))
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "Проверка Test 123", attributes: [
            kCTFontAttributeName as NSAttributedString.Key: CTFontCreateWithName("Helvetica" as CFString, 36, nil)]))
        ctx.textPosition = CGPoint(x: 30, y: 45)
        CTLineDraw(line, ctx)
        guard let image = ctx.makeImage() else { return }
        let started = Date()
        do {
            _ = try pass(image)
            log.notice("OCR ready in \(Date().timeIntervalSince(started), format: .fixed(precision: 1)) s")
        } catch {
            log.error("OCR warm-up failed: \(String(describing: error), privacy: .public)")
        }
    }

    private static let log = Logger(subsystem: "local.snimok", category: "ocr")
    /// Запросы идут по одному: параллельная подготовка модели только мешает сама себе.
    private static let lock = NSLock()

    static func pass(_ image: CGImage) throws -> String {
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

    private static func perform(_ image: CGImage, onCPU: Bool) throws -> String {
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
        return layout(request.results ?? [])
    }

    /// Увеличивает картинку и добавляет поля цвета фона.
    static func prepare(_ image: CGImage, scale requested: CGFloat) -> CGImage? {
        let longest = CGFloat(max(image.width, image.height))
        let scale = max(min(requested, 8000 / longest), 0.1)
        let pad: CGFloat = 60
        let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
        guard let ctx = CGContext(
            data: nil, width: Int(w + pad * 2), height: Int(h + pad * 2),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(background(of: image))
        ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: pad, y: pad, width: w, height: h))
        return ctx.makeImage()
    }

    /// Самый частый цвет по краям картинки.
    static func background(of image: CGImage) -> CGColor {
        let n = 64
        var px = [UInt8](repeating: 0, count: n * n * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        px.withUnsafeMutableBytes { buf in
            let ctx = CGContext(data: buf.baseAddress, width: n, height: n, bitsPerComponent: 8,
                                bytesPerRow: n * 4, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            ctx?.interpolationQuality = .none
            ctx?.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        }
        var count: [Int: (Int, Int)] = [:]
        for y in 0..<n {
            for x in 0..<n where x == 0 || y == 0 || x == n - 1 || y == n - 1 {
                let i = (y * n + x) * 4
                let key = Int(px[i] >> 4) << 8 | Int(px[i + 1] >> 4) << 4 | Int(px[i + 2] >> 4)
                count[key] = ((count[key]?.0 ?? 0) + 1, i)
            }
        }
        let i = count.values.max { $0.0 < $1.0 }!.1
        return CGColor(colorSpace: space, components: [
            CGFloat(px[i]) / 255, CGFloat(px[i + 1]) / 255, CGFloat(px[i + 2]) / 255, 1])!
    }

    /// Собирает найденные куски в строки: сверху вниз, слева направо.
    private static func layout(_ found: [VNRecognizedTextObservation]) -> String {
        let items = found.compactMap { o in
            o.topCandidates(1).first.map { (text: $0.string, box: o.boundingBox) }
        }.sorted { $0.box.midY > $1.box.midY }
        var rows: [[(text: String, box: CGRect)]] = []
        for item in items {
            if let anchor = rows.last?.first,
               abs(anchor.box.midY - item.box.midY) < min(anchor.box.height, item.box.height) * 0.5 {
                rows[rows.count - 1].append(item)
            } else {
                rows.append([item])
            }
        }
        return rows.map { row in
            row.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ")
        }.joined(separator: "\n")
    }
}
