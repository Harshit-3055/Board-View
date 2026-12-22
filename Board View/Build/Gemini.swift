import Foundation

/// The app's own Gemini key, read from GeminiKey.txt when the app is built.
/// That file is ignored by git. Anyone with a copy of the app could still extract the key,
/// so use one from a Google project without billing.
enum GeminiKey {
    static func bundled() -> String? {
        guard let url = Bundle.main.url(forResource: "GeminiKey", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return clean(text)
    }

    /// Nil for an empty file or the placeholder.
    static func clean(_ text: String) -> String? {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.count < 20 || key.contains(where: \.isWhitespace) || key.hasPrefix("PASTE") ? nil : key
    }
}

enum GeminiError: LocalizedError, Equatable {
    case noKey, badKey, blocked, limit, offline, busy, unreadable, declined(String)

    var errorDescription: String? {
        switch self {
        case .noKey: "This copy of the app has no Gemini key, so it can only open the built-in projects."
        case .badKey: "Google didn't accept the app's Gemini key. Replace it in GeminiKey.txt and rebuild the app."
        case .blocked: "Google refused the request. Check your project in Google AI Studio."
        case .limit: "You've reached Gemini's free limit for now. Try again later. The built-in projects still work."
        case .offline: "No internet connection. The built-in projects still work."
        case .busy: "Gemini is busy. Try again in a moment."
        case .unreadable: "Gemini's answer couldn't be used. Try again or describe the idea differently."
        case .declined(let reason): reason
        }
    }
}

/// Turns an idea into a project with the Gemini API.
struct Gemini: Sendable {
    let key: String
    let catalog: Catalog
    var send: @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }

    // Each model has its own free limit, so the next one is tried when a model is busy, full or retired.
    static let models = ["gemini-helium", "gemini-4-hydrogen", "gemini-3.8-flash"]
    private static let host = "https://generativelanguage.googleapis.com/v1beta/"

    /// Plan a project, check its wiring and give the AI one chance to fix any mistakes.
    func plan(_ idea: String, kit: [String: Int], changing current: Project? = nil,
              progress: @MainActor (String) -> Void = { _ in }) async throws -> Project {
        var prompt = "What the person wrote: \(idea)"
        if let current, let old = Self.text(of: current) {
            prompt = "Change this project as asked. Keep everything else the same.\n\(prompt)\n\nCurrent project:\n\(old)"
        }
        await progress("Planning the parts and wiring")
        let first = try await ask(prompt, kit: kit, idea: idea)
        await progress("Checking every connection")
        let problems = WiringCheck(first, catalog: catalog).stops
        guard !problems.isEmpty, let draft = Self.text(of: first) else { return first }

        await progress("Fixing the wiring")
        let fix = "\(prompt)\n\nYour draft:\n\(draft)\n\nA wiring checker found these mistakes. Fix them and return the whole project:\n"
            + problems.map { "- \($0.text)" }.joined(separator: "\n")
        // Keep the draft if the second try fails. The app still shows its mistakes.
        guard let second = try? await ask(fix, kit: kit, idea: idea) else { return first }
        return WiringCheck(second, catalog: catalog).stops.count <= problems.count ? second : first
    }

    private func ask(_ prompt: String, kit: [String: Int], idea: String) async throws -> Project {
        var last: Error = GeminiError.busy
        for model in Self.models {
            do {
                let data = try await fetch(request(prompt, kit: kit, model: model))
                return try Self.project(from: data, idea: idea, catalog: catalog)
            } catch let error as GeminiError where [.limit, .busy].contains(error) {
                last = error
            }
        }
        throw last
    }

