import Combine
import Foundation

/// Parts found recently, newest first. Only names and times are kept, never pictures.
@MainActor
final class History: ObservableObject {
    struct Item: Codable, Equatable, Identifiable {
        let id: String
        let date: Date
        let isSure: Bool
    }

    @Published private(set) var items: [Item]
    private let defaults: UserDefaults
    private static let key = "recentScans"
    static let limit = 50

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        items = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Item].self, from: $0) } ?? []
    }

    /// Add a part, or move it to the top if it's already listed.
    func add(_ id: String, isSure: Bool, at date: Date = .now) {
        items.removeAll { $0.id == id }
        items.insert(Item(id: id, date: date, isSure: isSure), at: 0)
        items = Array(items.prefix(Self.limit))
        store()
    }

    func remove(_ id: String) {
        items.removeAll { $0.id == id }
        store()
    }

    func clear() {
        items = []
        store()
    }

    private func store() {
        if let data = try? JSONEncoder().encode(items) { defaults.set(data, forKey: Self.key) }
    }
}
