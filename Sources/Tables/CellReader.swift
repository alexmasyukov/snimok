import AppKit

/// Перечитывает ячейки, которые остались пустыми или прочлись одним знаком.
///
/// Одиночные цифры движок теряет, а потерянная цифра в таблице хуже неудачи. Каждая ставится в строку
/// вплотную за словом «Номер»: так движок понимает, где у неё верх, и не путает 6 с 9.
@available(macOS 26.0, *)
enum CellReader {
    private static let label = "Номер"
    private static let cap: CGFloat = 28 // высота цифры в пикселях
    private static let line: CGFloat = 76
    private static let perSheet = 30

    /// Отдаёт столько же строк, сколько картинок. Пустая — в ячейке ничего нет или не прочлось.
    /// Половинной уверенности хватает: пропавшая цифра хуже значка, принятого за букву.
    static func read(_ cells: [CGImage]) throws -> [String] {
        var out = [String](repeating: "", count: cells.count)
        var inks: [(index: Int, image: CGImage)] = []
        for (i, cell) in cells.enumerated() {
            guard let ink = CellInk(cell) else { continue }
            if ink.isDash { out[i] = "—" } else { inks.append((i, ink.image)) }
        }
        for start in stride(from: 0, to: inks.count, by: perSheet) {
            let part = Array(inks[start..<min(start + perSheet, inks.count)])
            guard let sheet = sheet(part.map(\.image)) else { continue }
            for found in try TableEngine.lines(in: sheet) where found.text.hasPrefix(label) && found.confidence >= 0.5 {
                let row = Int((1 - found.box.midY) * CGFloat(sheet.height) / line)
                let text = found.text.dropFirst(label.count).trimmingCharacters(in: .whitespaces)
                guard part.indices.contains(row), text.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
                out[part[row].index] = text
            }
        }
        return out
    }

    /// Лист со строками «Номер …», по одной на ячейку.
    private static func sheet(_ images: [CGImage]) -> CGImage? {
        let font = NSFont.systemFont(ofSize: cap / 0.705) // доля высоты цифры в кегле San Francisco
        let style = [NSAttributedString.Key.font: font, .foregroundColor: NSColor.black]
        let start = cap + (label + " " as NSString).size(withAttributes: style).width
        let widths = images.map { CGFloat($0.width) * cap / CGFloat($0.height) }
        guard let ctx = CGContext.bitmap(Int(start + (widths.max() ?? 0) + cap), Int(line) * images.count) else { return nil }
        ctx.interpolationQuality = .high
        ctx.fill()
        ctx.withAppKit {
            for (i, image) in images.enumerated() {
                let base = CGFloat(ctx.height) - line * CGFloat(i) - (line + cap) / 2
                (label as NSString).draw(at: CGPoint(x: cap, y: base + font.descender), withAttributes: style)
                ctx.draw(image, in: CGRect(x: start, y: base, width: widths[i], height: cap))
            }
        }
        return ctx.makeImage()
    }
}
