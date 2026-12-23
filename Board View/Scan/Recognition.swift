import CoreGraphics
import Foundation

struct Reading: Equatable {
    enum Evidence: Equatable { case shape, print }

    let board: Board
    let rawLabel: String
    let score: Float
    // Unit rectangle in the square viewfinder, with the origin at top left.
    var box: CGRect
    var evidence = Evidence.shape
    /// Another part scored almost as high in the same place.
    var contested = false
    /// The box covers only the lettering, because no part was detected around it.
    var isLettering = false

    /// A printed name, or a score near the model's best validation threshold of 0.72.
    var isSure: Bool { evidence == .print || (score >= 0.75 && !contested) }

    static func fromVision(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: 1 - r.maxY, width: r.width, height: r.height)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    // Flipping the y-axis reverses the sign of the inverse rotation.
    static func undoRotation(_ r: CGRect, radians: CGFloat) -> CGRect {
        let transform = CGAffineTransform(translationX: 0.5, y: 0.5)
            .rotated(by: radians).translatedBy(x: -0.5, y: -0.5)
        return r.applying(transform).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    /// Two boxes on the same object, including a smaller duplicate of the same part.
    func samePlace(as other: Reading) -> Bool {
        let shared = box.intersection(other.box)
        guard !shared.isNull else { return false }
        let smaller = min(box.area, other.box.area)
        return box.overlap(other.box) > 0.45
            || (board.id == other.board.id && shared.area > smaller * 0.6)
    }
}

extension CGRect {
    var area: CGFloat { width * height }

    /// Intersection over union.
    func overlap(_ other: CGRect) -> CGFloat {
        let shared = intersection(other)
        guard !shared.isNull else { return 0 }
        return shared.area / max(0.000001, area + other.area - shared.area)
    }
}

/// A catalog name read from the board itself.
struct Mark: Equatable {
    let board: Board
    let text: String
    let score: Float
    let box: CGRect
    /// The full name is distinctive enough to count without a detected part.
    let standsAlone: Bool
}

extension Reading {
    /// Combine what a part looks like with what is printed on it. The print wins,
    /// because look-alike boards are easy to confuse and often carry their name.
    static func merge(_ objects: [Reading], with marks: [Mark]) -> [Reading] {
        var owned = [Int: [Mark]]()
        var loose = [Mark]()
        for mark in marks {
            let point = CGPoint(x: mark.box.midX, y: mark.box.midY)
            let owner = objects.indices
                .filter { objects[$0].box.insetBy(dx: -0.02, dy: -0.02).contains(point) }
                .min { objects[$0].box.area < objects[$1].box.area }
            if let owner { owned[owner, default: []].append(mark) }
            else if mark.standsAlone { loose.append(mark) }
        }
        let checked = objects.indices.map { objects[$0].named(by: owned[$0] ?? []) }
        let named = checked.filter { $0.evidence == .print }
        var result = named + checked.filter { shape in
            shape.evidence == .shape && !named.contains { $0.samePlace(as: shape) }
        }
        for mark in loose.sorted(by: { $0.score > $1.score }) {
            let isModule = loose.contains { $0.board.carries?.contains(mark.board.id) == true }
            guard !isModule, !result.contains(where: { $0.evidence == .print && $0.board.id == mark.board.id }) else { continue }
            result.append(Reading(board: mark.board, rawLabel: mark.text, score: mark.score,
                                  box: mark.box, evidence: .print, isLettering: true))
        }
        return result
    }

    private func named(by marks: [Mark]) -> Reading {
        let marks = marks.filter { mark in
            // "GND" can read as "UNO" upside down. Pin labels are tiny, while board names are not.
            let isShort = Board.printKey(mark.text).count <= 3
            return !isShort || mark.board.id == board.id
                || min(mark.box.width, mark.box.height) >= max(box.width, box.height) * 0.04
        }
        let hosts = marks.map(\.board) + [board]
        let names = marks.filter { mark in !hosts.contains { $0.carries?.contains(mark.board.id) == true } }
        guard let best = names.max(by: { $0.score < $1.score }),
              names.allSatisfy({ $0.board.id == best.board.id }) else { return self }
        return Reading(board: best.board, rawLabel: best.text, score: max(score, best.score),
                       box: box, evidence: .print)
    }
}

enum ScanResult: Equatable {
    case searching
    case confirming
    case uncertain
    case match(Reading)
    /// Separate parts in one photo, strongest first.
    case several([Reading])
}

struct Stabilizer {
    // Starting points from a few dozen real photos. Calibrate against labeled phone clips before release.
    var minimumScore: Float = 0.5
    static let stillScore: Float = 0.4
    var requiredHits = 3
    // Reading text can delay the next camera frame.
    var maxGap = 0.8
    private var previous: Reading?
    private var lastTime: Double?
    private var streak = 0

