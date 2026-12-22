import CoreGraphics
import Foundation

struct Reading: Equatable {
    let board: Board
    let rawLabel: String
    let score: Float
    // Unit rectangle in the square viewfinder, with the origin at top left.
    let box: CGRect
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
}

enum ScanResult: Equatable {
    case searching
    case confirming
    case uncertain
    case match(Reading)
}

struct Stabilizer {
    // Prototype settings. Calibrate against labeled phone clips before release.
    var minimumScore: Float = 0.65
    var requiredHits = 3
    var maxGap = 0.55
    private var previous: Reading?
    private var lastTime: Double?
    private var streak = 0

    private func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let r = a.intersection(b)
        guard !r.isNull else { return 0 }
        let area = r.width * r.height
        return area / max(0.000001, a.width * a.height + b.width * b.height - area)
    }
    mutating func reset() {
        previous = nil
        lastTime = nil
        streak = 0
    }
    mutating func push(_ readings: [Reading], time: Double) -> ScanResult {
        let ordered = readings.filter {
            !$0.box.isEmpty && $0.score.isFinite && $0.score >= 0.25
        }.sorted { $0.score > $1.score }
        guard let pick = ordered.first else { reset(); return .searching }
        // Never combine votes across physical objects. Prefer a single clear subject.
        let ambiguous = ordered.dropFirst().contains { other in
            let samePlace = overlap(pick.box, other.box) > 0.45
            if !samePlace { return other.score >= minimumScore }
            return pick.board.id != other.board.id && pick.score - other.score < 0.12
        }
        guard pick.score >= minimumScore, !ambiguous else {
            reset()
            return .uncertain
        }
        if let last = previous, let t = lastTime, time >= t, time - t <= maxGap,
           last.board.id == pick.board.id, overlap(last.box, pick.box) >= 0.35 {
            streak += 1
        } else {
            streak = 1
        }
        previous = pick
        lastTime = time
        return streak >= requiredHits ? .match(pick) : .confirming
    }
}
