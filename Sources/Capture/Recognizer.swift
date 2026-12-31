import CoreGraphics
import CoreText
import Foundation

/// Что нашлось в выделенной области.
enum Recognition: Equatable {
    case nothing
    case text(String)
    case codes([Codes.Found])
    /// Таблица вместе с текстом вокруг неё.
    case table(plain: String, html: String)
}

/// Сам решает, что выделено: код, таблица или обычный текст.
enum Recognizer {
    static func recognize(_ image: CGImage) async throws -> Recognition {
        let codes = (try? Codes.find(in: image)) ?? []
        // Код выделяют крупно. Маленький в углу страницы не должен заменить её текст.
        if codes.reduce(0, { $0 + $1.share }) >= 0.08 { return .codes(codes) }
        var pieces: [TextPiece] = []
        do { pieces = try OCR.recognize(image) } catch where !codes.isEmpty { return .codes(codes) }
        var text = OCR.text(pieces)
        // Только числа: одинокую букву движок читает и сам, а кружок или крестик за неё принимать нельзя.
        if text.count < 3, let short = try ShortText.read([image]).first, short.contains(where: \.isNumber) { text = short }
        if text.isEmpty { return codes.isEmpty ? .nothing : .codes(codes) }
        if #available(macOS 26.0, *), TableReader.isWorthTrying(pieces) {
            do {
                let tables = try await TableReader.find(in: image, pieces: pieces)
                if !tables.isEmpty { return merge(tables.map { ($0.table, $0.box) }, pieces) }
            } catch {
                OCR.log.error("table search failed: \(String(describing: error), privacy: .public)")
            }
        }
        return .text(text)
    }

    /// Текст вокруг таблиц не теряется: он встаёт над ними, между ними или под ними.
    static func merge(_ tables: [(table: Table, box: CGRect)], _ pieces: [TextPiece]) -> Recognition {
        let around = pieces.filter { piece in
            !tables.contains { $0.box.insetBy(dx: -4, dy: -4).contains(CGPoint(x: piece.box.midX, y: piece.box.midY)) }
        }
        var parts = OCR.rows(around).map { row in
            let line = row.map(\.text).joined(separator: " ")
            return (y: row[0].box.midY, plain: line, html: "<p>\(line.escapedForHTML)</p>")
        }
        parts += tables.map { (y: $0.box.minY, plain: $0.table.tsv, html: $0.table.html) }
        parts.sort { $0.y < $1.y }
        return .table(plain: parts.map(\.plain).joined(separator: "\n"),
                      html: "<meta charset=\"utf-8\">" + parts.map(\.html).joined())
    }

    /// Первое распознавание после установки, обновления или чистки кэшей macOS длится
    /// до полутора минут: система готовит модели. Делаем это заранее, в фоне.
    static func warmUp() async {
        guard let sample = sample() else { return }
        let started = Date()
        do {
            let pieces = try OCR.recognize(sample)
            OCR.log.notice("OCR ready in \(Date().timeIntervalSince(started), format: .fixed(precision: 1)) s")
            _ = try Codes.find(in: sample)
            if #available(macOS 26.0, *) { _ = try await TableReader.find(in: sample, pieces: pieces) }
            OCR.log.notice("codes and tables ready in \(Date().timeIntervalSince(started), format: .fixed(precision: 1)) s")
        } catch {
            OCR.log.error("warm-up failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Табличка два на два: на ней готовятся все модели сразу.
    private static func sample() -> CGImage? {
        guard let ctx = CGContext.bitmap(500, 160) else { return nil }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 500, height: 160))
        let font = [kCTFontAttributeName as NSAttributedString.Key: CTFontCreateWithName("Helvetica" as CFString, 30, nil)]
        for (i, word) in ["Проверка", "Test 123", "Строка", "Line 45"].enumerated() {
            ctx.textPosition = CGPoint(x: 30 + i % 2 * 240, y: 100 - i / 2 * 60)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: word, attributes: font)), ctx)
        }
        return ctx.makeImage()
    }
}
