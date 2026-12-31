import AppKit

/// Что нашлось в выделенной области.
enum Recognition: Equatable {
    case nothing
    case text(String)
    case codes([Codes.Found])
}

/// Сам решает, что выделено: код или обычный текст. Таблицы живут отдельно, в `Tables`, и сюда не заходят.
enum Recognizer {
    static func recognize(_ image: CGImage) throws -> Recognition {
        let codes = (try? Codes.find(in: image)) ?? []
        // Код выделяют крупно. Маленький в углу страницы не должен заменить её текст.
        if codes.reduce(0, { $0 + $1.share }) >= 0.08 { return .codes(codes) }
        var text = ""
        do { text = OCR.text(try OCR.recognize(image)) } catch where !codes.isEmpty { return .codes(codes) }
        // Только числа: одинокую букву движок читает и сам, а кружок или крестик за неё принимать нельзя.
        if text.count < 3 {
            let short = try ShortText.read(image)
            if short.contains(where: \.isNumber) { text = short }
        }
        if text.isEmpty { return codes.isEmpty ? .nothing : .codes(codes) }
        return .text(text)
    }

    /// Первое распознавание после установки, обновления или чистки кэшей macOS длится
    /// до полутора минут: система готовит модель. Делаем это заранее, в фоне.
    static func warmUp() {
        guard let sample = sample() else { return }
        let started = Date()
        do {
            _ = try OCR.recognize(sample)
            _ = try Codes.find(in: sample)
            TextEngine.log.notice("OCR ready in \(Date().timeIntervalSince(started), format: .fixed(precision: 1)) s")
        } catch {
            TextEngine.log.error("warm-up failed: \(String(describing: error), privacy: .public)")
        }
    }

    private static func sample() -> CGImage? {
        guard let ctx = CGContext.bitmap(400, 100) else { return nil }
        ctx.fill()
        ctx.withAppKit {
            ("Проверка Test 123" as NSString).draw(at: CGPoint(x: 30, y: 32), withAttributes: [.font: NSFont.systemFont(ofSize: 30)])
        }
        return ctx.makeImage()
    }
}
