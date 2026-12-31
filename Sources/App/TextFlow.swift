import AppKit

/// Распознаёт текст в фоне и кладёт его в буфер.
@MainActor
enum TextFlow {
    static func copyText(from image: CGImage) {
        Task {
            let notice = Task {
                try await Task.sleep(for: .seconds(1))
                Toast.show("Распознаю…", detail: "Первый раз после установки или обновления это может занять минуту-полторы. Текст сам попадёт в буфер.",
                           symbol: "hourglass", seconds: 120)
            }
            let result = await Task.detached(priority: .userInitiated) { Result { try OCR.recognize(image) } }.value
            notice.cancel()
            switch result {
            case .success(""): Toast.show("Текст не распознан", symbol: "text.magnifyingglass")
            case .success(let text):
                Output.copy(text)
                Toast.show("Текст распознан")
            case .failure(let error): Toast.error("Текст не распознан", error)
            }
        }
    }
}
