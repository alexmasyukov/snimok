import AppKit

extension String {
    /// Знак перед числом движок отрывает: «- 5» — это «-5».
    var joiningSign: String { replacing(/^([-–−+]) (?=\d)/) { String($0.1) } }
}

/// Чтение одной-двух букв или цифр.
///
/// Сама по себе такая картинка для Vision — пятно: цифру он теряет или путает 6 и 9, не зная, где верх.
/// Поэтому она ставится в строку вплотную за словом «Номер», а из ответа берётся то, что после него.
/// На 192 пробах так верны все ответы, а без слова — 130.
enum ShortText {
    private static let label = "Номер"
    private static let cap: CGFloat = 28 // высота цифры в пикселях
    private static let line: CGFloat = 76
    private static let perPass = 30

    /// Отдаёт столько же строк, сколько картинок. Пустая — не прочлось, ничего не нарисовано или там значок:
    /// в настоящих буквах и цифрах движок уверен полностью, в значках обычно наполовину.
    static func read(_ images: [CGImage]) throws -> [String] {
        var out = [String](repeating: "", count: images.count)
        var lines: [(index: Int, image: CGImage)] = []
        for (i, image) in images.enumerated() {
            guard let ink = Ink(image)?.cropped() else { continue }
            if ink.isDash { out[i] = "—" } else { lines.append((i, ink.image)) }
        }
        for start in stride(from: 0, to: lines.count, by: perPass) {
            let part = lines[start..<min(start + perPass, lines.count)]
            guard let sheet = sheet(part.map(\.image)) else { continue }
            for found in try OCR.pass(sheet) where found.text.hasPrefix(label) && found.confidence > 0.9 {
                let row = Int((1 - found.box.midY) * CGFloat(sheet.height) / line)
                guard part.indices.contains(start + row) else { continue }
                let text = found.text.dropFirst(label.count).trimmingCharacters(in: .whitespaces)
                guard text.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
                out[lines[start + row].index] = text.joiningSign
            }
        }
        return out
    }

    /// Лист со строками «Номер …», по одной на картинку.
    private static func sheet(_ images: [CGImage]) -> CGImage? {
        let font = NSFont.systemFont(ofSize: cap / 0.705) // доля высоты цифры в кегле San Francisco
        let text = [NSAttributedString.Key.font: font, .foregroundColor: NSColor.black]
        let start = cap + (label + " " as NSString).size(withAttributes: text).width
        let sizes = images.map { CGSize(width: CGFloat($0.width) * cap / CGFloat($0.height), height: cap) }
        let width = start + (sizes.map(\.width).max() ?? 0) + cap
        guard let ctx = CGContext.bitmap(Int(width), Int(line) * images.count) else { return nil }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        ctx.interpolationQuality = .high
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        for (i, image) in images.enumerated() {
            let base = CGFloat(ctx.height) - line * CGFloat(i) - (line + cap) / 2
            (label as NSString).draw(at: CGPoint(x: cap, y: base + font.descender), withAttributes: text)
            ctx.draw(image, in: CGRect(origin: CGPoint(x: start, y: base), size: sizes[i]))
        }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }
}
