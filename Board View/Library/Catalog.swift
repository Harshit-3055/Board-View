import Foundation

/// The catalog describes families. A label alone does not establish a hardware revision.
struct Board: Identifiable, Equatable, Decodable {
    struct Spec: Decodable, Equatable {
        let name: String
        let value: String
    }

    let id: String
    let name: String
    let kind: String
    let maker: String
    let labels: [String]
    let markings: [String]
    let overview: String
    let check: String
    let reference: String
    let specs: [Spec]
    let interfaces: [String]
    let projects: [String]
    let related: [String]
    let link: URL?
    let datasheet: URL?
    let pinout: String?

    static func key(_ raw: String) -> String {
        let key = raw.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "+" }
        // IoTKITs exported '+' as a final dash on these four variants.
        // In particular, "Raspberry Pi 3 B-" and "Raspberry-Pi-3-B" are different classes.
        if raw.hasSuffix("-"), ["raspberrypi1a", "raspberrypi1b", "raspberrypi3a", "raspberrypi3b"].contains(key) {
            return key + "+"
        }
        return key
    }

    static func fallback(_ label: String) -> Board {
        Board(id: "label/" + label, name: label, kind: "Model label", maker: "Unverified",
              labels: [label], markings: [],
              overview: "This label is in the detector’s vocabulary. The catalog has no reviewed profile for it yet.",
              check: "Read the exact part number on the component before looking up its specifications.",
              reference: "", specs: [], interfaces: [], projects: [], related: [],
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
    private let ids: [String: Board]
    private let coveredIDs: Set<String>

    var kinds: [String] {
        boards.reduce(into: []) { if !$0.contains($1.kind) { $0.append($1.kind) } }
    }

    init(profiles: [Board], modelLabels: [String]? = nil) {
        var index = [String: Board]()
        var markings = [String: Board]()
        for board in profiles {
            for label in board.labels { index[Board.key(label)] = board }
            for mark in board.markings { markings[Board.key(mark)] = board }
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
        boards = rows
        ids = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        coveredIDs = Set(labels.compactMap { index[Board.key($0)]?.id })
    }

    subscript(id: String) -> Board? { ids[id] }
    func resolve(_ label: String) -> Board { aliases[Board.key(label)] ?? .fallback(label) }
    func covers(_ board: Board) -> Bool { coveredIDs.contains(board.id) }

    /// OCR uses reviewed, whole-line silkscreen identifiers, never a fuzzy catalog search.
    func readMark(_ line: String) -> Board? {
        let key = Board.key(line)
        if let board = printed[key] { return board }
        if let range = key.range(of: "rev[0-9]+$", options: .regularExpression) {
            return printed[String(key[..<range.lowerBound])]
        }
        return nil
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
