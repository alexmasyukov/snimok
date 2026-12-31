import Carbon.HIToolbox

/// Всё, что запускается хоткеем или из меню.
enum Action: String, CaseIterable, Identifiable {
    case area, screen, scroll, ocr, video, videoScreen

    var id: String { rawValue }
    var isVideo: Bool { self == .video || self == .videoScreen }

    var title: String {
        switch self {
        case .area: "Скриншот области"
        case .screen: "Скриншот всего экрана"
        case .scroll: "Скриншот с прокруткой"
        case .ocr: "Распознать текст"
        case .video: "Запись области"
        case .videoScreen: "Запись всего экрана"
        }
    }

    var symbol: String {
        switch self {
        case .area: "rectangle.dashed"
        case .screen: "display"
        case .scroll: "arrow.up.and.down.square"
        case .ocr: "text.viewfinder"
        case .video: "record.circle"
        case .videoScreen: "video"
        }
    }

    /// Подсказка поверх экрана, пока область не выбрана.
    var hint: String {
        switch self {
        case .area: "Выдели область. Esc — отмена"
        case .scroll: "Выдели область, которую будешь прокручивать"
        case .ocr: "Выдели текст, таблицу или QR-код — всё сразу попадёт в буфер"
        case .video: "Выдели область для записи"
        case .screen, .videoScreen: ""
        }
    }

    /// Скриншот открывает редактор, остальным нужна только область.
    var canvasMode: CanvasMode { self == .area || self == .screen ? .edit : .pick }

    var defaultHotKey: HotKey {
        let key = switch self {
        case .area: kVK_ANSI_9
        case .screen: kVK_ANSI_0
        case .scroll: kVK_ANSI_7
        case .ocr: kVK_ANSI_8
        case .video, .videoScreen: kVK_ANSI_6
        }
        return HotKey(keyCode: key, modifiers: self == .videoScreen ? cmdKey | optionKey : cmdKey | shiftKey)
    }
}
