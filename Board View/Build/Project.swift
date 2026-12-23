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

        /// An ordinary LED, which needs a resistor. Light strips and modules have their own.
        var isLight: Bool {
            guard board == nil || board == "led" else { return false }
            let words = "\(name) \(note ?? "")".lowercased()
            return board == "led" ? !words.contains("built-in resistor") : Self.has(#"\bleds?\b"#, in: name)
                && !Self.has(#"strip|ring|matrix|module|display|panel|driver|light bar|traffic|built-in|neopixel|ws28"#, in: words)
        }

        /// A bare motor, pump or fan. Servos have their own electronics.
        var isMotor: Bool {
            if let board { return ["dc-motor", "stepper-motor"].contains(board) }
            return Self.has(#"\b(?:motors?|pump|fan|solenoid)\b"#, in: name)
                && !Self.has(#"driver|controller|shield|module|servo|relay|mosfet|transistor|bridge|mount|bracket"#, in: name)
        }

        private static func has(_ pattern: String, in text: String) -> Bool {
            text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }

        /// The catalog's basic part for a plain description, such as "220 Ω resistor".
        var basic: String? {
            if isLight { return "led" }
            if Self.has(#"jumper|hook-?up wire|dupont"#, in: name) { return "jumper-wires" }
            if Self.has(#"breadboard"#, in: name) { return "breadboard" }
            if Self.has(#"\bresistors?\b"#, in: name) { return "resistor" }
            if Self.has(#"push ?-?button|tactile"#, in: name) { return "push-button" }
            if Self.has(#"\bpotentiometer\b"#, in: name) { return "potentiometer" }
            if Self.has(#"\bbatter(?:y|ies)\b"#, in: name), !Self.has(#"charg|clip|connector"#, in: name) { return "battery-pack" }
            return isMotor && Self.has(#"\bmotors?\b"#, in: name) && !Self.has(#"stepper|vibration"#, in: name) ? "dc-motor" : nil
        }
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
    var parts: [Part]
    let wires: [Wire]
    let steps: [String]
    let libraries: [String]
    let code: String
    /// What someone asked for, on projects written by the AI.
    var idea: String?

    var isGenerated: Bool { idea != nil }
    var controllerPart: Part? { parts.first { $0.ref == controller } }
    func part(_ ref: String) -> Part? { parts.first { $0.ref == ref } }

    /// A wire in words, such as "Trig on the Ultrasonic sensor to D9".
    func describe(_ wire: Wire) -> String {
        let end = wire.to == controller ? wire.toPin : "\(wire.toPin) on the \(part(wire.to)?.name ?? wire.to)"
        return "\(wire.pin) on the \(part(wire.part)?.name ?? wire.part) to \(end)"
    }

    struct Need: Equatable, Identifiable {
        let id: String
        let count: Int
    }

    /// Things to find at home or buy that the catalog doesn't list, such as a box or a robot frame.
    var extras: [Part] { parts.filter { $0.board == nil } }

    /// Link plain descriptions, such as "LED", to the catalog's basic parts.
    func recognizingBasics() -> Project {
        var copy = self
        copy.parts = parts.map { part in
            guard part.board == nil, let basic = part.basic else { return part }
            return Part(ref: part.ref, board: basic, name: part.name, quantity: part.quantity, note: part.note)
        }
        return copy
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
            // Resistors and wires come in packs, so owning some is enough.
            if owned > 0, Board.packs.contains(need.id) { return nil }
            return owned >= need.count ? nil : Need(id: need.id, count: need.count - owned)
        }
    }

    /// The project needs this part, or works with it in place of the main board.
    func uses(_ id: String) -> Bool { parts.contains { $0.board == id } || alternatives?.contains(id) == true }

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

/// What someone still needs before they can build a project.
struct Shortage: Equatable {
    let parts: [Project.Need]
    /// Things outside the catalog that haven't been ticked off.
    let extras: [Project.Part]
    var count: Int { parts.reduce(0) { $0 + $1.count } + extras.count }
    var isEmpty: Bool { count == 0 }
}

/// Projects written by the AI, saved in one file. An entry this version can't read stays in the file,
/// so an update can't erase someone's work.
struct ProjectFile {
    let url: URL
    private var unreadable = [Any]()

    init(url: URL) { self.url = url }

    mutating func load() -> [Project] {
        unreadable = []
        guard let data = try? Data(contentsOf: url) else { return [] }
        guard let entries = try? JSONSerialization.jsonObject(with: data) as? [Any] else {
            // Set a damaged file aside instead of replacing it at the next save.
            let copy = url.deletingPathExtension().appendingPathExtension("damaged.json")
            try? FileManager.default.removeItem(at: copy)
            try? FileManager.default.moveItem(at: url, to: copy)
            return []
        }
        return entries.compactMap { entry in
            if JSONSerialization.isValidJSONObject(entry), let one = try? JSONSerialization.data(withJSONObject: entry),
               let project = try? JSONDecoder().decode(Project.self, from: one) { return project.recognizingBasics() }
            unreadable.append(entry)
            return nil
        }
    }

    func save(_ projects: [Project]) throws {
        let readable = try JSONSerialization.jsonObject(with: JSONEncoder().encode(projects)) as? [Any] ?? []
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: readable + unreadable).write(to: url, options: .atomic)
    }
}
