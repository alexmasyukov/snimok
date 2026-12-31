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
            do {
                copy(try await Toast.whileSlow("Распознаю таблицу…") {
                    await preparing?.value
                    return try await Task.detached(priority: .userInitiated) { try await TableReader.find(in: image) }.value
                })
            } catch { Toast.error("Таблица не распознана", error) }
        }
    }

    private static func copy(_ tables: [Table]) {
        guard !tables.isEmpty else { return Toast.show("Таблица не найдена", symbol: "tablecells") }
        Output.copy(tables.map(\.tsv).joined(separator: "\n\n"), html: Table.html(tables))
        Toast.show("Таблица распознана", symbol: "tablecells")
    }
}