    private func fetch(_ request: URLRequest) async throws -> Data {
        let data: Data, response: URLResponse
        do { (data, response) = try await send(request) }
        catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw error.code == .timedOut ? GeminiError.busy : GeminiError.offline
        }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200..<300: return data
        case 400 where String(decoding: data, as: UTF8.self).contains("API_KEY_INVALID"), 401: throw GeminiError.badKey
        case 403: throw GeminiError.blocked
        case 429: throw GeminiError.limit
        case 404, 408, 500...599: throw GeminiError.busy
        default: throw GeminiError.unreadable
        }
    }

    func request(_ prompt: String, kit: [String: Int], model: String) throws -> URLRequest {
        var request = URLRequest(url: URL(string: Self.host + "interactions")!, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("2026-05-20", forHTTPHeaderField: "Api-Revision")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model,
            "store": false,
            "system_instruction": instructions(kit: kit),
            "input": prompt,
            "generation_config": ["thinking_level": "medium"],
            "response_format": ["type": "text", "mime_type": "application/json", "schema": Self.schema(catalog)]
        ] as [String: Any])
        return request
    }

    private func instructions(kit: [String: Int]) -> String {
        let modules = catalog.boards.filter { Controller.find($0.id) == nil && $0.pins != nil }.map { board in
            "\(board.id): \(board.name). Pins: \((board.pins ?? []).map(\.name).joined(separator: "; "))"
        }
        let controllers = Controller.ids.compactMap { id in Controller.find(id).map { board in
            let pins = board.digital.union(board.analog).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            return "\(id): \(board.name), \(board.logic) V signals. Pins: \(pins.joined(separator: " ")) 5V 3.3V GND VIN. I2C: SDA=\(board.sda), SCL=\(board.scl)"
        } }
        let owned = kit.sorted { $0.key < $1.key }.compactMap { id, count in catalog[id].map { "\(count) x \($0.id)" } }
        return """
        You plan small electronics projects for students. Reply only with JSON that matches the schema.

        Rules
        - Use exactly one controller from the list below. Prefer one the person owns, and prefer parts they own when they suit the idea.
        - Give each part a short, unique, lowercase ref. If a project needs two of the same module, list them as two parts with different refs.
        - Set catalog_id to an id from the lists. Use "none" for anything else, such as LEDs, resistors, batteries, motors, frames and jumper wires.
        - List every wire, including power and ground for every module. Use pin names exactly as listed. Never put two signals on one controller pin, except shared I2C and SPI lines.
        - Respect voltages. Never connect 5 V to a 3.3 V part, and never send a 5 V signal into a 3.3 V controller. Drive motors and pumps through a driver or relay with their own supply.
        - Stay with safe, low-voltage projects. Never include mains wiring, weapons or anything meant to harm, track or spy on people.
        - Write 4 to 8 short steps in plain English. Say where power must be off.
        - Write complete Arduino code that matches the wiring, with brief comments. List only the libraries it uses.
        - If the message isn't an electronics idea, or it breaks a rule, set can_build to false and explain briefly in reason. Leave the other fields empty.

        Controllers
        \(controllers.joined(separator: "\n"))

        Modules
        \(modules.joined(separator: "\n"))

        Parts the person owns: \(owned.isEmpty ? "none listed" : owned.joined(separator: ", "))
        """
    }

    private static func schema(_ catalog: Catalog) -> [String: Any] {
        func text(_ about: String) -> [String: Any] { ["type": "string", "description": about] }
        func object(_ fields: [String: Any]) -> [String: Any] {
            ["type": "object", "properties": fields, "required": fields.keys.sorted()]
        }
        func list(_ item: [String: Any]) -> [String: Any] { ["type": "array", "items": item] }
        return object([
            "can_build": ["type": "boolean"],
            "reason": text("Why it can't be built. Empty if it can."),
            "title": text("Short project name"),
            "summary": text("One sentence about what it does"),
            "level": ["type": "string", "enum": Project.Level.allCases.map(\.rawValue)],
            "minutes": ["type": "integer", "description": "Realistic building time"],
            "controller": text("The ref of the controller part"),
            "parts": list(object([
                "ref": text("Unique lowercase name"), "catalog_id": text("An id from the lists, or none"),
                "name": text("Name to show"), "quantity": ["type": "integer"], "note": text("Short buying tip, or empty")
            ])),
            "wires": list(object([
                "part": text("ref of the module"), "pin": text("Pin on that module"),
                "to": text("ref at the other end, usually the controller"), "to_pin": text("Pin at the other end")
            ])),
            "steps": list(["type": "string"]),
            "libraries": list(["type": "string"]),
            "code": text("Complete program")
        ])
    }

    private struct Answer: Codable {
        struct Part: Codable { let ref: String; let catalog_id: String; let name: String; let quantity: Int; let note: String }
        struct Wire: Codable { let part: String; let pin: String; let to: String; let to_pin: String }
        let can_build: Bool
        let reason: String
        let title: String
        let summary: String
        let level: String
        let minutes: Int
        let controller: String
        let parts: [Part]
        let wires: [Wire]
        let steps: [String]
        let libraries: [String]
        let code: String
    }

    private struct Reply: Decodable {
        struct Step: Decodable {
            struct Content: Decodable { let type: String?; let text: String? }
            let type: String
            let content: [Content]?
        }
        let status: String
        let steps: [Step]?
    }

    static func project(from data: Data, idea: String, catalog: Catalog) throws -> Project {
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data), reply.status == "completed" else {
            throw GeminiError.unreadable
        }
        let text = (reply.steps ?? []).filter { $0.type == "model_output" }.flatMap { $0.content ?? [] }
            .compactMap(\.text).joined()
        guard let answer = try? JSONDecoder().decode(Answer.self, from: Data(text.utf8)) else { throw GeminiError.unreadable }
        guard answer.can_build else {
            throw GeminiError.declined(answer.reason.isEmpty ? "That doesn't look like something to build. Try describing a gadget or robot." : answer.reason)
        }
        let parts = answer.parts.map { part in
            Project.Part(ref: part.ref, board: catalog[part.catalog_id] == nil ? nil : part.catalog_id, name: part.name,
                         quantity: min(max(part.quantity, 1), 20), note: part.note.isEmpty ? nil : part.note)
        }
        guard !answer.title.isEmpty, !answer.steps.isEmpty, !answer.wires.isEmpty,
              Set(parts.map(\.ref)).count == parts.count, parts.contains(where: { $0.ref == answer.controller }) else {
            throw GeminiError.unreadable
        }
        return Project(id: "ai-" + UUID().uuidString, title: answer.title, summary: answer.summary,
                       level: Project.Level(rawValue: answer.level) ?? .intermediate, minutes: min(max(answer.minutes, 5), 2000),
                       controller: answer.controller, alternatives: nil, parts: parts,
                       wires: answer.wires.map { .init(part: $0.part, pin: $0.pin, to: $0.to, toPin: $0.to_pin) },
                       steps: answer.steps, libraries: answer.libraries, code: answer.code, idea: idea)
    }

    private static func text(of project: Project) -> String? {
        let answer = Answer(can_build: true, reason: "", title: project.title, summary: project.summary, level: project.level.rawValue,
                            minutes: project.minutes, controller: project.controller,
                            parts: project.parts.map { .init(ref: $0.ref, catalog_id: $0.board ?? "none", name: $0.name, quantity: $0.quantity, note: $0.note ?? "") },
                            wires: project.wires.map { .init(part: $0.part, pin: $0.pin, to: $0.to, to_pin: $0.toPin) },
                            steps: project.steps, libraries: project.libraries, code: project.code)
        return (try? JSONEncoder().encode(answer)).map { String(decoding: $0, as: UTF8.self) }
    }
}
