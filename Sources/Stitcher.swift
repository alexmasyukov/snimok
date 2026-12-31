import CoreGraphics
import Foundation

/// Склеивает кадры прокрутки в одну длинную картинку.
///
/// Сдвиг ищется сравнением строк нового кадра с последним сохранённым.
/// Неподвижные части (шапка, подвал, боковое меню) в сравнении не участвуют.
final class Stitcher {
    enum Step { case first, same, moved, lost }

    struct Signature {
        static let bins = 64
        let height: Int
        let px: [UInt8] // bins значений яркости на каждую строку

        init?(_ image: CGImage) {
            let w = image.width, h = image.height, bins = Self.bins
            guard w >= bins, h > 0 else { return nil }
            var gray = [UInt8](repeating: 0, count: w * h)
            let ok = gray.withUnsafeMutableBytes { buf -> Bool in
                guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                          bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard ok else { return nil }
            var out = [UInt8](repeating: 0, count: h * bins)
            gray.withUnsafeBufferPointer { g in
                for y in 0..<h {
                    for b in 0..<bins {
                        let x0 = b * w / bins, x1 = (b + 1) * w / bins
                        var sum = 0
                        for x in x0..<x1 { sum += Int(g[y * w + x]) }
                        out[y * bins + b] = UInt8(sum / (x1 - x0))
                    }
                }
            }
            height = h
            px = out
        }
    }

    private struct Key {
        let image: CGImage
        let signature: Signature
        let position: Int
    }

    private var keys: [Key] = []
    private var last: Key? // самый нижний кадр, ещё не ставший опорным
    private var previous: Key? // последний распознанный кадр, даже если прокрутили назад
    private var header = Int.max
    private var footer = Int.max
    static let maxHeight = 60_000

    var totalHeight: Int { (last ?? keys.last).map { $0.position + $0.signature.height } ?? 0 }

    func add(_ image: CGImage) -> Step {
        guard let sig = Signature(image) else { return .lost }
        guard let key = keys.last else {
            let first = Key(image: image, signature: sig, position: 0)
            keys = [first]
            previous = first
            return .first
        }
        guard sig.height == key.signature.height else { return .lost }
        if sig.px == previous?.signature.px { return .same }
        // Сначала соседний кадр: чем меньше сдвиг, тем меньше шанс спутать похожие строки.
        for base in [previous, last, key].compactMap({ $0 }) {
            guard let m = Self.match(base.signature, sig) else { continue }
            return accept(image, sig, from: base, match: m)
        }
        return .lost
    }

    private func accept(_ image: CGImage, _ sig: Signature, from base: Key, match m: Match) -> Step {
        guard m.offset != 0 else { return .same }
        header = min(header, m.header)
        footer = min(footer, m.footer)
        let new = Key(image: image, signature: sig, position: base.position + m.offset)
        previous = new
        let lowest = last ?? keys[keys.count - 1]
        guard new.position > lowest.position else { return .moved } // прокрутка назад уже снята
        if let last, new.position - keys[keys.count - 1].position > sig.height / 4 { keys.append(last) }
        last = new
        return .moved
    }

    struct Match { let offset: Int, header: Int, footer: Int }

    static func match(_ a: Signature, _ b: Signature) -> Match? {
        let h = a.height, bins = Signature.bins
        return a.px.withUnsafeBufferPointer { pa in
            b.px.withUnsafeBufferPointer { pb -> Match? in
                func rowSame(_ y: Int) -> Bool {
                    for i in 0..<bins where abs(Int(pa[y * bins + i]) - Int(pb[y * bins + i])) > 2 { return false }
                    return true
                }
                var top = 0
                while top < h, rowSame(top) { top += 1 }
                if top == h { return Match(offset: 0, header: 0, footer: 0) }
                var bottom = 0
                while bottom < h - top, rowSame(h - 1 - bottom) { bottom += 1 }

                // Колонки, которые не изменились вовсе, — фон или боковое меню.
                var active: [Int] = []
                for i in 0..<bins {
                    var changed = 0
                    for y in top..<(h - bottom) where abs(Int(pa[y * bins + i]) - Int(pb[y * bins + i])) > 6 { changed += 1 }
                    if changed > max(2, (h - top - bottom) / 200) { active.append(i) }
                }
                guard !active.isEmpty else { return Match(offset: 0, header: 0, footer: 0) }

                let from = top, to = h - bottom, span = to - from
                let minOverlap = max(span / 8, 24)
                guard span > minOverlap else { return nil }
                func cost(_ d: Int, rowStep: Int) -> Double {
                    // Строка y нового кадра — это строка y + d старого.
                    let y0 = max(from, from - d), y1 = min(to, to - d)
                    var sum = 0, n = 0, y = y0
                    while y < y1 {
                        for i in active { sum += abs(Int(pa[(y + d) * bins + i]) - Int(pb[y * bins + i])) }
                        n += active.count
                        y += rowStep
                    }
                    return n == 0 ? .infinity : Double(sum) / Double(n)
                }
                let step = max(1, span / 250)
                var rough: [(Int, Double)] = []
                for d in -(span - minOverlap)...(span - minOverlap) where d != 0 { rough.append((d, cost(d, rowStep: step))) }
                // Лучшие кандидаты проверяются по всем строкам; при равенстве берётся меньший сдвиг.
                rough.sort { $0.1 != $1.1 ? $0.1 < $1.1 : abs($0.0) < abs($1.0) }
                let best = rough.prefix(12).map { ($0.0, cost($0.0, rowStep: 1)) }
                    .min { $0.1 != $1.1 ? $0.1 < $1.1 : abs($0.0) < abs($1.0) }
                guard let best, best.1 < 2, best.1 < cost(0, rowStep: 1) * 0.5 else { return nil }
                return Match(offset: best.0, header: top, footer: bottom)
            }
        }
    }

    func result() -> CGImage? {
        var all = keys
        if let last { all.append(last) }
        guard let first = all.first, let end = all.last else { return nil }
        guard all.count > 1 else { return first.image }
        let w = first.image.width, h = first.signature.height
        let total = min(end.position + h, Self.maxHeight)
        let space = first.image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
            ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: w, height: total, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        for (i, key) in all.enumerated() {
            // Шапка берётся из первого кадра, подвал — из последнего.
            let top = i == 0 ? 0 : header
            let bottom = i == all.count - 1 ? h : h - footer
            guard bottom > top, let part = key.image.cropping(to: CGRect(x: 0, y: top, width: w, height: bottom - top))
            else { continue }
            ctx.draw(part, in: CGRect(x: 0, y: total - key.position - bottom, width: w, height: bottom - top))
        }
        return ctx.makeImage()
    }
}
