import Foundation
import Combine

@MainActor
final class Bookmarks: ObservableObject {
    @Published private(set) var ids: [String]
    private let defaults: UserDefaults
    private static let key = "savedBoardIDs"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let previous = try? JSONDecoder().decode([String].self, from: data) {
            ids = previous
        } else {
            ids = defaults.stringArray(forKey: Self.key) ?? []
        }
    }

    func contains(_ board: Board) -> Bool { ids.contains(board.id) }

    func toggle(_ board: Board) {
        if contains(board) { ids.removeAll { $0 == board.id } }
        else { ids.insert(board.id, at: 0) }
        defaults.set(ids, forKey: Self.key)
    }
}
