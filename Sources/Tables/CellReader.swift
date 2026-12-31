import AppKit

/// Перечитывает ячейки, которые остались пустыми или прочлись одним знаком.
///
/// Одиночные цифры он теряет, а потерянная цифра в таблице хуже неудачи. Каждая ставится в строку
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
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        for (i, image) in images.enumerated() {
            let base = CGFloat(ctx.height) - line * CGFloat(i) - (line + cap) / 2
            (label as NSString).draw(at: CGPoint(x: cap, y: base + font.descender), withAttributes: style)
            ctx.draw(image, in: CGRect(x: start, y: base, width: widths[i], height: cap))
        }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }
}

/// Содержимое ячейки чёрным по белому, обрезанное впритык и без рамки таблицы.
private struct CellInk {
    let image: CGImage
    /// Сплошная черта: так в таблицах отмечают «нет значения».
    let isDash: Bool

    init?(_ cell: CGImage) {
        let w = cell.width, h = cell.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.draw(cell, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let px = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var count = [Int](repeating: 0, count: 256)
        for i in 0..<w * h { count[Int(px[i])] += 1 }
        let paper = count.indices.max { count[$0] < count[$1] } ?? 255 // самая частая яркость
        func isInk(_ x: Int, _ y: Int) -> Bool { abs(Int(px[y * w + x]) - paper) > 50 }
        // Линия во всю ширину или высоту — рамка таблицы.
        let columns = (0..<w).filter { x in (0..<h).count { isInk(x, $0) } * 10 < h * 9 }
        let rows = (0..<h).filter { y in (0..<w).count { isInk($0, y) } * 10 < w * 9 }
        let xs = columns.filter { x in rows.contains { isInk(x, $0) } }, ys = rows.filter { y in columns.contains { isInk($0, y) } }
        guard let x0 = xs.first, let x1 = xs.last, let y0 = ys.first, let y1 = ys.last else { return nil }
        let box = CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)
        let filled = ys.reduce(0) { sum, y in sum + xs.count { isInk($0, y) } }
        isDash = box.width > box.height * 1.8 && Double(filled) > Double(box.width * box.height) * 0.8
        if paper < 128 { for i in 0..<w * h { px[i] = 255 - px[i] } }
        guard let image = ctx.makeImage()?.cropping(to: box) else { return nil }
        self.image = image
    }
}
