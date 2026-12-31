import CoreGraphics

/// Склеивает кадры прокрутки в одну длинную картинку.
///
/// Сдвиг ищется сравнением строк нового кадра с последним сохранённым.
/// Неподвижные части (шапка, подвал, боковое меню) в сравнении не участвуют.
final class Stitcher {
    enum Step { case first, same, moved, lost }
    static let maxHeight = 60_000

    /// Кадр и его место в длинной картинке.
    private struct Frame {
        var image: CGImage
        let signature: FrameSignature
        let position: Int
    }

    private var keys: [Frame] = [] // опорные кадры, из них собирается результат
    private var last: Frame? // самый нижний кадр, ещё не ставший опорным
    private var previous: Frame? // последний распознанный кадр, даже если прокрутили назад
    private var header = Int.max
    private var footer = Int.max

    var totalHeight: Int { (last ?? keys.last).map { $0.position + $0.signature.height } ?? 0 }

    func add(_ image: CGImage) -> Step {
        guard let signature = FrameSignature(image) else { return .lost }
        guard let key = keys.last else {
            let first = Frame(image: image, signature: signature, position: 0)
            keys = [first]
            previous = first
            return .first
        }
        guard signature.height == key.signature.height else { return .lost }
        if signature == previous?.signature { return .same }
        // Сначала соседний кадр: чем меньше сдвиг, тем меньше шанс спутать похожие строки.
        for base in [previous, last, key].compactMap({ $0 }) {
            guard let shift = FrameSignature.shift(from: base.signature, to: signature) else { continue }
            guard shift.offset != 0 else { return .same }
            header = min(header, shift.header)
            footer = min(footer, shift.footer)
            accept(Frame(image: image, signature: signature, position: base.position + shift.offset))
            return .moved
        }
        return .lost
    }

    private func accept(_ new: Frame) {
        previous = new
        let key = keys[keys.count - 1]
        guard new.position > (last ?? key).position else { return } // прокрутка назад уже снята
        if let last, new.position - key.position > new.signature.height / 4 {
            // Ниже начала следующего кадра прошлый не понадобится: от него остаётся полоса, а не весь кадр.
            // Шапка может оказаться только меньше нынешней, поэтому запаса хватает.
            let needed = last.position - key.position + header
            keys[keys.count - 1].image = key.image.copyingTop(needed) ?? key.image
            keys.append(last)
        }
        last = new
    }

    func result() -> CGImage? {
        let all = keys + [last].compactMap { $0 }
        guard let first = all.first, let end = all.last else { return nil }
        guard all.count > 1 else { return first.image }
        let width = first.image.width, height = first.signature.height
        let total = min(end.position + height, Self.maxHeight)
        guard let ctx = CGContext.bitmap(width, total, first.image.drawableSpace) else { return nil }
        for (i, frame) in all.enumerated() {
            // Шапка берётся из первого кадра, подвал — из последнего.
            let top = i == 0 ? 0 : header
            let bottom = min(frame.image.height, i == all.count - 1 ? height : height - footer)
            guard bottom > top, let part = frame.image.cropping(to: CGRect(x: 0, y: top, width: width, height: bottom - top))
            else { continue }
            ctx.draw(part, in: CGRect(x: 0, y: total - frame.position - bottom, width: width, height: bottom - top))
        }
        return ctx.makeImage()
    }
}
