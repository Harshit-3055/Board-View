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

/// One instance per serial analysis queue. All inference happens locally.
final class Detector {
    static var modelURL: URL? {
        Bundle.main.url(forResource: "BoardDetector", withExtension: "mlmodelc")
    }

    private let catalog: Catalog
    private let allowed: Set<String>
    private let request: VNImageBasedRequest
    private var filter = Stabilizer()

    init(catalog: Catalog, modelURL: URL? = Detector.modelURL) throws {
        self.catalog = catalog
        allowed = Set(catalog.labels)
        if let modelURL {
            guard !allowed.isEmpty, allowed.count == catalog.labels.count,
                  !allowed.contains("") else { throw DetectorError.labels }
            let config = MLModelConfiguration()
            config.computeUnits = .all
            let model = try MLModel(contentsOf: modelURL, configuration: config)
            let description = model.modelDescription
            let outputs = description.outputDescriptionsByName
            guard outputs["confidence"] != nil, outputs["coordinates"] != nil else {
                throw DetectorError.format
            }
            // The YOLO11s export pads 32 trained classes to 80 confidence columns.
            // Keep the trained label order strict and accept only numbered padding.
            if let declared = description.classLabels as? [String], !declared.isEmpty {
                guard declared.starts(with: catalog.labels),
                      declared.enumerated().dropFirst(catalog.labels.count).allSatisfy({
                          $0.element == String($0.offset)
                      }) else { throw DetectorError.labels }
            }
            let detection = VNCoreMLRequest(model: try VNCoreMLModel(for: model))
            detection.imageCropAndScaleOption = .scaleFill
            request = detection
        } else {
            let text = VNRecognizeTextRequest()
            text.recognitionLevel = .accurate
            text.recognitionLanguages = ["en-US"]
            text.usesLanguageCorrection = false
            text.minimumTextHeight = 0.018
            request = text
        }
    }

    func reset() { filter.reset() }

    /// Decode at a bounded size and honor EXIF orientation before selecting the visible square.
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
        let edge = min(image.width, image.height)
        let area = CGRect(x: (image.width - edge) / 2, y: (image.height - edge) / 2,
                          width: edge, height: edge)
        guard let cropped = image.cropping(to: area) else { throw DetectorError.unreadable }
        return cropped
    }

    // The preview and photo viewer both use a centered, aspect-fill square.
    static func square(_ image: CIImage) -> CIImage {
        let e = image.extent
        let side = floor(min(e.width, e.height))
        let area = CGRect(x: floor(e.midX - side / 2), y: floor(e.midY - side / 2),
                          width: side, height: side)
        return image.cropped(to: area)
            .transformed(by: CGAffineTransform(translationX: -area.minX, y: -area.minY))
    }

    func analyzeFrame(_ square: CIImage, at time: Double) throws -> ScanResult {
        let matches = try readings(in: square)
        return filter.push(matches, time: time)
    }

    func analyzePhoto(_ square: CIImage) throws -> ScanResult {
        // A still is one observation, regardless of the number of orientations tried.
        var single = Stabilizer()
        single.requiredHits = 1
        let upright = single.push(try readings(in: square), time: 0)
        guard request is VNRecognizeTextRequest, upright == .searching else { return upright }

        // Try alternate angles only on imports. Never override an ambiguous result.
        let center = square.extent.midX
        for angle: CGFloat in [-.pi / 4, .pi / 4, -.pi / 2, .pi / 2, .pi] {
            let transform = CGAffineTransform(translationX: center, y: center)
                .rotated(by: angle).translatedBy(x: -center, y: -center)
            let rotated = square.transformed(by: transform).cropped(to: square.extent)
            let hits = try readings(in: rotated).map { reading in
                Reading(board: reading.board, rawLabel: reading.rawLabel, score: reading.score,
                        box: Reading.undoRotation(reading.box, radians: angle))
            }
            if !hits.isEmpty { return single.push(hits, time: 0) }
        }
        return .searching
    }

    private func readings(in image: CIImage) throws -> [Reading] {
        let handler = VNImageRequestHandler(ciImage: image, orientation: .up, options: [:])
        try handler.perform([request])
        if let features = request.results as? [VNCoreMLFeatureValueObservation], !features.isEmpty {
            return try decodedBoxes(features)
        }
        var readings = [Reading]()
        for observation in request.results ?? [] {
            if let object = observation as? VNRecognizedObjectObservation {
                guard let label = object.labels.first, label.confidence >= 0.25 else { continue }
                if !allowed.contains(label.identifier) {
                    if let index = Int(label.identifier), (catalog.labels.count..<80).contains(index) { continue }
                    throw DetectorError.unknownLabel(label.identifier)
                }
                readings.append(Reading(board: catalog.resolve(label.identifier), rawLabel: label.identifier,
                                        score: label.confidence, box: Reading.fromVision(object.boundingBox)))
            } else if let text = observation as? VNRecognizedTextObservation {
                guard let line = text.topCandidates(1).first,
                      let board = catalog.readMark(line.string) else { continue }
                readings.append(Reading(board: board, rawLabel: line.string,
                                        score: line.confidence, box: Reading.fromVision(text.boundingBox)))
            } else {
                throw DetectorError.format
            }
        }
        return readings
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
