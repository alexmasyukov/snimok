import CoreGraphics

/// Кадр прокрутки в сжатом виде: 64 значения яркости на каждую строку. По ним ищется сдвиг между кадрами.
///
/// Циклы по колонкам намеренно простые, без ветвлений и с постоянной длиной: так компилятор
/// сравнивает по 16 значений за раз. Перебор сдвигов — самое тяжёлое место во всей склейке.
struct FrameSignature: Equatable {
    private static let columns = 64

    let height: Int
    private let values: [UInt8]

    init?(_ image: CGImage) {
        let w = image.width, h = image.height, columns = Self.columns
        guard w >= columns, h > 0 else { return nil }
        var gray = [UInt8](repeating: 0, count: w * h)
        let drawn = gray.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        height = h
        values = [UInt8](unsafeUninitializedCapacity: h * columns) { out, count in
            for y in 0..<h {
                for c in 0..<columns {
                    let x0 = c * w / columns, x1 = (c + 1) * w / columns
                    var sum: UInt32 = 0
                    for x in x0..<x1 { sum &+= UInt32(gray[y * w + x]) }
                    out[y * columns + c] = UInt8(sum / UInt32(x1 - x0))
                }
            }
            count = h * columns
        }
    }

    struct Shift: Equatable {
        /// На сколько строк содержимое ушло вверх, и сколько строк сверху и снизу не двигались.
        let offset: Int, header: Int, footer: Int
        static let none = Shift(offset: 0, header: 0, footer: 0)
    }

    /// Сдвиг кадра `b` относительно `a`. `nil` — общего не нашлось.
    static func shift(from a: FrameSignature, to b: FrameSignature) -> Shift? {
        a.values.withUnsafeBufferPointer { x in
            b.values.withUnsafeBufferPointer { y in Pair(a: x.baseAddress!, b: y.baseAddress!, height: a.height).shift() }
        }
    }

    /// Два кадра, которые сравниваются.
    private struct Pair {
        let a: UnsafePointer<UInt8>, b: UnsafePointer<UInt8>
        let height: Int

        func shift() -> Shift? {
            var top = 0
            while top < height, isSame(top) { top += 1 }
            if top == height { return Shift.none }
            var bottom = 0
            while bottom < height - top, isSame(height - 1 - bottom) { bottom += 1 }
            let rows = top..<(height - bottom)

            let active = activeColumns(rows)
            guard active.count > 0 else { return Shift.none }
            let reach = rows.count - max(rows.count / 8, 24)
            guard reach > 0 else { return nil }
            typealias Candidate = (offset: Int, cost: Double)
            func candidate(_ offset: Int, step: Int) -> Candidate { (offset, cost(offset, rows, step: step, active)) }
            // При равенстве берётся меньший сдвиг.
            func isBetter(_ x: Candidate, _ y: Candidate) -> Bool {
                x.cost != y.cost ? x.cost < y.cost : abs(x.offset) < abs(y.offset)
            }
            // Сначала прикидка по части строк, потом лучшие проверяются по всем.
            let step = max(1, rows.count / 250)
            let rough = (-reach...reach).filter { $0 != 0 }.map { candidate($0, step: step) }.sorted(by: isBetter)
            let best = rough.prefix(12).map { candidate($0.offset, step: 1) }.min(by: isBetter)
            guard let best, best.cost < 2, best.cost < candidate(0, step: 1).cost * 0.5 else { return nil }
            return Shift(offset: best.offset, header: top, footer: bottom)
        }

        private func isSame(_ y: Int) -> Bool {
            let x = a + y * columns, y = b + y * columns
            var most: UInt8 = 0
            for i in 0..<columns { most = max(most, distance(x[i], y[i])) }
            return most <= 2
        }

        /// Маска колонок, где заметно изменилось больше двух строк (на высоких кадрах — больше 0,5%).
        /// Остальные — фон или боковое меню, они только мешали бы.
        private func activeColumns(_ rows: Range<Int>) -> (mask: [UInt8], count: Int) {
            var changed = [Int](repeating: 0, count: columns)
            for y in rows {
                for i in 0..<columns where distance(a[y * columns + i], b[y * columns + i]) > 6 { changed[i] += 1 }
            }
            let mask: [UInt8] = changed.map { $0 > max(2, rows.count / 200) ? .max : 0 }
            return (mask, mask.count { $0 != 0 })
        }

        /// Среднее различие, если строка `y` нового кадра — это строка `y + offset` старого.
        private func cost(_ offset: Int, _ rows: Range<Int>, step: Int, _ active: (mask: [UInt8], count: Int)) -> Double {
            let from = max(rows.lowerBound, rows.lowerBound - offset), to = min(rows.upperBound, rows.upperBound - offset)
            var total = 0, count = 0
            active.mask.withUnsafeBufferPointer { mask in
                for y in stride(from: from, to: to, by: step) {
                    let x = a + (y + offset) * columns, y = b + y * columns
                    var sum: UInt32 = 0
                    for i in 0..<columns { sum &+= UInt32(distance(x[i], y[i]) & mask[i]) }
                    total += Int(sum)
                    count += active.count
                }
            }
            return count == 0 ? .infinity : Double(total) / Double(count)
        }

        @inline(__always)
        private func distance(_ x: UInt8, _ y: UInt8) -> UInt8 { x > y ? x &- y : y &- x }
    }
}
