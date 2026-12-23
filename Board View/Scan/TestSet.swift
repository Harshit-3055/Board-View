import Combine
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A photo labeled with the part it really shows, for measuring the scanner on real parts.
struct LabeledPhoto: Codable, Equatable, Identifiable {
    /// For parts the catalog doesn't have.
    static let other = "other"

    /// File name of the photo.
    let id: String
    let date: Date
    /// Catalog identifier of the real part, or `other`.
    let truth: String
    /// What the scanner answered.
    let guess: String
    let score: Float
    let wasSure: Bool
    /// The part's place in the photo: left, top, width and height, from 0 to 1.
    let box: [Double]

    var isRight: Bool { truth == guess }
}

/// Photos someone chose to keep by answering "Is this right?". They stay on this iPhone until they're shared or deleted.
@MainActor
final class TestSet: ObservableObject {
    @Published private(set) var photos: [LabeledPhoto]
    private let folder: URL
    private var list: URL { folder.appendingPathComponent("labels.json") }

    init(folder: URL = .applicationSupportDirectory.appendingPathComponent("Test photos")) {
        self.folder = folder
        photos = (try? Data(contentsOf: folder.appendingPathComponent("labels.json"))).flatMap { try? Self.decoder.decode([LabeledPhoto].self, from: $0) } ?? []
    }

    /// Share of answers that were right, or nil without any photos.
    var accuracy: Double? { photos.isEmpty ? nil : Double(photos.filter(\.isRight).count) / Double(photos.count) }

    func add(_ image: CGImage, _ reading: Reading, truth: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "\(truth.replacingOccurrences(of: "/", with: "-"))-\(UUID().uuidString.prefix(8)).jpg"
        let url = folder.appendingPathComponent(name)
        guard let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(file) else { throw CocoaError(.fileWriteUnknown) }
        let box = reading.box
        let photo = LabeledPhoto(id: name, date: .now, truth: truth, guess: reading.board.id, score: reading.score, wasSure: reading.isSure,
                                 box: [box.minX, box.minY, box.width, box.height].map { (Double($0) * 10_000).rounded() / 10_000 })
        try store([photo] + photos)
    }

    func delete(_ photo: LabeledPhoto) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(photo.id))
        try? store(photos.filter { $0.id != photo.id })
    }

    func deleteAll() {
        try? FileManager.default.removeItem(at: folder)
        photos = []
    }

    /// The photos and their labels in one zip file, for `Tools/check.sh --test-set`.
    func export() throws -> URL {
        let target = FileManager.default.temporaryDirectory.appendingPathComponent("Board View test photos.zip")
        try? FileManager.default.removeItem(at: target)
        var problem: NSError?, failure: Error?
        // Reading a folder "for uploading" gives a zip file of it.
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &problem) { zip in
            do { try FileManager.default.copyItem(at: zip, to: target) } catch { failure = error }
        }
        if let error = problem ?? failure { throw error }
        return target
    }

    private func store(_ next: [LabeledPhoto]) throws {
        try Self.encoder.encode(next).write(to: list, options: .atomic)
        photos = next
    }

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()
}
