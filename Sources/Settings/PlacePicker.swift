import SwiftUI

/// Экран в миниатюре: точка — место уведомления. По клику пример переезжает туда.
struct PlacePicker: View {
    @Binding var place: Toast.Place
    private let size = CGSize(width: 208, height: 110)
    private let cell = CGSize(width: 52, height: 32)

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(.quaternary)
            RoundedRectangle(cornerRadius: 10).strokeBorder(.tertiary)
            ForEach(Toast.Place.allCases, id: \.self, content: dot)
        }
        .frame(width: size.width, height: size.height)
    }

    private func dot(_ p: Toast.Place) -> some View {
        let chosen = p == place
        return Button {
            place = p
            Toast.showPreview()
        } label: {
            Capsule()
                .fill(chosen ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                .frame(width: chosen ? 36 : 10, height: chosen ? 14 : 10)
                .frame(width: cell.width, height: cell.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(p.title)
        .accessibilityLabel(p.title)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .position(x: 4 + cell.width / 2 + (size.width - cell.width - 8) * p.unit.x,
                  y: 4 + cell.height / 2 + (size.height - cell.height - 8) * p.unit.y)
    }
}
