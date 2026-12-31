import Foundation

/// Таблица из распознанных ячеек.
struct Table: Equatable {
    let rows: [[String]]

    /// Пустые строки и столбцы движок иногда добавляет по краям, их не остаётся.
    init(_ cells: [[String]]) {
        let filled = cells.filter { $0.contains { !$0.isEmpty } }
        let width = filled.map(\.count).max() ?? 0
        let columns = (0..<width).filter { c in filled.contains { c < $0.count && !$0[c].isEmpty } }
        rows = Self.fixingDigits(filled.map { row in columns.map { $0 < row.count ? row[$0].joiningSign : "" } })
    }

    /// Одинокая буква «О» в столбце с числами — это ноль.
    private static func fixingDigits(_ rows: [[String]]) -> [[String]] {
        let numeric = (0..<(rows.first?.count ?? 0)).map { c in
            let filled = rows.map { $0[c] }.filter { !$0.isEmpty }
            return filled.count { $0.contains(where: \.isNumber) } * 2 > filled.count
        }
        return rows.map { row in
            row.enumerated().map { c, text in numeric[c] && ["О", "O", "о", "o"].contains(text) ? "0" : text }
        }
    }

    var width: Int { rows.first?.count ?? 0 }

    /// Две колонки статьи или меню рядом с текстом тоже стоят ровно, но таблицей не являются:
    /// длинные строки у них почти во всех столбцах.
    var looksLikeProse: Bool {
        let long = (0..<width).count { c in
            let lengths = rows.map { $0[c].count }.filter { $0 > 0 }
            return !lengths.isEmpty && lengths.reduce(0, +) / lengths.count > 30
        }
        return long > 0 && long >= width - 1
    }

    /// Для Excel, Numbers и простого текста.
    var tsv: String { rows.map { $0.joined(separator: "\t") }.joined(separator: "\n") }

    /// Для «Заметок», Word и почты.
    var html: String {
        "<table border=\"1\">" + rows.map { row in
            "<tr>" + row.map { "<td>\($0.escapedForHTML)</td>" }.joined() + "</tr>"
        }.joined() + "</table>"
    }
}

extension String {
    var escapedForHTML: String {
        replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
}