    mutating func reset() {
        previous = nil
        lastTime = nil
        streak = 0
    }

    private static func usable(_ readings: [Reading]) -> [Reading] {
        readings.filter { !$0.box.isEmpty && $0.score.isFinite && $0.score >= 0.25 }.sorted {
            ($0.evidence == .print ? 1 : 0, $0.score) > ($1.evidence == .print ? 1 : 0, $1.score)
        }
    }

    private static func rivals(_ a: Reading, _ b: Reading) -> Bool {
        a.evidence == .shape && a.board.id != b.board.id && a.samePlace(as: b) && a.score - b.score < 0.12
    }

    mutating func push(_ readings: [Reading], time: Double) -> ScanResult {
        let ordered = Self.usable(readings)
        guard !ordered.isEmpty else { reset(); return .searching }
        // Never combine votes across physical objects. Prefer the one in the middle of the frame.
        let strong = ordered.filter { $0.evidence == .print || $0.score >= minimumScore }
        let centered = strong.filter { $0.box.contains(CGPoint(x: 0.5, y: 0.5)) }
        let candidates = centered.isEmpty ? strong : centered
        guard let pick = candidates.first,
              candidates.allSatisfy({ $0.samePlace(as: pick) }),
              !ordered.contains(where: { Self.rivals(pick, $0) }) else {
            reset()
            return .uncertain
        }
        if let last = previous, let t = lastTime, time >= t, time - t <= maxGap,
           last.board.id == pick.board.id, last.box.overlap(pick.box) >= 0.35 {
            streak += 1
        } else {
            streak = 1
        }
        previous = pick
        lastTime = time
        return streak >= requiredHits ? .match(pick) : .confirming
    }

    /// A photo is a single observation, so list every separate part in it.
    static func still(_ readings: [Reading]) -> ScanResult {
        let ordered = usable(readings)
        var parts = [Reading]()
        for reading in ordered {
            if let index = parts.firstIndex(where: { $0.samePlace(as: reading) }) {
                if rivals(parts[index], reading) { parts[index].contested = true }
            } else if reading.evidence == .print || reading.score >= stillScore {
                parts.append(reading)
            }
        }
        switch parts.count {
        case 0: return ordered.isEmpty ? .searching : .uncertain
        case 1: return .match(parts[0])
        default: return .several(parts)
        }
    }
}

/// Reading text is slower than detecting shapes, so read it occasionally and keep
/// the name attached to its part between readings.
struct NameTracker {
    private var name: Reading?
    private var isLoose = false
    private var seen = 0.0
    private var confirmed = 0.0
    private var lastRead = -Double.infinity
    /// Quarter turn to try next. It stays put while it keeps finding a name.
    private(set) var turn = 0

    mutating func reset() { self = NameTracker() }

    func wantsText(at time: Double, hasObjects: Bool) -> Bool {
        let interval = name != nil && !isLoose ? 1.5 : (hasObjects || name != nil ? 0.45 : 1)
        return time - lastRead >= interval
    }

    mutating func learn(_ readings: [Reading], from objects: [Reading], at time: Double) {
        lastRead = time
        func offset(_ r: Reading) -> CGFloat { hypot(r.box.midX - 0.5, r.box.midY - 0.5) }
        guard let fresh = readings.filter({ $0.evidence == .print }).min(by: { offset($0) < offset($1) }) else {
            turn = (turn + 1) % 4
            return
        }
        name = fresh
        isLoose = !objects.contains { $0.box == fresh.box }
        seen = time
        confirmed = time
    }

    mutating func apply(to objects: [Reading], at time: Double) -> [Reading] {
        guard var current = name else { return objects }
        guard time - seen <= (isLoose ? 1 : 0.4), time - confirmed <= 6 else {
            name = nil
            return objects
        }
        if isLoose { return objects + [current] }
        guard let part = objects.filter({ $0.box.overlap(current.box) >= 0.35 })
            .max(by: { $0.box.overlap(current.box) < $1.box.overlap(current.box) }) else { return objects }
        current.box = part.box
        name = current
        seen = time
        return [current] + objects.filter { !$0.samePlace(as: current) }
    }
}
