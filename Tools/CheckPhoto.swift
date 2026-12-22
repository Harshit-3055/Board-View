import Foundation
import Vision
import CoreImage
import CoreML

/// Run the same detector and crop as the app on this Mac.
@main enum CheckPhoto {
    static func main() {
        do { try run() }
        catch {
            print("Unable to check photo. \(error.localizedDescription)")
            exit(1)
        }
    }

    private static func run() throws {
        var arguments = Array(CommandLine.arguments.dropFirst())
        let folder = URL(fileURLWithPath: "Board View/Resources")
        let profiles = try JSONDecoder().decode([Board].self,
            from: Data(contentsOf: folder.appendingPathComponent("Boards.json")))
        var compiled: URL?
        var labels: [String]?
        if arguments.count > 1 && arguments[0] == "--model" {
            arguments.removeFirst()
            let package = URL(fileURLWithPath: arguments.removeFirst())
            let manifest = package.deletingLastPathComponent().appendingPathComponent("class_names.json")
            labels = try JSONDecoder().decode([String].self, from: Data(contentsOf: manifest))
            compiled = try MLModel.compileModel(at: package)
        }
        defer { if let compiled { try? FileManager.default.removeItem(at: compiled) } }
        guard !arguments.isEmpty else {
            print("Usage: check-photo [--model BoardDetector.mlpackage] photo1.jpg [photo2.jpg ...]")
            return
        }
        let catalog = Catalog(profiles: profiles, modelLabels: labels)
        let detector = try Detector(catalog: catalog, modelURL: compiled)
        print(compiled == nil ? "Printed markings" : "Object detector")
        for path in arguments {
            try autoreleasepool {
                let url = URL(fileURLWithPath: path)
                let image = try Detector.photo(from: Data(contentsOf: url))
                let result = try detector.analyzePhoto(CIImage(cgImage: image))
                if case .match(let reading) = result {
                    print("\(url.lastPathComponent) → \(reading.board.name) [\(reading.rawLabel)] score \(reading.score), normalized box \(reading.box)")
                } else {
                    print("\(url.lastPathComponent) → No clear match")
                }
            }
        }
    }
}
