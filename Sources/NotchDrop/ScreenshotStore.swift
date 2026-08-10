import AppKit
import Foundation

struct ScreenshotItem: Identifiable, Hashable {
    let url: URL
    let createdAt: Date

    var id: URL { url }
}

enum ScreenshotMode {
    case fullScreen
    case selection
}

@MainActor
final class ScreenshotStore: ObservableObject {
    @Published private(set) var items: [ScreenshotItem] = []
    @Published private(set) var isCapturing = false
    private var captureProcess: Process?

    init() {
        reload()
    }

    func reload() {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: AppDirectories.screenshots,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        )) ?? []

        items = urls.compactMap { url in
            guard ["png", "jpg", "jpeg"].contains(url.pathExtension.lowercased()) else { return nil }
            let values = try? url.resourceValues(forKeys: keys)
            guard values?.isRegularFile == true else { return nil }
            return ScreenshotItem(url: url, createdAt: values?.contentModificationDate ?? .distantPast)
        }
        .sorted { $0.createdAt > $1.createdAt }
    }

    func capture(_ mode: ScreenshotMode, completion: @escaping (Bool) -> Void) {
        guard !isCapturing else { return }
        isCapturing = true

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let name = "Screenshot \(formatter.string(from: Date())).png"
        let destination = AppDirectories.screenshots.appendingPathComponent(name)

        let process = Process()
        captureProcess = process
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        switch mode {
        case .fullScreen:
            process.arguments = ["-x", destination.path]
        case .selection:
            process.arguments = ["-i", "-x", destination.path]
        }

        process.terminationHandler = { [weak self] task in
            DispatchQueue.main.async {
                guard let self else { return }
                self.captureProcess = nil
                self.isCapturing = false
                let success = task.terminationStatus == 0 && FileManager.default.fileExists(atPath: destination.path)
                self.reload()
                completion(success)
            }
        }

        do {
            try process.run()
        } catch {
            captureProcess = nil
            isCapturing = false
            completion(false)
        }
    }

    @discardableResult
    func importClipboardImage(_ image: NSImage) -> Bool {
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else {
            return false
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let preferredName = "Screenshot \(formatter.string(from: Date())).png"
        let destination = uniqueDestination(
            in: AppDirectories.screenshots,
            preferredName: preferredName
        )

        do {
            try png.write(to: destination, options: .atomic)
            reload()
            return true
        } catch {
            return false
        }
    }

    func moveAllWithPicker(completion: @escaping (Int) -> Void) {
        guard !items.isEmpty else {
            completion(0)
            return
        }

        NSApp.activate(ignoringOtherApps: true)
        let picker = NSOpenPanel()
        picker.title = "Move screenshots"
        picker.prompt = "Move here"
        picker.message = "Choose a folder for \(items.count) screenshot\(items.count == 1 ? "" : "s")."
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.allowsMultipleSelection = false
        picker.canCreateDirectories = true

        guard picker.runModal() == .OK, let folder = picker.url else { return }

        var moved = 0
        for item in items {
            let destination = uniqueDestination(in: folder, preferredName: item.url.lastPathComponent)
            do {
                try FileManager.default.moveItem(at: item.url, to: destination)
                moved += 1
            } catch {
                continue
            }
        }
        reload()
        completion(moved)
    }

    func move(_ item: ScreenshotItem, withPicker completion: @escaping (Bool) -> Void) {
        NSApp.activate(ignoringOtherApps: true)
        let picker = NSOpenPanel()
        picker.title = "Move screenshot"
        picker.prompt = "Move here"
        picker.canChooseFiles = false
        picker.canChooseDirectories = true
        picker.canCreateDirectories = true

        guard picker.runModal() == .OK, let folder = picker.url else { return }
        let destination = uniqueDestination(in: folder, preferredName: item.url.lastPathComponent)
        do {
            try FileManager.default.moveItem(at: item.url, to: destination)
            reload()
            completion(true)
        } catch {
            completion(false)
        }
    }

    func trashAll() -> Int {
        var trashed = 0
        for item in items {
            do {
                try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                trashed += 1
            } catch {
                continue
            }
        }
        reload()
        return trashed
    }

    func trash(_ item: ScreenshotItem) -> Bool {
        do {
            try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
            reload()
            return true
        } catch {
            return false
        }
    }

    private func uniqueDestination(in folder: URL, preferredName: String) -> URL {
        let original = folder.appendingPathComponent(preferredName)
        guard FileManager.default.fileExists(atPath: original.path) else { return original }

        let stem = original.deletingPathExtension().lastPathComponent
        let ext = original.pathExtension
        var index = 2
        while true {
            let candidate = folder.appendingPathComponent("\(stem) \(index)").appendingPathExtension(ext)
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            index += 1
        }
    }
}
