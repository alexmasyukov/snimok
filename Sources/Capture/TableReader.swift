import CoreGraphics
import Foundation
import Vision

/// Находит таблицу в выделенной области. Строение берёт у Vision, а пропущенные им ячейки перечитывает сам.
@available(macOS 26.0, *)
enum TableReader {
    struct Found {
        let table: Table
        /// Пиксели картинки, ноль слева сверху.
        let box: CGRect
    }

    /// Стоит ли вообще искать: у таблицы хотя бы в двух строках по два отдельных куска текста.
    /// Обычный текст от этого не замедляется.
    static func isWorthTrying(_ pieces: [TextPiece]) -> Bool {
        OCR.rows(pieces).count { $0.count > 1 } > 1
    }

    static func find(in image: CGImage, pieces: [TextPiece]) async throws -> [Found] {
        guard let prepared = Prepared(image, scale: Prepared.scale(for: image)) else { return [] }
        var request = RecognizeDocumentsRequest()
        request.textRecognitionOptions.recognitionLanguages = OCR.languages.map(Locale.Language.init(identifier:))
        request.textRecognitionOptions.automaticallyDetectLanguage = false
        request.textRecognitionOptions.useLanguageCorrection = true
        let tables = try await request.perform(on: prepared.image).first?.document.tables ?? []
        return try tables.compactMap { try read($0, image, prepared, pieces) }
    }

    private struct Cell {
        let row: Int, column: Int, box: CGRect
        var text: String
    }

    private static func read(_ source: DocumentObservation.Container.Table, _ image: CGImage, _ prepared: Prepared,
                             _ pieces: [TextPiece]) throws -> Found? {
        var seen = Set<[Int]>()
        // Объединённая ячейка остаётся в своём верхнем левом углу.
        var cells = source.rows.flatMap { $0 }.compactMap { cell -> Cell? in
            let row = cell.rowRange.lowerBound, column = cell.columnRange.lowerBound
            guard seen.insert([row, column]).inserted else { return nil }
            let text = cell.content.text.transcript.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return Cell(row: row, column: column, box: prepared.original(cell.content.boundingRegion.boundingBox.cgRect), text: text)
        }
        try restore(&cells, image, pieces)
        let height = (cells.map(\.row).max() ?? -1) + 1, width = (cells.map(\.column).max() ?? -1) + 1
        var grid = [[String]](repeating: [String](repeating: "", count: width), count: height)
        for cell in cells { grid[cell.row][cell.column] = cell.text }
        let table = Table(grid), box = prepared.original(source.boundingRegion.boundingBox.cgRect)
        guard table.rows.count > 1, table.width > 1 else { return nil }
        if table.looksLikeProse, !isRuled(image, box, rows: table.rows.count) { return nil }
        return Found(table: table, box: box)
    }

    /// Одиночные цифры движок часто пропускает, а потерянная цифра в таблице хуже неудачи.
    /// Поэтому пустые и односимвольные ячейки перечитываются по одной.
    private static func restore(_ cells: inout [Cell], _ image: CGImage, _ pieces: [TextPiece]) throws {
        let frame = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        for i in cells.indices where cells[i].text.isEmpty {
            let inside = pieces.filter { cells[i].box.contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) }
            cells[i].text = OCR.rows(inside).flatMap { $0 }.map(\.text).joined(separator: " ")
        }
        let short = cells.indices.compactMap { i -> (index: Int, image: CGImage)? in
            guard cells[i].text.count < 2 else { return nil }
            return image.cropping(to: cells[i].box.integral.intersection(frame)).map { (i, $0) }
        }
        for (cell, text) in zip(short, try ShortText.read(short.map(\.image))) where !text.isEmpty { cells[cell.index].text = text }
    }

    /// Строки разделены линиями или полосами: значит, таблица, даже если текст в ней длинный.
    private static func isRuled(_ image: CGImage, _ box: CGRect, rows: Int) -> Bool {
        let frame = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let part = image.cropping(to: box.integral.intersection(frame)), let ink = Ink(part) else { return false }
        return ink.ruledRows() * 2 >= rows - 1
    }
}
