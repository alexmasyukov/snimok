import Foundation

/// Как запущено приложение: обычно или с проверкой, `--selftest <папка>`, `--livetest <отчёт>`, `--bench <отчёт>`.
enum Launch: String {
    case app, selfTest = "--selftest", liveTest = "--livetest", bench = "--bench"

    static let mode = [selfTest, liveTest, bench].first { value(of: $0.rawValue) != nil } ?? .app
    /// Куда складывать результаты проверки.
    static var output: URL { URL(fileURLWithPath: value(of: mode.rawValue) ?? "") }

    static func value(of name: String) -> String? {
        let args = CommandLine.arguments
        return args.firstIndex(of: name).flatMap { args.count > $0 + 1 ? args[$0 + 1] : nil }
    }
}
