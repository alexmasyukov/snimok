import AppKit
import SwiftUI

/// Вкладка «Скриншоты»: куда и как сохранять, размер панелей.
struct ShotSettings: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Section("Сохранение") {
            FolderRow(folder: $settings.folder)
            Toggle("Масштабировать для Retina", isOn: $settings.downscaleRetina)
                .help("Картинка получается того же размера, что на экране: пикселей по ширине и высоте вдвое меньше")
            Picker("Звук при скриншоте", selection: $settings.shutter) {
                ForEach(Shutter.allCases) { Text($0.title).tag($0) }
            }
            .onChange(of: settings.shutter) { _, sound in sound.play() }
        }
        Section("Панели") {
            LabeledContent("Размер") {
                Slider(value: $settings.panelScale, in: Settings.panelScales).frame(width: 200)
                Text("\(Int((settings.panelScale * 100).rounded()))%").monospacedDigit().frame(width: 44, alignment: .trailing)
            }
            PanelSample(scale: settings.panelScale).frame(maxWidth: .infinity).frame(height: 76)
        }
    }
}

/// Настоящая панель в натуральную величину, только без действий.
private struct PanelSample: NSViewRepresentable {
    let scale: CGFloat

    final class Holder: NSView {
        let bar = Toolbar.sample()

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            bar.setFrameOrigin(CGPoint(x: ((bounds.width - bar.frame.width) / 2).rounded(),
                                       y: ((bounds.height - bar.frame.height) / 2).rounded()))
        }
    }

    func makeNSView(context: Context) -> Holder {
        let holder = Holder()
        holder.addSubview(holder.bar)
        return holder
    }

    func updateNSView(_ holder: Holder, context: Context) {
        holder.bar.resize(scale)
        holder.needsLayout = true
    }
}
