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
    /// A finished plan that hasn't been opened yet, because it arrived while another screen was open.
    @Published var unopened: Project?
    /// An idea to put in the Build tab, picked on a part's page.
    @Published var draft: String?

    var hasKey: Bool { key != nil }
    private let key: String?
    let builtIn: [Project]
    let catalog: Catalog
    private var file: ProjectFile
    private let defaults: UserDefaults
    private var task: Task<Void, Never>?
    private static let doneKey = "projectProgress"

    init(catalog: Catalog, builtIn: [Project] = Project.bundled(), folder: URL = .applicationSupportDirectory,
         defaults: UserDefaults = .standard, key: String? = GeminiKey.bundled()) {
        self.catalog = catalog
        self.key = key
        self.builtIn = builtIn
        self.defaults = defaults
        var file = ProjectFile(url: folder.appendingPathComponent("Projects.json"))
        saved = file.load()
        self.file = file
        done = defaults.data(forKey: Self.doneKey).flatMap { try? JSONDecoder().decode([String: Set<String>].self, from: $0) } ?? [:]
    }

    /// Built-in projects, closest to ready first.
    func suggestions(for kit: [String: Int]) -> [(project: Project, missing: Shortage)] {
        let rows = builtIn.map { (project: $0, missing: shortage($0, kit: kit)) }
        guard !kit.isEmpty else { return rows }
        return rows.enumerated().sorted { ($0.element.missing.count, $0.offset) < ($1.element.missing.count, $1.offset) }.map(\.element)
    }

    func shortage(_ project: Project, kit: [String: Int]) -> Shortage {
        Shortage(parts: project.missing(from: kit), extras: project.extras.filter { !isDone("extra-\($0.ref)", in: project) })
    }

    /// Built-in and saved projects that use a part.
    func projects(using id: String) -> [Project] { (saved + builtIn).filter { $0.uses(id) } }

    /// Ask the AI why a project doesn't work.
    func diagnose(_ problem: String, project: Project) async throws -> Diagnosis {
        guard let key else { throw GeminiError.noKey }
        return try await Gemini(key: key, catalog: catalog).diagnose(problem, project: project, unticked: loose(in: project).map { project.describe($0) })
    }

    /// Wires that aren't ticked as connected.
    func loose(in project: Project) -> [Project.Wire] {
        project.wires.indices.filter { !isDone("wire-\($0)", in: project) }.map { project.wires[$0] }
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
        if unopened?.id == project.id { unopened = nil }
        store()
        storeProgress()
    }

    func isDone(_ item: String, in project: Project) -> Bool { done[project.id]?.contains(item) == true }

    func toggle(_ item: String, in project: Project) {
        done[project.id, default: []].formSymmetricDifference([item])
        storeProgress()
    }

    /// Untick the steps and wires, but keep what someone already has.
    func reset(_ project: Project) {
        done[project.id] = done[project.id]?.filter { $0.hasPrefix("extra-") }
        storeProgress()
    }

    /// Share of steps finished, from 0 to 1.
    func progress(_ project: Project) -> Double {
        let finished = project.steps.indices.filter { isDone("step-\($0)", in: project) }.count
        return project.steps.isEmpty ? 0 : Double(finished) / Double(project.steps.count)
    }

    private func store() {
        do { try file.save(saved) } catch { problem = "The project couldn't be saved. Check that this iPhone has free storage." }
    }

    private func storeProgress() {
        if let data = try? JSONEncoder().encode(done) { defaults.set(data, forKey: Self.doneKey) }
    }
}
