import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

/// What the on-device model may use to answer a question about a part.
enum PartFacts {
    static func text(_ board: Board, catalog: Catalog) -> String {
        var lines = ["Name: \(board.name)", "Kind: \(board.kind)", "Maker: \(board.maker)", "About: \(board.overview)", "How to recognize it: \(board.check)"]
        lines += board.specs.map { "\($0.name): \($0.value)" }
        if !board.interfaces.isEmpty { lines.append("Interfaces: \(board.interfaces.joined(separator: ", "))") }
        lines += (board.pins ?? []).map { "Pin \($0.name): \($0.role)" }
        if let controller = Controller.find(board.id) {
            func list(_ pins: Set<String>) -> String { pins.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.joined(separator: " ") }
            lines.append("Its pins use \(controller.logic) V signals. A higher voltage on a pin can damage it.")
            lines.append("Analog input pins: \(controller.analog.isEmpty ? "none" : list(controller.analog))")
            lines.append("I2C pins: SDA is \(controller.sda) and SCL is \(controller.scl). SPI pins: SCK is \(controller.sck), MOSI is \(controller.mosi), MISO is \(controller.miso)")
            lines.append("It's programmed in \(controller.language.rawValue).")
            if !controller.avoid.isEmpty { lines.append("Pins to avoid: " + controller.avoid.sorted { $0.key < $1.key }.map { "\($0.key), because \($0.value)" }.joined(separator: "; ")) }
        }
        if let supply = ModuleRule.all[board.id]?.supply { lines.append("Supply voltage: \(supply.lowerBound) to \(supply.upperBound) V") }
        if let addresses = ModuleRule.all[board.id]?.addresses, !addresses.isEmpty { lines.append("I2C address: usually \(addresses.joined(separator: " or "))") }
        let related = board.related.compactMap { catalog[$0]?.name }
        if !related.isEmpty { lines.append("Works with: \(related.joined(separator: ", "))") }
        lines += board.projects.map { "Project idea: \($0)" }
        return lines.joined(separator: "\n")
    }

    static func instructions(_ board: Board, catalog: Catalog) -> String {
        """
        You help a beginner understand one electronics part. Answer in 1 to 4 short sentences of plain English.
        Use only the facts below. If they don't answer the question, say you don't know and suggest the part's documentation. Never guess a pin, voltage or current.
        Don't help with mains voltage.

        Facts
        \(text(board, catalog: catalog))
        """
    }
}

/// Questions about a part, answered by Apple's model on the iPhone. Nothing is sent anywhere.
/// It needs iOS 26 and Apple Intelligence, so older iPhones don't show it.
struct PartQuestions: View {
    let board: Board
    let catalog: Catalog

    var body: some View {
        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            switch SystemLanguageModel.default.availability {
            case .available: QuestionBox(board: board, catalog: catalog)
            case .unavailable(.appleIntelligenceNotEnabled): note("Turn on Apple Intelligence in Settings to ask questions about this part, even offline.")
            case .unavailable(.modelNotReady): note("Questions about parts will work once this iPhone finishes downloading Apple Intelligence.")
            default: EmptyView()
            }
        }
        #endif
    }

    private func note(_ text: String) -> some View {
        Label(text, systemImage: "sparkles").font(.footnote).foregroundStyle(Theme.muted)
    }
}

#if canImport(FoundationModels)
@available(iOS 26, *)
private struct QuestionBox: View {
    let board: Board
    let catalog: Catalog
    @ViewState private var session: LanguageModelSession?
    @ViewState private var question = ""
    @ViewState private var asked = ""
    @ViewState private var answer = ""
    @ViewState private var task: Task<Void, Never>?

    private var suggestions: [String] {
        if Controller.find(board.id) != nil { return ["Which pins can read analog sensors?", "Is 5 V safe on its pins?", "Which pins should I avoid?"] }
        return board.pins == nil ? ["What is it for?", "How do I choose one?"] : ["How do I connect it?", "Which voltage does it need?", "What can I make with it?"]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Ask about it").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            IdeaField(text: $question, prompt: "Can it run from 3.3 V?", label: "Ask") { ask(question) }
                .disabled(task != nil)
            if asked.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions, id: \.self) { text in
                            Button { ask(text) } label: {
                                Text(text).font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 40)
                                    .background(Color.white.opacity(0.07), in: Capsule()).overlay { Capsule().strokeBorder(Theme.edge) }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 9) {
                    Text(asked).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.muted)
                    if answer.isEmpty { ProgressView() } else { Text(answer).lineSpacing(4).textSelection(.enabled) }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(16).panel(radius: 18)
            }
            Text("Answered on this iPhone from the facts on this page. It can be wrong, so check the voltage and pins before you connect anything.")
                .font(.footnote).foregroundStyle(Theme.muted)
        }
        .onDisappear { task?.cancel() }
    }

    private func ask(_ text: String) {
        guard task == nil else { return }
        asked = text
        answer = ""
        question = ""
        task = Task {
            defer { task = nil }
            // Keep one conversation, so follow-up questions make sense.
            let current = session ?? LanguageModelSession(instructions: PartFacts.instructions(board, catalog: catalog))
            session = current
            do {
                for try await part in current.streamResponse(to: text) { answer = part.content }
                if answer.isEmpty { answer = "No answer this time. Try asking in another way." }
            } catch {
                guard !Task.isCancelled else { return }
                // Start again next time, because a full or refused conversation can't continue.
                session = nil
                answer = "That couldn't be answered. Try a shorter question about its pins, power or uses."
            }
        }
    }
}
#endif
