import CoreGraphics
import Vision

/// QR-коды и штрихкоды.
enum Codes {
    struct Found: Equatable {
        let text: String
        let isQR: Bool
        /// Какую долю выделенной области занимает код.
        let share: CGFloat
    }

    /// Виды с контрольной суммой: остальные Vision может увидеть в обычных полосках.
    private static let kinds: [VNBarcodeSymbology] = [
        .qr, .microQR, .aztec, .dataMatrix, .pdf417, .microPDF417,
        .ean13, .ean8, .upce, .code128, .code93, .itf14, .gs1DataBar, .gs1DataBarExpanded,
    ]

    /// Слева направо, сверху вниз, без повторов.
    static func find(in image: CGImage) throws -> [Found] {
        guard let prepared = Prepared(image, scale: 1) else { return [] }
        let request = VNDetectBarcodesRequest()
        request.symbologies = try request.supportedSymbologies().filter(kinds.contains)
        try VNImageRequestHandler(cgImage: prepared.image).perform([request])
        let area = CGFloat(image.width * image.height)
        let found = (request.results ?? []).compactMap { code -> (Found, CGRect)? in
            guard let text = code.payloadStringValue, !text.isEmpty else { return nil }
            let box = prepared.original(code.boundingBox)
            return (Found(text: text, isQR: code.symbology == .qr || code.symbology == .microQR, share: box.width * box.height / area), box)
        }.sorted { a, b in
            abs(a.1.midY - b.1.midY) > min(a.1.height, b.1.height) / 2 ? a.1.midY < b.1.midY : a.1.minX < b.1.minX
        }.map(\.0)
        return found.enumerated().filter { i, code in !found[..<i].contains { $0.text == code.text } }.map(\.element)
    }
}
