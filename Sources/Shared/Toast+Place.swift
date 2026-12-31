import CoreGraphics

extension Toast {
    /// Место на экране: углы и середины сторон.
    enum Place: String, CaseIterable, Storable {
        case topLeft, top, topRight, left, right, bottomLeft, bottom, bottomRight

        /// Доля ширины и высоты: 0 — слева и сверху, 1 — справа и снизу.
        var unit: CGPoint {
            switch self {
            case .topLeft: CGPoint(x: 0, y: 0)
            case .top: CGPoint(x: 0.5, y: 0)
            case .topRight: CGPoint(x: 1, y: 0)
            case .left: CGPoint(x: 0, y: 0.5)
            case .right: CGPoint(x: 1, y: 0.5)
            case .bottomLeft: CGPoint(x: 0, y: 1)
            case .bottom: CGPoint(x: 0.5, y: 1)
            case .bottomRight: CGPoint(x: 1, y: 1)
            }
        }

        var title: String {
            switch self {
            case .topLeft: "Слева сверху"
            case .top: "Сверху"
            case .topRight: "Справа сверху"
            case .left: "Слева"
            case .right: "Справа"
            case .bottomLeft: "Слева снизу"
            case .bottom: "Снизу"
            case .bottomRight: "Справа снизу"
            }
        }

        /// Левый нижний угол сообщения в координатах экрана (y вверх).
        func origin(_ size: CGSize, in area: CGRect) -> CGPoint {
            let free = area.insetBy(dx: 24, dy: 24)
            return CGPoint(x: (free.minX + (free.width - size.width) * unit.x).rounded(),
                           y: (free.minY + (free.height - size.height) * (1 - unit.y)).rounded())
        }
    }
}
