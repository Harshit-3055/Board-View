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
        guard !arguments.isEmpty, arguments != ["--test-set"] else {
            print("Usage: check-photo [--model BoardDetector.mlpackage] photo1.jpg [photo2.jpg ...]")
            print("       check-photo [--model BoardDetector.mlpackage] --test-set folder")
            return
        }
        let catalog = Catalog(profiles: profiles, modelLabels: labels)
        // Set FAST_START=1 to use the CPU, as the app does right after it opens.
        let isQuick = ProcessInfo.processInfo.environment["FAST_START"] == "1"
        let detector = try Detector(catalog: catalog, modelURL: compiled, units: isQuick ? .cpuOnly : .all)
        print(compiled == nil ? "Printed names only" : "Object detector and printed names")
        if arguments[0] == "--test-set" {
            try evaluate(folder: URL(fileURLWithPath: arguments[1]), with: detector, catalog: catalog)
            return
        }
        for path in arguments {
            try autoreleasepool {
                let url = URL(fileURLWithPath: path)
                let image = try Detector.photo(from: Data(contentsOf: url))
                let result = try detector.analyzePhoto(CIImage(cgImage: image))
                switch result {
                case .match(let reading): print("\(url.lastPathComponent) → \(describe(reading))")
                case .several(let readings):
                    print("\(url.lastPathComponent) → \(readings.count) parts")
                    readings.forEach { print("    \(describe($0))") }
                default: print("\(url.lastPathComponent) → No clear match")
                }
            }
        }
    }

    private static func describe(_ reading: Reading) -> String {
        let basis = reading.evidence == .print ? "printed name" : (reading.isSure ? "shape" : "shape, unsure")
        return "\(reading.board.name) [\(reading.rawLabel)] \(String(format: "%.2f", reading.score)) by \(basis)"
    }
}
