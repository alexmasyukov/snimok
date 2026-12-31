import AppKit

/// Звук готового скриншота. Играют системные звуки macOS, своих файлов нет.
enum Shutter: String, CaseIterable, Identifiable, Storable {
    case none, camera, classic, tink, pop, bottle
    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: "Без звука"
        case .camera: "Затвор камеры"
        case .classic: "Как в macOS"
        case .tink: "Тонкий щелчок"
        case .pop: "Хлопок"
        case .bottle: "Бутылка"
        }
    }

    private var path: String? {
        let system = "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/"
        return switch self {
        case .none: nil
        case .camera: system + "Shutter.aif"
        case .classic: system + "Screen Capture.aif"
        case .tink: "/System/Library/Sounds/Tink.aiff"
        case .pop: "/System/Library/Sounds/Pop.aiff"
        case .bottle: "/System/Library/Sounds/Bottle.aiff"
        }
    }

    @MainActor private static var loaded: [Shutter: NSSound] = [:]

    @MainActor var sound: NSSound? {
        if let ready = Self.loaded[self] { return ready }
        let sound = path.flatMap { NSSound(contentsOfFile: $0, byReference: true) }
        Self.loaded[self] = sound
        return sound
    }

    @MainActor func play() {
        sound?.stop() // иначе второй снимок подряд промолчит
        sound?.play()
    }
}
