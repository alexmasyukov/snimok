import AppKit

/// Проверка без доступа к экрану: `Снимок --selftest <папка>`. Картинки для просмотра глазами остаются в папке.
@MainActor
enum SelfTest {
    private static var failures = 0

    /// Части независимы: `--part editor|scroll|ocr|tables|video` запускает одну.
    private static let parts: [(name: String, run: @MainActor (URL) -> Void)] = [
        ("editor", { out in
            editor(out)
            interface(out)
            settings(out)
        }),
        ("scroll", stitching),
        ("ocr", { _ in
            engineFailures()
            plainText()
            foreignLetters()
            shortText()
            codes()
        }),
        ("tables", { _ in tables() }),
        ("video", video),
    ]

    static func run(output: URL, part: String?) -> Bool {
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for p in parts where part == nil || part == p.name { p.run(output) }
        print(failures == 0 ? "ALL OK" : "FAILED: \(failures)")
        return failures == 0
    }

    static func check(_ name: String, _ ok: Bool, _ info: String = "") {
        print((ok ? "ok    " : "FAIL  ") + name + (info.isEmpty ? "" : "  " + info))
        if !ok { failures += 1 }
    }

    /// Дожидается фоновой работы, не выходя из обычной проверки.
    static func wait<T: Sendable>(_ work: @escaping @Sendable () async -> T) -> T {
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var result: T? // пишется до сигнала, читается после него
        Task.detached {
            result = await work()
            done.signal()
        }
        done.wait()
        return result!
    }
}
