import AppKit
import AVFoundation
import Carbon.HIToolbox

/// Настоящая запись экрана. Файлы удаляются сразу после проверки.
extension LiveTest {
    private func record(_ screen: NSScreen, _ rect: CGRect?, _ options: VideoOptions, seconds: Double) async throws -> URL {
        var recorder: Recorder?
        let folder = report.deletingLastPathComponent().appendingPathComponent("live-video")
        return try await withCheckedThrowingContinuation { done in
            recorder = Recorder(screen: screen, area: rect, options: options, folder: folder) { result, _ in
                done.resume(with: result)
                recorder = nil
            }
            if options.systemAudio {
                DispatchQueue.main.asyncAfter(deadline: .now() + seconds / 2) {
                    _ = try? Process.run(URL(fileURLWithPath: "/usr/bin/afplay"), arguments: ["-v", "0.2", "/System/Library/Sounds/Tink.aiff"])
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { recorder?.finish() }
        }
    }

    private func still(_ url: URL, at seconds: Double) async throws -> CGImage {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        g.requestedTimeToleranceAfter = .zero
        return try await g.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
    }

    private func peak(_ url: URL) async throws -> Int {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return -1 }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
        reader.add(output)
        reader.startReading()
        var top = 0
        while let block = output.copyNextSampleBuffer()?.dataBuffer {
            let data = try block.dataBytes()
            data.withUnsafeBytes { for v in $0.bindMemory(to: Int16.self) { top = max(top, abs(Int(v))) } }
        }
        return top
    }

    func video(_ screen: NSScreen) async throws {
        let rect = CGRect(x: screen.frame.midX - 200, y: screen.frame.height / 2 - 150, width: 400, height: 300)
        // Своё яркое окно поверх области: в видео его быть не должно.
        let own = NSWindow(contentRect: CGRect(x: rect.minX, y: screen.frame.maxY - rect.maxY, width: 400, height: 300),
                           styleMask: .borderless, backing: .buffered, defer: false)
        own.isReleasedWhenClosed = false
        own.level = .floating
        own.backgroundColor = .magenta
        own.orderFrontRegardless()
        let home = NSEvent.mouseLocation, top = NSScreen.screens[0].frame.height
        CGWarpMouseCursorPosition(CGPoint(x: screen.frame.midX, y: top - screen.frame.midY))
        CGAssociateMouseAndMouseCursorPosition(1)
        defer {
            CGWarpMouseCursorPosition(CGPoint(x: home.x, y: top - home.y))
            own.orderOut(nil)
            try? FileManager.default.removeItem(at: report.deletingLastPathComponent().appendingPathComponent("live-video"))
        }
        try await prompts(screen, rect)
        let plain = try await Capture.image(of: screen, rect: rect, own: .hidden)

        var options = VideoOptions()
        options.showsClicks = true
        options.systemAudio = true
        let first = try await record(screen, rect, options, seconds: 2)
        let length = try await AVURLAsset(url: first).load(.duration).seconds
        let shot = try await still(first, at: length - 0.3)
        // Под областью чужое окно. Если оно изменилось за время записи, видео похоже на снимок до неё или после.
        let after = try await Capture.image(of: screen, rect: rect, own: .hidden)
        let base = shot.difference(from: plain) < shot.difference(from: after) ? plain : after
        let off = shot.difference(from: base), tone = shot.brightness - base.brightness
        check("видео области со звуком", abs(length - 2) < 0.5 && shot.width == plain.width && shot.height == plain.height && first.pathExtension == "mp4",
              String(format: "%.2f с, %d×%d", length, shot.width, shot.height))
        check("в видео то, что на экране, без своих окон", off < 0.01, String(format: "отличается %.4f", off))
        check("видео не светлее и не темнее экрана", abs(tone) < 2, String(format: "разница %+.1f из 255", tone))
        let loud = try await peak(first)
        check("системный звук записан", loud > 100, "пик \(loud)")

        options.showsCursor = false
        options.systemAudio = false
        let second = try await record(screen, rect, options, seconds: 1)
        let bare = try await still(second, at: 0.5)
        let silent = try await peak(second)
        let middle = CGRect(x: shot.width / 2 - 20, y: shot.height / 2 - 20, width: 60, height: 60)
        let cursor = shot.cropping(to: middle)!.difference(from: bare.cropping(to: middle)!)
        let none = base.cropping(to: middle)!.difference(from: bare.cropping(to: middle)!)
        check("курсор виден только с галочкой", cursor > 0.03 && none < 0.03, String(format: "с ним %.3f, без него %.3f", cursor, none))
        check("без галочки звука нет", silent == -1)

        options = VideoOptions(format: .mov, codec: .hevc, quality: .low, fps: 30)
        let third = try await record(screen, nil, options, seconds: 1)
        let full = try await still(third, at: 0.3), size = options.frameSize(points: screen.frame.size, scale: screen.backingScaleFactor)
        check("видео всего экрана, HEVC", CGFloat(full.width) == size.width && CGFloat(full.height) == size.height && third.pathExtension == "mov",
              "\(full.width)×\(full.height)")
    }

    /// Хоткеи записи и выход из приложения посреди неё.
    func videoFlow(_ screen: NSScreen) async throws {
        let folder = report.deletingLastPathComponent().appendingPathComponent("live-video")
        defer { try? FileManager.default.removeItem(at: folder) }
        Settings.shared.videoFolder = folder
        var log: [Bool] = []
        let flow = VideoFlow()
        flow.onRecording = { log.append($0) }
        let nothing = !flow.stop() && !flow.confirm(.videoScreen)
        flow.offer(screen, area: CGRect(x: 100, y: 100, width: 200, height: 200))
        let other = !flow.confirm(.videoScreen) && !flow.confirm(.video) // кнопка области убрана
        flow.offer(screen, area: nil)
        let waits = !flow.isRecording
        let starts = flow.confirm(.videoScreen) && flow.isRecording
        try await Task.sleep(for: .milliseconds(800))
        await flow.finish()
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let length = files.isEmpty ? 0 : try await AVURLAsset(url: files[0]).load(.duration).seconds
        check("весь экран: хоткей показывает кнопку, второй раз начинает, выход дописывает файл",
              nothing && other && waits && starts && log == [true, false] && files.count == 1 && length > 0.3,
              String(format: "%@ %@ %@ %@, %.2f с", "\(nothing)", "\(other)", "\(waits)", "\(starts)", length))
    }

    /// Ни область, ни весь экран не пишутся, пока не нажата кнопка.
    private func prompts(_ screen: NSScreen, _ rect: CGRect) async throws {
        for area in [rect, nil] {
            var log: [String] = []
            for (code, key) in [(kVK_Return, "\r"), (kVK_Escape, "\u{1b}")] {
                let before = log
                let prompt = RecordPrompt(screen: screen, area: area, onStart: { log.append("старт") }, onCancel: { log.append("отмена") })
                let panel = prompt.region!.controls
                try await Task.sleep(for: .milliseconds(150))
                if log != before || !panel.isVisible || !panel.isKeyWindow { log.append("панелька не ждёт") }
                NSApp.sendEvent(.key(code, key, in: panel))
                if panel.isVisible { log.append("панелька осталась") }
            }
            check("запись \(area == nil ? "экрана" : "области") ждёт кнопки, Enter начинает, Esc отменяет", log == ["старт", "отмена"],
                  log.joined(separator: ", "))
        }
    }
}
