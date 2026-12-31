import Combine
import Foundation

@MainActor
final class Settings: ObservableObject {
    /// Проверки работают на своих настройках в памяти и настройки пользователя не трогают.
    static let shared = Settings(defaults: Launch.mode == .app ? .standard : nil)
    static let panelScales = 0.8...2.0
    static let lineWidths: ClosedRange<CGFloat> = 1...20

    /// Без хранилища значения живут только в памяти.
    let defaults: UserDefaults?
    private var hotKeys: [String: HotKey] = [:]

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        // Кто менял клавиши до появления раскладок, остаётся при своих: они лежат в базовой.
        let hasOldKeys = Action.allCases.contains { defaults?.object(forKey: HotKeyLayout.basic.storageKey(for: $0)) != nil }
        if hasOldKeys, defaults?.object(forKey: "hotKeyLayout") == nil { hotKeyLayout = .basic }
    }

    // Скриншоты
    @Stored("folder") var folder = Settings.home(.picturesDirectory).appendingPathComponent("Screenshots")
    /// Сохранять картинку размером как на экране, а не в полном разрешении Retina.
    @Stored("downscaleRetina") var downscaleRetina = false
    @Stored("shutter") var shutter = Shutter.none

    // Видео
    @Stored("videoFolder") var videoFolder = Settings.home(.moviesDirectory)
    @Stored("video") var video = VideoOptions()

    // Приложение
    @Stored("hotKeyLayout") var hotKeyLayout = HotKeyLayout.shiftCommand
    @Stored("toastPlace") var toastPlace = Toast.Place.bottom
    /// Значок только в строке меню, без Dock.
    @Stored("hidesDockIcon") var hidesDockIcon = true

    // Последние цвет и толщина в редакторе. Инструмент не запоминается: каждый снимок начинается со стрелки.
    @Stored("colorIndex") var colorIndex = 0
    @Stored("lineWidth") var lineWidth: CGFloat = 4
    @Stored("panelScale") private var exactScale = 1.2

    /// Размер панелей редактора шагами по 5%, 1 — исходный.
    var panelScale: Double {
        get { exactScale }
        set { exactScale = (newValue.clamped(to: Self.panelScales) * 20).rounded() / 20 }
    }

    func hotKey(for action: Action) -> HotKey {
        let name = hotKeyLayout.storageKey(for: action)
        if let key = hotKeys[name] { return key }
        let key = defaults?.object(forKey: name).flatMap(HotKey.restored) ?? hotKeyLayout.hotKey(for: action)
        hotKeys[name] = key
        return key
    }

    /// Меняет сочетание только в выбранной раскладке.
    func setHotKey(_ key: HotKey, for action: Action) {
        objectWillChange.send()
        let name = hotKeyLayout.storageKey(for: action)
        hotKeys[name] = key
        defaults?.set(key.raw, forKey: name)
    }

    private static func home(_ folder: FileManager.SearchPathDirectory) -> URL {
        FileManager.default.urls(for: folder, in: .userDomainMask)[0]
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
