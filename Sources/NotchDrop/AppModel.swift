import AppKit
import Combine
import Foundation

@MainActor
final class AppModel: ObservableObject {
    let music = MusicController()
    let screenshots = ScreenshotStore()
    let clipboard = ClipboardStore()
    let todos = TodoStore()
    let calendar = CalendarController()

    @Published var toast: String?
    private var toastTimer: Timer?

    init() {
        let shelf = screenshots
        clipboard.onImageCaptured = { [weak shelf] image in
            _ = shelf?.importClipboardImage(image)
        }
        music.start()
        clipboard.start()
    }

    func showToast(_ message: String) {
        toastTimer?.invalidate()
        toast = message
        toastTimer = Timer.scheduledTimer(withTimeInterval: 2.2, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.toast = nil }
        }
    }

    func stop() {
        music.stop()
        clipboard.stop()
        calendar.stop()
        toastTimer?.invalidate()
    }
}

enum AppDirectories {
    static let root: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let url = base.appendingPathComponent("NotchDrop", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static let screenshots: URL = directory(named: "Screenshots")
    static let clipboard: URL = directory(named: "Clipboard")

    private static func directory(named name: String) -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
