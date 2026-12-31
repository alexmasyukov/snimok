import Carbon.HIToolbox

/// Набор горячих клавиш на выбор. У каждой раскладки свои правки, поэтому переключение ничего не теряет.
enum HotKeyLayout: String, CaseIterable, Identifiable, Storable {
    case shiftCommand, basic

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shiftCommand: "Shift + Command"
        case .basic: "Базовая, с цифрами"
        }
    }

    func hotKey(for action: Action) -> HotKey {
        switch self {
        case .shiftCommand: Self.shiftCommandKey(action)
        case .basic: Self.basicKey(action)
        }
    }

    /// Под каким именем хранится своё сочетание. Раньше раскладка была одна, базовая, её имена прежние.
    func storageKey(for action: Action) -> String {
        switch self {
        case .shiftCommand: "hotkey.shiftCommand." + action.rawValue
        case .basic: "hotkey." + action.rawValue
        }
    }

    /// Всё под левой рукой: буквы для области, цифры для всего экрана.
    /// ⇧⌘Z, ⇧⌘S и ⇧⌘A нужны редактору, ⇧⌘F, ⇧⌘Q и ⇧⌘3–7 — системе, ⇧⌘V, ⇧⌘T, ⇧⌘R и ⇧⌘W — браузерам.
    private static func shiftCommandKey(_ action: Action) -> HotKey {
        let key = switch action {
        case .area: kVK_ANSI_X
        case .ocr: kVK_ANSI_C
        case .table: kVK_ANSI_E // Excel
        case .scroll: kVK_ANSI_D // down
        case .video: kVK_ANSI_B
        case .screen: kVK_ANSI_1
        case .videoScreen: kVK_ANSI_2
        }
        return HotKey(keyCode: key, modifiers: cmdKey | shiftKey)
    }

    private static func basicKey(_ action: Action) -> HotKey {
        let key = switch action {
        case .area: kVK_ANSI_9
        case .screen: kVK_ANSI_0
        case .scroll: kVK_ANSI_7
        case .ocr, .table: kVK_ANSI_8
        case .video, .videoScreen: kVK_ANSI_6
        }
        let isSecond = action == .videoScreen || action == .table // та же цифра, но с ⌥
        return HotKey(keyCode: key, modifiers: isSecond ? cmdKey | optionKey : cmdKey | shiftKey)
    }
}
