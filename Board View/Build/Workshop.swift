import Combine
import Foundation

/// Built-in and saved projects, building progress and requests to the AI.
@MainActor
final class Workshop: ObservableObject {
    @Published private(set) var saved: [Project]
    /// Finished steps and connected wires, by project.
    @Published private(set) var done: [String: Set<String>]
    /// What the AI is doing right now, or nil when it's idle.
    @Published private(set) var working: String?
    @Published var problem: String?

    var hasKey: Bool { key != nil }
    private let key: String?
    let builtIn: [Project]
    let catalog: Catalog
    private let file: URL
    private let defaults: UserDefaults
    private var task: Task<Void, Never>?
    private static let doneKey = "projectProgress"

    init(catalog: Catalog, builtIn: [Project] = Project.bundled(), folder: URL = .applicationSupportDirectory,
         defaults: UserDefaults = .standard, key: String? = GeminiKey.bundled()) {
        self.catalog = catalog
        self.key = key
        self.builtIn = builtIn
        self.defaults = defaults
        file = folder.appendingPathComponent("Projects.json")
        saved = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Project].self, from: $0) } ?? []
        done = defaults.data(forKey: Self.doneKey).flatMap { try? JSONDecoder().decode([String: Set<String>].self, from: $0) } ?? [:]
    }

    /// Built-in projects, closest to ready first.
    func suggestions(for kit: [String: Int]) -> [(project: Project, missing: [Project.Need])] {
        let rows = builtIn.map { (project: $0, missing: $0.missing(from: kit)) }
        guard !kit.isEmpty else { return rows }
        return rows.enumerated().sorted {
            let a = $0.element.missing.reduce(0) { $0 + $1.count }, b = $1.element.missing.reduce(0) { $0 + $1.count }
            return (a, $0.offset) < (b, $1.offset)
        }.map(\.element)
    }

    func ask(_ idea: String, kit: [String: Int], changing project: Project? = nil, finished: @escaping (Project) -> Void) {
        guard working == nil else { return }
        guard let key else {
            problem = GeminiError.noKey.localizedDescription
            return
        }
        problem = nil
        working = "Reading your idea"
        task = Task { [weak self, catalog] in
            do {
                let plan = try await Gemini(key: key, catalog: catalog).plan(idea, kit: kit, changing: project) { self?.working = $0 }
                guard let self, !Task.isCancelled else { return }
                saved.insert(plan, at: 0)
                store()
                working = nil
                finished(plan)
            } catch {
                guard let self else { return }
                working = nil
                if !(error is CancellationError), !Task.isCancelled { problem = error.localizedDescription }
            }
        }
    }

    func cancel() {
        task?.cancel()
        working = nil
    }

    func delete(_ project: Project) {
        saved.removeAll { $0.id == project.id }
        done[project.id] = nil
        store()
        storeProgress()
    }

    func isDone(_ item: String, in project: Project) -> Bool { done[project.id]?.contains(item) == true }

    func toggle(_ item: String, in project: Project) {
        done[project.id, default: []].formSymmetricDifference([item])
        storeProgress()
    }

    func reset(_ project: Project) {
        done[project.id] = nil
        storeProgress()
    }

    /// Share of steps finished, from 0 to 1.
    func progress(_ project: Project) -> Double {
        let finished = project.steps.indices.filter { isDone("step-\($0)", in: project) }.count
        return project.steps.isEmpty ? 0 : Double(finished) / Double(project.steps.count)
    }

    private func store() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(saved).write(to: file, options: .atomic)
    }

    private func storeProgress() {
        if let data = try? JSONEncoder().encode(done) { defaults.set(data, forKey: Self.doneKey) }
    }
}
