import Combine
import Foundation

struct TodoItem: Identifiable, Codable, Hashable {
    let id: UUID
    let title: String
    let createdAt: Date
}

@MainActor
final class TodoStore: ObservableObject {
    @Published private(set) var items: [TodoItem] = []

    private let storageURL = AppDirectories.root.appendingPathComponent("todos.json")

    init() {
        load()
    }

    @discardableResult
    func add(_ title: String) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        items.insert(
            TodoItem(id: UUID(), title: trimmed, createdAt: Date()),
            at: 0
        )
        save()
        return true
    }

    func complete(_ item: TodoItem) {
        items.removeAll { $0.id == item.id }
        save()
    }

    func remove(_ item: TodoItem) {
        complete(item)
    }

    private func load() {
        guard let data = try? Data(contentsOf: storageURL) else { return }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let storedItems = try? decoder.decode([TodoItem].self, from: data) else { return }
        items = storedItems
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(items) else { return }
        try? data.write(to: storageURL, options: .atomic)
    }
}
