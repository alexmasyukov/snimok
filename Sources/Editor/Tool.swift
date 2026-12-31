import AppKit
import Carbon.HIToolbox

enum Tool: Int, CaseIterable {
    case move, pen, line, arrow, rect, ellipse, marker, text, pixelate

    var symbol: String { look.symbol }
    var title: String { look.title }
    /// Код клавиши, а не буква: работает и в русской раскладке.
    var keyCode: UInt16 { UInt16(look.key) }

    private var look: (symbol: String, title: String, key: Int) {
        switch self {
        case .move: ("arrow.up.and.down.and.arrow.left.and.right", "Двигать (V)", kVK_ANSI_V)
        case .pen: ("pencil", "Карандаш (P)", kVK_ANSI_P)
        case .line: ("line.diagonal", "Линия (L)", kVK_ANSI_L)
        case .arrow: ("arrow.up.right", "Стрелка (A)", kVK_ANSI_A)
        case .rect: ("rectangle", "Прямоугольник (R)", kVK_ANSI_R)
        case .ellipse: ("circle", "Круг (O)", kVK_ANSI_O)
        case .marker: ("highlighter", "Маркер (M)", kVK_ANSI_M)
        case .text: ("textformat", "Текст (T)", kVK_ANSI_T)
        case .pixelate: ("square.grid.3x3.fill", "Замылить пикселями (B)", kVK_ANSI_B)
        }
    }

    /// Готовые цвета. Последний выбранный запоминается.
    static let colors: [NSColor] = ([.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemBlue,
                                     .systemPurple, .black, .white] as [NSColor])
        .map { $0.usingColorSpace(.sRGB)! }
}
