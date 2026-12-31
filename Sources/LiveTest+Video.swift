import AppKit
import AVFoundation

/// Настоящая запись экрана. Файлы удаляются сразу после проверки.
extension LiveTest {
    @MainActor
    private func record(_ screen: NSScreen, _ rect: CGRect?, _ options: VideoOptions, seconds: Double) async throws -> URL {
        var recorder: Recorder?
        let folder = report.deletingLastPathComponent().appendingPathComponent("live-video")
        return try await withCheckedThrowingContinuation { done in
            recorder = Recorder(screen: screen, rect: rect, options: options, folder: folder) { result, _ in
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

    /// Доля заметно разных байтов.
    private func difference(_ a: CGImage, _ b: CGImage) -> Double {
        let x = SelfTest.bytes(a), y = SelfTest.bytes(b)
        guard x.count == y.count else { return 1 }
        return Double(zip(x, y).reduce(0) { $0 + (abs(Int($1.0) - Int($1.1)) > 40 ? 1 : 0) }) / Double(x.count)
    }

    @MainActor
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
        var log: [String] = []
        for key in ["\r", "\u{1b}"] {
            let prompt = RecordPrompt(screen: screen, rect: rect, onStart: { log.append("старт") }, onCancel: { log.append("отмена") })
            let panel = prompt.region!.controls
            try await Task.sleep(for: .milliseconds(150))
            if !log.isEmpty && key == "\r" || !panel.isVisible || !panel.isKeyWindow { log.append("панелька не ждёт") }
            let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                                     context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: key == "\r" ? 36 : 53)!
            NSApp.sendEvent(e)
            if panel.isVisible { log.append("панелька осталась") }
        }
        check("запись ждёт кнопки, Enter начинает, Esc отменяет", log == ["старт", "отмена"], log.joined(separator: ", "))
        let plain = try await Capture.image(of: screen, rect: rect, hidingSelf: true)

        var options = VideoOptions()
        options.showsClicks = true
        options.systemAudio = true
        let first = try await record(screen, rect, options, seconds: 2)
        let length = try await AVURLAsset(url: first).load(.duration).seconds
        let shot = try await still(first, at: length - 0.3)
        let off = difference(shot, plain)
        check("видео области со звуком", abs(length - 2) < 0.5 && shot.width == plain.width && shot.height == plain.height && first.pathExtension == "mp4",
              String(format: "%.2f с, %d×%d", length, shot.width, shot.height))
        check("в видео то, что на экране, без своих окон", off < 0.03, String(format: "отличается %.4f", off))
        let loud = try await peak(first)
        check("системный звук записан", loud > 100, "пик \(loud)")

        options.showsCursor = false
        options.systemAudio = false
        let second = try await record(screen, rect, options, seconds: 1)
        let bare = try await still(second, at: 0.5)
        let silent = try await peak(second)
        let middle = CGRect(x: shot.width / 2 - 20, y: shot.height / 2 - 20, width: 60, height: 60)
        let cursor = difference(shot.cropping(to: middle)!, bare.cropping(to: middle)!)
        let none = difference(plain.cropping(to: middle)!, bare.cropping(to: middle)!)
        check("курсор виден только с галочкой", cursor > 0.03 && none < 0.03, String(format: "с ним %.3f, без него %.3f", cursor, none))
        check("без галочки звука нет", silent == -1)

        options = VideoOptions(format: .mov, codec: .hevc, quality: .low, fps: 30)
        let third = try await record(screen, nil, options, seconds: 1)
        let full = try await still(third, at: 0.3), size = options.frameSize(points: screen.frame.size, scale: screen.backingScaleFactor)
        check("видео всего экрана, HEVC", CGFloat(full.width) == size.width && CGFloat(full.height) == size.height && third.pathExtension == "mov",
              "\(full.width)×\(full.height)")
    }
}
