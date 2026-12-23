import CoreGraphics
import CoreImage
import Vision

/// Where a board lies in a square picture: its corners in the reading order of its printed name,
/// starting at the top left. Positions run from 0 to 1, with the origin at the top left of the picture.
struct BoardPose: Equatable {
    var corners: [CGPoint]

    init(corners: [CGPoint]) { self.corners = corners }

    init(box: CGRect) {
        corners = [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY)]
    }

    /// Turn the name a quarter to the right without moving the corners.
    mutating func turn() { corners = [corners[3], corners[0], corners[1], corners[2]] }

    /// A position on the board, from 0 to 1 in both directions, seen in perspective.
    func point(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
        let (a, b, c, d) = (corners[0], corners[1], corners[2], corners[3])
        let sum = CGPoint(x: a.x - b.x + c.x - d.x, y: a.y - b.y + c.y - d.y)
        let e = CGPoint(x: b.x - c.x, y: b.y - c.y), f = CGPoint(x: d.x - c.x, y: d.y - c.y)
        let scale = e.x * f.y - f.x * e.y
        guard abs(scale) > 1e-9 else { return a }
        let g = (sum.x * f.y - f.x * sum.y) / scale, h = (e.x * sum.y - sum.x * e.y) / scale
        let depth = g * u + h * v + 1
        guard abs(depth) > 1e-9 else { return a }
        return CGPoint(x: ((b.x - a.x + g * b.x) * u + (d.x - a.x + h * d.x) * v + a.x) / depth,
                       y: ((b.y - a.y + g * b.y) * u + (d.y - a.y + h * d.y) * v + a.y) / depth)
    }

    /// Width divided by height, from the average length of opposite sides.
    var aspect: CGFloat {
        func length(_ a: Int, _ b: Int) -> CGFloat { hypot(corners[a].x - corners[b].x, corners[a].y - corners[b].y) }
        return (length(0, 1) + length(3, 2)) / max(0.0001, length(0, 3) + length(1, 2))
    }
}

/// Finds a detected board's corners, then its direction from the words printed on it.
enum PoseFinder {
    struct Result {
        var pose: BoardPose
        /// False when the direction is a guess or the shape doesn't fit, as in a picture taken at an angle.
        let isCertain: Bool
    }

