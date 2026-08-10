import AppKit
import Foundation

enum ClipboardKind: String, Codable {
    case text
    case image
    case files

    var icon: String {
        switch self {
        case .text: "text.alignleft"
        case .image: "photo"
        case .files: "doc.on.doc"
        }
    }
}

struct ClipboardItem: Identifiable, Codable, Hashable {
    let id: UUID
    let kind: ClipboardKind
    let value: String
    let filePath: String?
    let createdAt: Date
    let sourceApp: String

    var displayTitle: String {
        switch kind {
        case .text:
            return value.replacingOccurrences(of: "\n", with: " ")
        case .image:
            return "Copied image"
        case .files:
            let count = value.components(separatedBy: "\n").filter { !$0.isEmpty }.count
            return "\(count) file\(count == 1 ? "" : "s")"
        }
    }
}

@MainActor
final class ClipboardStore: ObservableObject {
    @Published private(set) var items: [ClipboardItem] = []
    @Published var isPaused = false
    var onImageCaptured: ((NSImage) -> Void)?

    private let pasteboard = NSPasteboard.general
    private var lastChangeCount: Int
    private var timer: Timer?
    private let historyURL = AppDirectories.root.appendingPathComponent("clipboard-history.json")
    private let maximumItems = 100

    init() {
        lastChangeCount = pasteboard.changeCount
        load()
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.75, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func copy(_ item: ClipboardItem) {
        pasteboard.clearContents()
        switch item.kind {
        case .text:
            pasteboard.setString(item.value, forType: .string)
        case .image:
            if let path = item.filePath,
               let image = NSImage(contentsOfFile: path) {
                pasteboard.writeObjects([image])
            }
        case .files:
            let urls = item.value
                .components(separatedBy: "\n")
                .map(URL.init(fileURLWithPath:))
            pasteboard.writeObjects(urls as [NSURL])
        }
        lastChangeCount = pasteboard.changeCount
    }

    func remove(_ item: ClipboardItem) {
        if let path = item.filePath { try? FileManager.default.removeItem(atPath: path) }
        items.removeAll { $0.id == item.id }
        save()
    }

    func clear() {
        for item in items {
            if let path = item.filePath { try? FileManager.default.removeItem(atPath: path) }
        }
        items = []
        save()
    }

    private func poll() {
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount
        guard !isPaused else { return }

        let source = NSWorkspace.shared.frontmostApplication?.localizedName ?? "Unknown app"

        if let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty {
            // Clipboard history is intentionally text-only.
            return
        }

        if let image = NSImage(pasteboard: pasteboard) {
            onImageCaptured?(image)
            return
        }

        if let text = pasteboard.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            add(kind: .text, value: text, filePath: nil, source: source)
        }
    }

    private func add(kind: ClipboardKind, value: String, filePath: String?, source: String) {
        if let duplicate = items.firstIndex(where: { $0.kind == kind && $0.value == value }) {
            let old = items.remove(at: duplicate)
            if let newPath = filePath, let oldPath = old.filePath, newPath != oldPath {
                try? FileManager.default.removeItem(atPath: oldPath)
            }
        }

        items.insert(
            ClipboardItem(
                id: UUID(),
                kind: kind,
                value: value,
                filePath: filePath,
                createdAt: Date(),
                sourceApp: source
            ),
            at: 0
        )

        if items.count > maximumItems {
            let removed = Array(items.dropFirst(maximumItems))
            for item in removed {
                if let path = item.filePath { try? FileManager.default.removeItem(atPath: path) }
            }
            items = Array(items.prefix(maximumItems))
        }
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: historyURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = (try? decoder.decode([ClipboardItem].self, from: data)) ?? []
        let removed = decoded.filter { $0.kind != .text }
        for item in removed {
            if let path = item.filePath { try? FileManager.default.removeItem(atPath: path) }
        }
        items = decoded.filter { $0.kind == .text }
        if !removed.isEmpty { save() }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(items) else { return }
        try? data.write(to: historyURL, options: .atomic)
    }
}
