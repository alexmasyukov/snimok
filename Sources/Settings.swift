import Combine
import Foundation

final class Settings: ObservableObject {
    static let shared = Settings()
    private let defaults = UserDefaults.standard

    @Published var folder: URL { didSet { defaults.set(folder.path, forKey: "folder") } }
    /// Сохранять картинку размером как на экране, а не в полном разрешении Retina.
    @Published var downscaleRetina: Bool { didSet { defaults.set(downscaleRetina, forKey: "downscaleRetina") } }
    @Published var toastPlace: Toast.Place { didSet { defaults.set(toastPlace.rawValue, forKey: "toastPlace") } }
    @Published var videoFolder: URL { didSet { defaults.set(videoFolder.path, forKey: "videoFolder") } }
    @Published var video: VideoOptions { didSet { defaults.set(try? JSONEncoder().encode(video), forKey: "video") } }
    @Published var shutter: Shutter { didSet { defaults.set(shutter.rawValue, forKey: "shutter") } }
    /// Значок только в строке меню, без Dock.
    @Published var hidesDockIcon: Bool { didSet { defaults.set(hidesDockIcon, forKey: "hidesDockIcon") } }
    @Published private var hotKeys: [Action: HotKey] = [:]

    private init() {
        downscaleRetina = defaults.bool(forKey: "downscaleRetina")
        videoFolder = defaults.string(forKey: "videoFolder").map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0]
        video = defaults.data(forKey: "video").flatMap { try? JSONDecoder().decode(VideoOptions.self, from: $0) } ?? VideoOptions()
        shutter = defaults.string(forKey: "shutter").flatMap(Shutter.init) ?? .none
        hidesDockIcon = defaults.object(forKey: "hidesDockIcon") as? Bool ?? true
        toastPlace = defaults.string(forKey: "toastPlace").flatMap(Toast.Place.init) ?? .bottom
        folder = defaults.string(forKey: "folder").map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Screenshots")
        for action in Action.allCases {
            if let data = defaults.data(forKey: "hotkey." + action.rawValue),
               let key = try? JSONDecoder().decode(HotKey.self, from: data) {
                hotKeys[action] = key
            }
        }
    }

    func hotKey(for action: Action) -> HotKey { hotKeys[action] ?? action.defaultHotKey }

    func setHotKey(_ key: HotKey, for action: Action) {
        hotKeys[action] = key
        defaults.set(try? JSONEncoder().encode(key), forKey: "hotkey." + action.rawValue)
    }

    // Последние цвет и толщина в редакторе. Инструмент не запоминается: каждый снимок начинается со стрелки.
    var colorIndex: Int {
        get { defaults.integer(forKey: "colorIndex") }
        set { defaults.set(newValue, forKey: "colorIndex") }
    }
    /// Размер панелей редактора, 1 — исходный.
    var panelScale: Double {
        get { defaults.object(forKey: "panelScale") as? Double ?? 1.2 }
        set {
            objectWillChange.send()
            let k = min(max(newValue, Toolbar.scales.lowerBound), Toolbar.scales.upperBound)
            defaults.set((k * 20).rounded() / 20, forKey: "panelScale")
        }
    }
    var lineWidth: CGFloat {
        get { defaults.object(forKey: "lineWidth") as? CGFloat ?? 4 }
        set { defaults.set(newValue, forKey: "lineWidth") }
    }
}
