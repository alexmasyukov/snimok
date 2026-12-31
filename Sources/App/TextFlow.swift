import AppKit

/// Распознаёт выделенное в фоне и кладёт в буфер: текст или содержимое кода.
@MainActor
enum TextFlow {
    static func copyText(from image: CGImage) {
        Task {
            do {
                copy(try await Toast.whileSlow("Распознаю…") {
                    try await Task.detached(priority: .userInitiated) { try Recognizer.recognize(image) }.value
                })
            } catch { Toast.error("Текст не распознан", error) }
        }
    }

    private static func copy(_ found: Recognition) {
        switch found {
        case .nothing: Toast.show("Текст не распознан", symbol: "text.magnifyingglass")
        case .text(let text):
            Output.copy(text)
            Toast.show("Текст распознан")
        case .codes(let codes):
            Output.copy(codes.map(\.text).joined(separator: "\n"))
            Toast.show(codes.allSatisfy(\.isQR) ? "QR-код распознан" : "Штрихкод распознан", symbol: "qrcode")
        }
    }
}
