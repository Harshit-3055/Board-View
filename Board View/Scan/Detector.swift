import Foundation
import CoreGraphics
import CoreImage
import CoreML
import ImageIO
import Vision

enum DetectorError: LocalizedError {
    case labels, format, unknownLabel(String), unreadable

    var errorDescription: String? {
        switch self {
        case .labels: "The detector and class_names.json must come from the same export."
        case .format: "Use a Core ML object detector with embedded non-maximum suppression."
        case .unknownLabel(let name): "“\(name)” is missing from the exported class list."
        case .unreadable: "This image couldn't be read. Choose a different photo."
        }
    }
}

/// Keeps loaded models for the camera and photos to share. Preparing one for the Neural Engine can take
/// half a minute, so each is loaded once, even when two callers ask at the same time.
private final class ModelStore: @unchecked Sendable {
    static let shared = ModelStore()

    struct Key: Hashable {
        let url: URL
        let units: Int
    }
    final class Entry: @unchecked Sendable {
        let lock = NSLock()
        var model: (MLModel, VNCoreMLModel)?
    }
    private let lock = NSLock()
    private var entries = [Key: Entry]()
    /// A model handles one picture at a time.
    let running = NSLock()

    private func entry(_ url: URL, _ units: MLComputeUnits) -> Entry {
        lock.withLock {
            let key = Key(url: url, units: units.rawValue)
            if let known = entries[key] { return known }
            let new = Entry()
            entries[key] = new
            return new
        }
    }

    func model(at url: URL, _ units: MLComputeUnits) throws -> (MLModel, VNCoreMLModel) {
        let entry = entry(url, units)
        return try entry.lock.withLock {
            if let model = entry.model { return model }
            let config = MLModelConfiguration()
            config.computeUnits = units
            let model = try MLModel(contentsOf: url, configuration: config)
            let loaded = (model, try VNCoreMLModel(for: model))
            entry.model = loaded
            return loaded
        }
    }

    func release(_ url: URL, _ units: MLComputeUnits) {
        lock.withLock { entries[Key(url: url, units: units.rawValue)] = nil }
    }

    /// Whether a model is ready, without waiting for one that's still loading.
    func isReady(_ url: URL, _ units: MLComputeUnits) -> Bool {
        let entry = entry(url, units)
        guard entry.lock.try() else { return false }
        defer { entry.lock.unlock() }
        return entry.model != nil
    }
}

/// One instance per serial analysis queue. All inference happens locally.
/// The object detector finds parts by shape and Apple Vision reads the names printed on them.
/// Without a bundled model, only the printed names are used.
final class Detector {
    static var modelURL: URL? {
        Bundle.main.url(forResource: "BoardDetector", withExtension: "mlmodelc")
    }

    private let catalog: Catalog
    private let allowed: Set<String>
    private var shapes: VNCoreMLRequest?
    private let modelURL: URL?
    private let reader: PrintReader
    private var filter = Stabilizer()
    private var names = NameTracker()
    private var latest = [Reading]()

    /// The CPU is ready almost at once and accurate, but slower for each picture. `.all` adds the Neural Engine.
    static var fastestReady: MLComputeUnits {
        guard let modelURL, ModelStore.shared.isReady(modelURL, .all) else { return .cpuOnly }
        return .all
    }

    /// Load the model for the Neural Engine. This can take half a minute, so call it in the background.
    static func prepareFastModel() throws {
        if let modelURL { _ = try ModelStore.shared.model(at: modelURL, .all) }
    }

    init(catalog: Catalog, modelURL: URL? = Detector.modelURL, units: MLComputeUnits = .all) throws {
        self.catalog = catalog
        self.modelURL = modelURL
        allowed = Set(catalog.labels)
        reader = PrintReader(catalog: catalog, usesShapes: modelURL != nil)
        guard let modelURL else {
            shapes = nil
            return
        }
        guard !allowed.isEmpty, allowed.count == catalog.labels.count,
              !allowed.contains("") else { throw DetectorError.labels }
        let (model, vision) = try ModelStore.shared.model(at: modelURL, units)
        let description = model.modelDescription
        let outputs = description.outputDescriptionsByName
        guard outputs["confidence"] != nil, outputs["coordinates"] != nil else {
            throw DetectorError.format
        }
        // The export pads the class columns to a multiple of 80.
        // Keep the trained label order strict and accept only numbered padding.
        if let declared = description.classLabels as? [String], !declared.isEmpty {
            guard declared.starts(with: catalog.labels),
                  declared.enumerated().dropFirst(catalog.labels.count).allSatisfy({
                      $0.element == String($0.offset)
                  }) else { throw DetectorError.labels }
        }
        shapes = Self.request(vision)
    }

