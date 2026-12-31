import AppKit

/// Распознаёт выделенное в фоне и кладёт в буфер: текст, таблицу или содержимое кода.
@MainActor
enum TextFlow {
    static func copyText(from image: CGImage) {
        Task {
            let notice = Task {
                try await Task.sleep(for: .seconds(1))
                Toast.show("Распознаю…", detail: "Первый раз после установки или обновления это может занять минуту-полторы. Результат сам попадёт в буфер.",
                           symbol: "hourglass", seconds: 120)
            }
            let result = await Task.detached(priority: .userInitiated) { () -> Result<Recognition, Error> in
                do { return .success(try await Recognizer.recognize(image)) } catch { return .failure(error) }
            }.value
            notice.cancel()
            switch result {
            case .success(let found): copy(found)
            case .failure(let error): Toast.error("Текст не распознан", error)
            }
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
        case .table(let plain, let html):
            Output.copy(plain, html: html)
            Toast.show("Таблица распознана", symbol: "tablecells")
        }
    }
}
