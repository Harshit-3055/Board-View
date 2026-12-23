import CoreGraphics
import CoreImage
import Foundation

/// Measure the scanner on photos labeled in the app. Unzip the exported file and pass its folder.
func evaluate(folder: URL, with detector: Detector, catalog: Catalog) throws {
    let photos = try JSONDecoder.testSet.decode([LabeledPhoto].self, from: Data(contentsOf: folder.appendingPathComponent("labels.json")))
    guard !photos.isEmpty else { print("The test set has no photos."); return }

    struct Answer { let truth: String; let guess: Reading?; var isRight: Bool { guess?.board.id == truth } }
    var answers = [Answer]()
    for photo in photos {
        try autoreleasepool {
            let image = try Detector.photo(from: Data(contentsOf: folder.appendingPathComponent(photo.id)))
            let found: [Reading] = switch try detector.analyzePhoto(CIImage(cgImage: image)) {
            case .match(let reading): [reading]
            case .several(let readings): readings
            default: []
            }
            // Compare the part the person labeled, not another one in the same photo.
            let place = photo.box.count == 4 ? CGRect(x: photo.box[0], y: photo.box[1], width: photo.box[2], height: photo.box[3]) : .null
            let guess = found.max { $0.box.overlap(place) < $1.box.overlap(place) }
            answers.append(Answer(truth: photo.truth, guess: guess))
        }
    }

    func percent(_ part: Int, _ whole: Int) -> String { whole == 0 ? "none" : "\(part) of \(whole) (\(Int((Double(part) / Double(whole) * 100).rounded()))%)" }
    func name(_ id: String) -> String { id == LabeledPhoto.other ? "Not in the catalog" : catalog[id]?.name ?? id }
    let known = answers.filter { $0.truth != LabeledPhoto.other }, others = answers.filter { $0.truth == LabeledPhoto.other }
    let sure = answers.filter { $0.guess?.isSure == true }
    print("Photos: \(answers.count)")
    print("Right part found: \(percent(known.filter(\.isRight).count, known.count))")
    print("Nothing found: \(percent(known.filter { $0.guess == nil }.count, known.count))")
    print("Right when it says “Identified”: \(percent(sure.filter(\.isRight).count, sure.count))")
    if !others.isEmpty { print("Parts outside the catalog left unnamed: \(percent(others.filter { $0.guess?.isSure != true }.count, others.count))") }

    print("\nMatches by appearance, at different scores")
    for limit: Float in [0.5, 0.6, 0.7, 0.75, 0.8, 0.9] {
        let shown = answers.filter { $0.guess?.evidence == .shape && ($0.guess?.score ?? 0) >= limit }
        print("  \(limit) or more: \(percent(shown.filter(\.isRight).count, shown.count)) right")
    }

    print("\nBy part")
    for (truth, group) in Dictionary(grouping: answers, by: \.truth).sorted(by: { name($0.key) < name($1.key) }) {
        let mistakes = Dictionary(grouping: group.filter { !$0.isRight }) { $0.guess.map { name($0.board.id) } ?? "nothing" }
            .sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.map { "\($0.key) ×\($0.value.count)" }
        let right = truth == LabeledPhoto.other ? "" : " \(percent(group.filter(\.isRight).count, group.count))"
        print("  \(name(truth)):\(right)" + (mistakes.isEmpty ? "" : (truth == LabeledPhoto.other ? " called " : ", taken for ") + mistakes.joined(separator: ", ")))
    }
}

private extension JSONDecoder {
    static var testSet: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