    private static func request(_ model: VNCoreMLModel) -> VNCoreMLRequest {
        let detection = VNCoreMLRequest(model: model)
        detection.imageCropAndScaleOption = .scaleFill
        return detection
    }

    /// Switch to the Neural Engine once it's ready, keeping the current match.
    func useFastModel() throws {
        guard let modelURL else { return }
        shapes = Self.request(try ModelStore.shared.model(at: modelURL, .all).1)
        ModelStore.shared.release(modelURL, .cpuOnly)
    }

    func reset() {
        filter.reset()
        names.reset()
        latest = []
    }

    /// Decode at a bounded size, honor EXIF orientation and fit the whole photo in a square.
    /// The margins use the same gray as the model's training images.
    static func photo(from data: Data) throws -> CGImage {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2048
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw DetectorError.unreadable
        }
        let side = max(image.width, image.height)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let canvas = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw DetectorError.unreadable
        }
        let area = CGRect(x: (side - image.width) / 2, y: (side - image.height) / 2,
                          width: image.width, height: image.height)
        let gray: CGFloat = 114.0 / 255
        canvas.setFillColor(CGColor(srgbRed: gray, green: gray, blue: gray, alpha: 1))
        canvas.fill(CGRect(x: 0, y: 0, width: side, height: side))
        // Transparent cutouts would otherwise turn black, which hides the board.
        canvas.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        canvas.fill(area)
        canvas.draw(image, in: area)
        guard let result = canvas.makeImage() else { throw DetectorError.unreadable }
        return result
    }

    // The camera preview shows the same centered square.
    static func square(_ image: CIImage) -> CIImage {
        let e = image.extent
        let side = floor(min(e.width, e.height))
        let area = CGRect(x: floor(e.midX - side / 2), y: floor(e.midY - side / 2),
                          width: side, height: side)
        return image.cropped(to: area)
            .transformed(by: CGAffineTransform(translationX: -area.minX, y: -area.minY))
    }

    /// Find parts by shape. Printed names arrive separately through `nextTextJob` and `finish`,
    /// because reading text is too slow to hold up the camera.
    func analyzeFrame(_ square: CIImage, at time: Double) throws -> ScanResult {
        guard shapes != nil else {
            return filter.push(Reading.merge([], with: try reader.marks(in: square)), time: time)
        }
        latest = try parts(in: square)
        return filter.push(names.apply(to: latest, at: time), time: time)
    }

    struct TextJob {
        let turn: Int
        let objects: [Reading]
    }

    /// The text to look for in the frame just analyzed, if a reading is due.
    func nextTextJob(at time: Double) -> TextJob? {
        guard shapes != nil, names.wantsText(at: time, hasObjects: !latest.isEmpty) else { return nil }
        return TextJob(turn: names.turn, objects: latest)
    }

    func finish(_ job: TextJob, with marks: [Mark], at time: Double) {
        names.learn(Reading.merge(job.objects, with: marks), from: job.objects, at: time)
    }

    func analyzePhoto(_ square: CIImage) throws -> ScanResult {
        var objects = try parts(in: square)
        if shapes != nil, !objects.contains(where: { $0.score >= Stabilizer.stillScore }) {
            // Small parts can be missed at full size, so look again at the middle.
            let closer = try parts(in: square, zoomedTo: CGRect(x: 0.14, y: 0.14, width: 0.72, height: 0.72))
            if closer.contains(where: { $0.score >= Stabilizer.stillScore }) { objects = closer }
        }
        // The name may be printed in any direction.
        let printed = try (0..<4).flatMap { try reader.marks(in: square, turn: $0) }
        return Stabilizer.still(Reading.merge(objects, with: printed))
    }

    /// Detect parts in one region and return their boxes relative to the whole square.
    private func parts(in square: CIImage, zoomedTo area: CGRect) throws -> [Reading] {
        let side = square.extent.width
        let region = CGRect(x: area.minX * side, y: (1 - area.maxY) * side,
                            width: area.width * side, height: area.height * side).integral
        let image = square.cropped(to: region)
            .transformed(by: CGAffineTransform(translationX: -region.minX, y: -region.minY))
        return try parts(in: image).map { reading in
            var moved = reading
            moved.box = CGRect(x: area.minX + reading.box.minX * area.width,
                               y: area.minY + reading.box.minY * area.height,
                               width: reading.box.width * area.width, height: reading.box.height * area.height)
            return moved
        }
    }

    private func parts(in image: CIImage) throws -> [Reading] {
        guard let shapes else { return [] }
        try ModelStore.shared.running.withLock {
            try VNImageRequestHandler(ciImage: image, orientation: .up, options: [:]).perform([shapes])
        }
        let results = shapes.results ?? []
        if let features = results as? [VNCoreMLFeatureValueObservation], !features.isEmpty {
            return try decodedBoxes(features)
        }
        return try results.compactMap { observation in
            guard let object = observation as? VNRecognizedObjectObservation else { throw DetectorError.format }
            // Label confidences are shares that always add up to 1, even for a weak detection.
            // The observation's own confidence is the model's real score.
            guard let label = object.labels.first, object.confidence >= 0.25 else { return nil }
            if !allowed.contains(label.identifier) {
                if let index = Int(label.identifier), index >= catalog.labels.count { return nil }
                throw DetectorError.unknownLabel(label.identifier)
            }
            let runnerUp = object.labels.dropFirst().first?.confidence ?? 0
            return Reading(board: catalog.resolve(label.identifier), rawLabel: label.identifier,
                           score: object.confidence, box: Reading.fromVision(object.boundingBox),
                           contested: runnerUp > label.confidence * 0.7)
        }
    }

    // Vision can also expose the post-NMS features directly. The export uses
    // normalized center coordinates measured from the top left of the input.
    private func decodedBoxes(_ features: [VNCoreMLFeatureValueObservation]) throws -> [Reading] {
        guard let scores = features.first(where: { $0.featureName == "confidence" })?.featureValue.multiArrayValue,
              let boxes = features.first(where: { $0.featureName == "coordinates" })?.featureValue.multiArrayValue,
              scores.shape.count == 2, boxes.shape.count == 2,
              scores.shape[0] == boxes.shape[0], boxes.shape[1].intValue == 4,
              scores.shape[1].intValue >= catalog.labels.count else { throw DetectorError.format }

        var results: [Reading] = []
        for row in 0..<boxes.shape[0].intValue {
            let index = NSNumber(value: row)
            var best = 0
            var score: Float = 0
            for column in catalog.labels.indices {
                let value = scores[[index, NSNumber(value: column)]].floatValue
                if value > score { best = column; score = value }
            }
            guard score >= 0.25 else { continue }
            func coordinate(_ column: Int) -> CGFloat {
                CGFloat(boxes[[index, NSNumber(value: column)]].doubleValue)
            }
            let w = coordinate(2), h = coordinate(3)
            guard w > 0, h > 0 else { continue }
            let rect = CGRect(x: coordinate(0) - w / 2, y: coordinate(1) - h / 2, width: w, height: h)
            let label = catalog.labels[best]
            results.append(Reading(board: catalog.resolve(label), rawLabel: label, score: score,
                                   box: rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))))
        }
        return results
    }
}

