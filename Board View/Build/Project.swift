import Foundation

/// Something to build: the parts, every connection, the steps and a starter program.
struct Project: Codable, Identifiable, Equatable {
    struct Part: Codable, Equatable {
        /// A name for this part within the project, such as "left sensor". Wires refer to it.
        let ref: String
        /// Catalog identifier, or nil for things like resistors and batteries.
        let board: String?
        let name: String
        let quantity: Int
        let note: String?
    }
    struct Wire: Codable, Equatable {
        let part: String
        let pin: String
        let to: String
        let toPin: String
    }
    enum Level: String, Codable, CaseIterable {
        case beginner = "Beginner", intermediate = "Intermediate", advanced = "Advanced"
    }

    var id: String
    let title: String
    let summary: String
    let level: Level
    let minutes: Int
    /// The part that runs the program.
    let controller: String
    /// Other boards with the same pin names, so the wiring and code don't change.
    let alternatives: [String]?
    let parts: [Part]
    let wires: [Wire]
    let steps: [String]
    let libraries: [String]
    let code: String
    /// What someone asked for, on projects written by the AI.
    var idea: String?

    var isGenerated: Bool { idea != nil }
    var controllerPart: Part? { parts.first { $0.ref == controller } }
    func part(_ ref: String) -> Part? { parts.first { $0.ref == ref } }

    struct Need: Equatable, Identifiable {
        let id: String
        let count: Int
    }

    /// Catalog parts that aren't in the kit yet.
    func missing(from kit: [String: Int]) -> [Need] {
        var needed = [(id: String, count: Int)]()
        for part in parts {
            guard let board = part.board else { continue }
            if let index = needed.firstIndex(where: { $0.id == board }) { needed[index].count += part.quantity }
            else { needed.append((board, part.quantity)) }
        }
        return needed.compactMap { need in
            var owned = kit[need.id] ?? 0
            if need.id == controllerPart?.board {
                owned += (alternatives ?? []).reduce(0) { $0 + (kit[$1] ?? 0) }
            }
            return owned >= need.count ? nil : Need(id: need.id, count: need.count - owned)
        }
    }

    /// Words someone might type to find this project.
    func matches(_ query: String) -> Bool {
        let ignored: Set = ["a", "an", "the", "with", "my", "to", "for", "and", "that", "i", "want", "build", "make", "robot", "project"]
        let words = query.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let useful = words.filter { !ignored.contains($0) && $0.count > 2 }
        let terms = useful.isEmpty ? words.filter { $0.count > 2 } : useful
        let text = ([title, summary] + parts.map(\.name)).joined(separator: " ").lowercased()
        return !terms.isEmpty && terms.allSatisfy { term in
            text.contains(term.count > 4 && term.hasSuffix("ing") ? String(term.dropLast(3)) : term)
        }
    }

    static func bundled() -> [Project] {
        guard let url = Bundle.main.url(forResource: "Projects", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Project].self, from: data)) ?? []
    }
}