    /// Pass no box to look for the largest board in the whole picture.
    static func find(_ layout: PinLayout, in image: CGImage, box: CGRect?) -> Result {
        let edges = rectangle(layout, in: image, box: box)
        var pose = edges ?? outline(in: image, box: box).map { BoardPose(corners: $0) } ?? BoardPose(box: box ?? CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8))
        // Start with the long side the right way round, then check which way the words run.
        if (pose.aspect > 1) != (layout.size.width > layout.size.height) { pose.turn() }
        let direction = direction(of: pose, layout, in: image)
        if direction < 0 { pose.turn(); pose.turn() }
        // An outline includes connectors that stick out past the board, so leave them off.
        if edges == nil { pose = trimmed(pose, layout) }
        let fit = pose.aspect / (layout.size.width / layout.size.height)
        return Result(pose: pose, isCertain: direction != 0 && fit > 0.92 && fit < 1.08)
    }

    /// The board's edges, if it stands out as a rectangle of the right shape.
    private static func rectangle(_ layout: PinLayout, in image: CGImage, box: CGRect?) -> BoardPose? {
        let region = area(around: box)
        let ratio = Float(min(layout.size.width, layout.size.height) / max(layout.size.width, layout.size.height))
        let request = VNDetectRectanglesRequest()
        request.regionOfInterest = CGRect(x: region.minX, y: 1 - region.maxY, width: region.width, height: region.height)
        request.minimumAspectRatio = ratio * 0.8
        request.maximumAspectRatio = min(1, ratio * 1.2)
        request.minimumSize = 0.4
        request.quadratureTolerance = 20
        request.minimumConfidence = 0.5
        request.maximumObservations = 8
        try? VNImageRequestHandler(cgImage: image).perform([request])
        let poses = (request.results ?? []).map { found in
            // These corners are relative to the whole picture, with the origin at the bottom left.
            BoardPose(corners: [found.topLeft, found.topRight, found.bottomRight, found.bottomLeft].map {
                CGPoint(x: $0.x, y: 1 - $0.y)
            })
        }
        func fit(_ pose: BoardPose) -> CGFloat { box.map { bounds(pose.corners).overlap($0) } ?? bounds(pose.corners).area }
        return poses.max { fit($0) < fit($1) }.flatMap { fit($0) > (box == nil ? 0.15 : 0.72) ? $0 : nil }
    }

    /// The smallest rectangle around the object in the box, at any angle.
    private static func outline(in image: CGImage, box: CGRect?) -> [CGPoint]? {
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let region = area(around: box)
        let area = CGRect(x: region.minX * width, y: region.minY * height, width: region.width * width, height: region.height * height).integral
        guard let crop = image.cropping(to: area) else { return nil }
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: crop)
        try? handler.perform([request])
        guard let result = request.results?.first, let mask = try? result.generateMask(forInstances: result.allInstances) else { return nil }
        let points = hull(of: mask).map { CGPoint(x: (area.minX + $0.x * area.width) / width, y: (area.minY + $0.y * area.height) / height) }
        guard let corners = smallestRectangle(around: points), box.map({ bounds(corners).overlap($0) > 0.6 }) ?? true else { return nil }
        return corners
    }

    /// The box with a small margin, or the whole picture.
    private static func area(around box: CGRect?) -> CGRect {
        let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
        return box.map { $0.insetBy(dx: -$0.width * 0.08, dy: -$0.height * 0.08).intersection(whole) } ?? whole
    }

    static func bounds(_ points: [CGPoint]) -> CGRect {
        let x = points.map(\.x), y = points.map(\.y)
        guard let left = x.min(), let right = x.max(), let top = y.min(), let bottom = y.max() else { return .null }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// Outer points of a mask, from 0 to 1.
    private static func hull(of mask: CVPixelBuffer) -> [CGPoint] {
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(mask), CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent32Float else { return [] }
        let width = CVPixelBufferGetWidth(mask), height = CVPixelBufferGetHeight(mask), row = CVPixelBufferGetBytesPerRow(mask)
        var edge = [CGPoint]()
        for y in stride(from: 0, to: height, by: max(1, height / 240)) {
            let line = base.advanced(by: y * row).assumingMemoryBound(to: Float.self)
            guard let first = (0..<width).first(where: { line[$0] > 0.5 }), let last = (0..<width).last(where: { line[$0] > 0.5 }) else { continue }
            edge.append(CGPoint(x: CGFloat(first) / CGFloat(width), y: CGFloat(y) / CGFloat(height)))
            edge.append(CGPoint(x: CGFloat(last + 1) / CGFloat(width), y: CGFloat(y) / CGFloat(height)))
        }
        return edge
    }

    /// Try every whole degree and keep the rectangle with the smallest area.
    static func smallestRectangle(around points: [CGPoint]) -> [CGPoint]? {
        guard points.count > 3 else { return nil }
        var best: (area: CGFloat, corners: [CGPoint])?
        for degree in -45..<45 {
            let angle = CGFloat(degree) * .pi / 180, c = cos(angle), s = sin(angle)
            let box = bounds(points.map { CGPoint(x: $0.x * c + $0.y * s, y: $0.y * c - $0.x * s) })
            guard best.map({ box.area < $0.area }) ?? true else { continue }
            let corners = [(box.minX, box.minY), (box.maxX, box.minY), (box.maxX, box.maxY), (box.minX, box.maxY)]
            best = (box.area, corners.map { CGPoint(x: $0.0 * c - $0.1 * s, y: $0.0 * s + $0.1 * c) })
        }
        return best?.corners
    }

    private static func trimmed(_ pose: BoardPose, _ layout: PinLayout) -> BoardPose {
        let o = layout.overhang, width = layout.size.width + o.left + o.right, height = layout.size.height + o.top + o.bottom
        let left = o.left / width, right = 1 - o.right / width, top = o.top / height, bottom = 1 - o.bottom / height
        return BoardPose(corners: [pose.point(left, top), pose.point(right, top), pose.point(right, bottom), pose.point(left, bottom)])
    }

    /// Above zero when the board's printed words read upright in this pose, below zero when they're upside down.
    private static func direction(of pose: BoardPose, _ layout: PinLayout, in image: CGImage) -> Double {
        let input = CIImage(cgImage: image), side = input.extent.width, tall = input.extent.height
        func vector(_ index: Int) -> CIVector { CIVector(x: pose.corners[index].x * side, y: (1 - pose.corners[index].y) * tall) }
        let flat = input.applyingFilter("CIPerspectiveCorrection", parameters: [
            "inputTopLeft": vector(0), "inputTopRight": vector(1), "inputBottomRight": vector(2), "inputBottomLeft": vector(3)
        ])
        guard !flat.extent.isEmpty, !flat.extent.isInfinite else { return 0 }
        guard !layout.words.isEmpty else { return labelDirection(in: flat, layout) }
        let words = layout.words.map(Board.printKey)
        /// Apple Vision can read upside-down text, and its corners show which way the words run.
        func score(_ orientation: CGImagePropertyOrientation) -> Double {
            read(flat, orientation).reduce(0) { total, line in
                guard let text = line.topCandidates(1).first, words.contains(where: Board.printKey(text.string).contains) else { return total }
                let run = CGVector(dx: line.topRight.x - line.topLeft.x, dy: line.topRight.y - line.topLeft.y)
                return abs(run.dx) > abs(run.dy) ? total + Double(text.confidence) * (run.dx > 0 ? 1 : -1) : total
            }
        }
        return score(.up) - score(.down)
    }

    private static func read(_ image: CIImage, _ orientation: CGImagePropertyOrientation) -> [VNRecognizedTextObservation] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = false
        try? VNImageRequestHandler(ciImage: image, orientation: orientation).perform([request])
        return request.results ?? []
    }

    /// Makers print the Nano's name in different directions, but each pin label always sits beside its pin.
    private static func labelDirection(in flat: CIImage, _ layout: PinLayout) -> Double {
        let other = ["TX1": "D1", "RX0": "D0", "3V3": "3.3V", "REF": "AREF"]
        var spots = [String: PinLayout.Pin]()
        for pin in layout.pins where layout.pins.filter({ $0.name == pin.name }).count == 1 { spots[Board.printKey(pin.name)] = pin }
        for (label, name) in other { spots[Board.printKey(label)] = layout.pins.first { $0.name == name } }
        // The labels run across the board, so try all four directions.
        return [CGImagePropertyOrientation.up, .down, .left, .right].reduce(0) { total, orientation in
            read(flat, orientation).reduce(total) { total, line in
                guard let text = line.topCandidates(1).first, let pin = spots[Board.printKey(text.string)] else { return total }
                let p = line.boundingBox.midX, q = 1 - line.boundingBox.midY
                let spot = switch orientation {
                case .right: CGPoint(x: q, y: 1 - p)
                case .left: CGPoint(x: 1 - q, y: p)
                case .down: CGPoint(x: 1 - p, y: 1 - q)
                default: CGPoint(x: p, y: q)
                }
                let here = hypot(spot.x - pin.x, spot.y - pin.y), turned = hypot(spot.x - (1 - pin.x), spot.y - (1 - pin.y))
                return min(here, turned) < 0.25 ? total + Double(turned - here) : total
            }
        }
    }
}
