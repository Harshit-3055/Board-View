import Foundation

/// The catalog describes families. A label alone does not establish a hardware revision.
struct Board: Identifiable, Equatable, Decodable {
    struct Spec: Decodable, Equatable {
        let name: String
        let value: String
    }
    struct Pin: Decodable, Equatable {
        let name: String
        let role: String
    }

    let id: String
    let name: String
    let kind: String
    let maker: String
    let labels: [String]
    let markings: [String]
    /// Short printed names, such as "DUE", that only count on a part the detector has found.
    let badges: [String]?
    /// Modules mounted on this board. Their printed names don't rename the board.
    let carries: [String]?
    let overview: String
    let check: String
    let reference: String
    let specs: [Spec]
    let interfaces: [String]
    /// Connection names and roles. The physical order varies between makers.
    let pins: [Pin]?
    let projects: [String]
    let related: [String]
    let link: URL?
    let datasheet: URL?
    let pinout: String?

    /// Small parts sold in packs. Owning some is enough for any project.
    static let packs: Set = ["led", "resistor", "jumper-wires"]
    static let basicKind = "Basic part"
    /// What almost every project needs.
    static let basics = ["breadboard", "jumper-wires", "led", "resistor"]

    static func key(_ raw: String) -> String {
        raw.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "+" }
    }

    /// Printed text, with characters that text recognition often confuses treated as equal.
    static func printKey(_ raw: String) -> String {
        String(key(raw.folding(options: .diacriticInsensitive, locale: nil)).map { character in
            switch character {
            case "0": "o"
            case "1", "l", "ı": "i"
            default: character
            }
        })
    }

    static func fallback(_ label: String) -> Board {
        Board(id: "label/" + label, name: label, kind: "Model label", maker: "Unverified",
              labels: [label], markings: [], badges: nil, carries: nil,
              overview: "This label is in the detector’s vocabulary. The catalog has no reviewed profile for it yet.",
              check: "Read the exact part number on the component before looking up its specifications.",
              reference: "", specs: [], interfaces: [], pins: nil, projects: [], related: [],
              link: nil, datasheet: nil, pinout: nil)
    }

    func matches(_ query: String) -> Bool {
        let fields = [name, kind, maker, reference] + labels + markings + interfaces + specs.map(\.value)
        let terms = query.split(whereSeparator: \.isWhitespace).map { Self.key(String($0)) }
        let values = fields.map(Self.key)
        return terms.allSatisfy { term in
            !term.isEmpty && values.contains { $0.contains(term) }
        }
    }
}

struct Catalog {
    let boards: [Board]
    let labels: [String]
    private let aliases: [String: Board]
    private let printed: [String: Board]
    private let badges: [String: Board]
    private let ids: [String: Board]
    private let coveredIDs: Set<String>

    var kinds: [String] {
        boards.reduce(into: []) { if !$0.contains($1.kind) { $0.append($1.kind) } }
    }

    init(profiles: [Board], modelLabels: [String]? = nil) {
        var index = [String: Board]()
        var markings = [String: Board]()
        var short = [String: Board]()
        for board in profiles {
            for label in board.labels { index[Board.key(label)] = board }
            for mark in board.markings { markings[Board.printKey(mark)] = board }
            for badge in board.badges ?? [] { short[Board.printKey(badge)] = board }
        }
        labels = modelLabels ?? []
        var rows = profiles
        for raw in labels where index[Board.key(raw)] == nil {
            let entry = Board.fallback(raw)
            rows.append(entry)
            index[Board.key(raw)] = entry
        }
        aliases = index
        printed = markings
        badges = short
        boards = rows
        ids = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        coveredIDs = Set(labels.compactMap { index[Board.key($0)]?.id })
    }

    subscript(id: String) -> Board? { ids[id] }
    func resolve(_ label: String) -> Board { aliases[Board.key(label)] ?? .fallback(label) }
    func covers(_ board: Board) -> Bool { coveredIDs.contains(board.id) }

    /// Match a whole printed line to a reviewed name, never a fuzzy catalog search.
    func readMark(_ line: String) -> Board? {
        if let board = printed[Board.printKey(line)] { return board }
        // Leave off a revision, as in "Rev 1.1", or a year, as in "©2020".
        let base = line.replacingOccurrences(of: #"\s*(?:rev\.?\s*[0-9.]+|(?:©|\(c\))\s*20[0-9]{2})\s*$"#, with: "",
                                             options: [.regularExpression, .caseInsensitive])
        return base == line ? nil : printed[Board.printKey(base)]
    }

    /// Match text on a detected part. The infinity logo beside Arduino names is often read as "OO" or "CO".
    func readBadge(_ line: String) -> Board? {
        if let board = readMark(line) { return board }
        let words = line.split(whereSeparator: \.isWhitespace).map { Board.printKey(String($0)) }
        let key = words.filter { $0.count > 2 || !$0.allSatisfy("ocxyq8".contains) }.joined()
        return printed[key] ?? badges[key]
    }

    static func bundled() -> Catalog {
        func decode<T: Decodable>(_ name: String, _ type: T.Type) -> T? {
            guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
                  let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(type, from: data)
        }
        return Catalog(profiles: decode("Boards", [Board].self) ?? [],
                       modelLabels: decode("class_names", [String].self))
    }
}