/// Reads catalog names printed on parts. Use one instance per serial queue.
final class PrintReader {
    private let catalog: Catalog
    private let usesShapes: Bool
    private let text = VNRecognizeTextRequest()

    init(catalog: Catalog, usesShapes: Bool) {
        self.catalog = catalog
        self.usesShapes = usesShapes
        text.recognitionLevel = .accurate
        text.recognitionLanguages = ["en-US"]
        text.usesLanguageCorrection = false
        text.minimumTextHeight = 0.012
    }

    /// Names printed in the image after rotating it by a number of quarter turns.
    func marks(in square: CIImage, turn: Int = 0) throws -> [Mark] {
        let angle = [0, -CGFloat.pi / 2, .pi / 2, .pi][turn]
        let center = square.extent.midX
        let image = turn == 0 ? square : square.transformed(by: CGAffineTransform(translationX: center, y: center)
            .rotated(by: angle).translatedBy(x: -center, y: -center)).cropped(to: square.extent)
        try VNImageRequestHandler(ciImage: image, orientation: .up, options: [:]).perform([text])
        return (text.results ?? []).compactMap { observation in
            guard let line = observation.topCandidates(1).first, line.confidence >= 0.3,
                  let board = catalog.readBadge(line.string) else { return nil }
            let box = Reading.fromVision(observation.boundingBox)
            return Mark(board: board, text: line.string, score: line.confidence,
                        box: turn == 0 ? box : Reading.undoRotation(box, radians: angle),
                        standsAlone: line.confidence >= 0.5 && catalog.readMark(line.string) != nil
                            && (!usesShapes || Board.printKey(line.string).count > 3))
        }
    }
}
