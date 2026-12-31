import AppKit

/// Отдельная клавиша для таблиц: распознаёт выделенное в фоне и кладёт в буфер.
@MainActor
enum TableFlow {
    private static var preparing: Task<Void, Never>?

    static var isSupported: Bool {
        if #available(macOS 26.0, *) { true } else { false }
    }

    /// Модель таблиц тяжёлая, поэтому готовится не при запуске, а по первому нажатию, пока выделяют область.
    static func prepare() {
        guard #available(macOS 26.0, *), preparing == nil else { return }
        preparing = Task.detached(priority: .userInitiated) { await TableReader.warmUp() }
    }

    static func copyTable(from image: CGImage) {
        guard #available(macOS 26.0, *) else { return }
        prepare()
        Task {
            let notice = Task {
                try await Task.sleep(for: .seconds(1))
                Toast.show("Распознаю таблицу…", detail: "Первый раз после установки или обновления это может занять минуту-полторы. Результат сам попадёт в буфер.",
                           symbol: "hourglass", seconds: 120)
            }
            await preparing?.value
            let result = await Task.detached(priority: .userInitiated) { () -> Result<[Table], Error> in
                do { return .success(try await TableReader.find(in: image)) } catch { return .failure(error) }
            }.value
            notice.cancel()
            switch result {
            case .success(let tables) where tables.isEmpty: Toast.show("Таблица не найдена", symbol: "tablecells")
            case .success(let tables):
                Output.copy(tables.map(\.tsv).joined(separator: "\n\n"), html: Table.html(tables))
                Toast.show("Таблица распознана", symbol: "tablecells")
            case .failure(let error): Toast.error("Таблица не распознана", error)
            }
        }
    }
}
