import Combine
import Foundation

/// The parts someone owns, newest first. Stored only on this device.
@MainActor
final class Kit: ObservableObject {
    struct Item: Codable, Equatable {
        let id: String
        var count: Int
    }

    @Published private(set) var items: [Item]
    private let defaults: UserDefaults
    private static let key = "ownedParts"
    static let limit = 99

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Item].self, from: $0) }
        items = (stored ?? []).filter { $0.count > 0 }
    }

    /// Number owned by catalog identifier.
    var counts: [String: Int] {
        items.reduce(into: [:]) { $0[$1.id, default: 0] += $1.count }
    }

    func count(_ id: String) -> Int { items.first { $0.id == id }?.count ?? 0 }

    func add(_ id: String) { set(id, to: count(id) + 1) }
    func remove(_ id: String) { set(id, to: count(id) - 1) }

    func set(_ id: String, to count: Int) {
        let count = min(count, Self.limit)
        if let index = items.firstIndex(where: { $0.id == id }) {
            if count > 0 { items[index].count = count } else { items.remove(at: index) }
        } else if count > 0 {
            items.insert(Item(id: id, count: count), at: 0)
        }
        if let data = try? JSONEncoder().encode(items) { defaults.set(data, forKey: Self.key) }
    }
}
