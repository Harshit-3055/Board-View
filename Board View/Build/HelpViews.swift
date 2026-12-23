import SwiftUI

/// Finds out why a finished project doesn't work. The first checks are worked out on the phone, and Gemini can look further.
struct TroubleView: View {
    let project: Project
    let catalog: Catalog
    @EnvironmentObject private var workshop: Workshop
    @Environment(\.dismiss) private var dismiss
    @ViewState private var question = ""
    @ViewState private var asked = ""
    @ViewState private var diagnosis: Diagnosis?
    @ViewState private var problem: String?
    @ViewState private var task: Task<Void, Never>?
    @ViewState private var tried: Set<String> = []

    private var isAsking: Bool { task != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if workshop.hasKey { ask }
                    if let diagnosis {
                        list("What Gemini suggests", diagnosis.checks, note: diagnosis.summary)
                        Text("AI can be wrong. Unplug the power before you move any wire.").font(.footnote).foregroundStyle(Theme.muted)
                    }
                    list(diagnosis == nil ? "Try these first" : "Also worth checking", project.commonChecks(loose: workshop.loose(in: project), catalog: catalog),
                         note: "Worked out on this iPhone from your wiring and code.")
                }
                .padding(18).padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.base.ignoresSafeArea())
            .navigationTitle("Why isn't it working?").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(Theme.mint)
        .onDisappear { task?.cancel() }
    }

    private var ask: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("What happens?").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            if isAsking {
                Text("“\(asked)”").foregroundStyle(Theme.muted).lineLimit(3)
                WorkingCard(text: "Looking through your wiring and code") { task?.cancel(); task = nil }
            } else {
                IdeaField(text: $question, prompt: "The motor hums but doesn't turn", label: "Ask") { send(question) }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(["Nothing happens", "The readings are wrong", "It works, then stops", "The code won't upload"], id: \.self) { text in
                            Button { send(text) } label: {
                                Text(text).font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 42)
                                    .background(Color.white.opacity(0.07), in: Capsule()).overlay { Capsule().strokeBorder(Theme.edge) }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if let problem { ProblemNote(text: problem) }
                Text("Your words, this project's wiring and its code are sent to Google Gemini.").font(.caption).foregroundStyle(Theme.muted)
            }
        }
    }

    private func list(_ title: String, _ checks: [Diagnosis.Check], note: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Text(note).font(.subheadline).foregroundStyle(Theme.muted)
            }
            ForEach(Array(checks.enumerated()), id: \.offset) { _, check in
                let isTried = tried.contains(check.action)
                Button { withAnimation(.snappy(duration: 0.25)) { tried.formSymmetricDifference([check.action]) } } label: {
                    HStack(alignment: .top, spacing: 13) {
                        Image(systemName: isTried ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(isTried ? Theme.mint : Theme.muted)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(check.title).font(.headline)
                            Text(check.action).font(.subheadline).lineSpacing(3)
                            Text(check.result).font(.footnote).foregroundStyle(Theme.muted).lineSpacing(2)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .opacity(isTried ? 0.55 : 1)
                    .padding(16).panel(radius: 18).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(isTried ? "Tried" : "Not tried")
            }
        }
    }

    private func send(_ text: String) {
        asked = text
        problem = nil
        task = Task {
            do {
                let answer = try await workshop.diagnose(text, project: project)
                guard !Task.isCancelled else { return }
                withAnimation { diagnosis = answer }
                question = ""
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                problem = error.localizedDescription
            }
            task = nil
        }
    }
}

/// Moves a project into the Wokwi simulator, for trying it before buying any parts.
struct SimulatorView: View {
    let project: Project
    let simulation: Simulation
    @Environment(\.dismiss) private var dismiss
    @ViewState private var copied: String?

    private var codeName: String { project.language == .arduino ? "sketch.ino" : "main.py" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Try it before you buy anything").font(.title2.bold()).tracking(-0.4)
                    Text("Wokwi is a free simulator that runs in a browser. It's easiest on a computer, where you can paste both files side by side.")
                        .foregroundStyle(Theme.muted).lineSpacing(3)
                    step(1, "Open a new project") {
                        Link(destination: simulation.page) { label("Open Wokwi", "arrow.up.right") }
                        ShareLink(item: simulation.page) { label("Send the link", "square.and.arrow.up") }
                    }
                    step(2, "Replace everything in diagram.json") { copy("diagram.json", simulation.diagram) }
                    step(3, "Replace everything in \(codeName)") { copy(codeName, simulation.code) }
                    if !simulation.libraries.isEmpty {
                        step(4, "Add the libraries in the Library Manager tab", detail: simulation.libraries) { copy("libraries", simulation.libraries) }
                    }
                    ShareLink(item: files) { ActionLabel(title: "Send everything to a computer", icon: "square.and.arrow.up") }
                    if !simulation.notes.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("What's different", systemImage: "info.circle").font(.headline).foregroundStyle(Theme.mint)
                            ForEach(simulation.notes, id: \.self) { Text($0).font(.subheadline).lineSpacing(3) }
                        }
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading).panel(radius: 18)
                    }
                    Text("A simulator can't show loose wires, weak batteries or a sensor that needs adjusting.").font(.footnote).foregroundStyle(Theme.muted)
                }
                .padding(20).padding(.bottom, 20)
            }
            .background(Theme.base.ignoresSafeArea())
            .navigationTitle("Simulator").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(Theme.mint)
    }

    /// One message with everything in it, so it can go through AirDrop, mail or notes.
    private var files: String {
        """
        \(project.title) for the Wokwi simulator
        1. Open \(simulation.page.absoluteString)
        2. Replace diagram.json and \(codeName) with the text below.\(simulation.libraries.isEmpty ? "" : "\n3. Add these libraries: \(simulation.libraries.replacingOccurrences(of: "\n", with: ", "))")

        ===== diagram.json =====
        \(simulation.diagram)

        ===== \(codeName) =====
        \(simulation.code)
        """
    }

    private func step<Content: View>(_ number: Int, _ title: String, detail: String? = nil, @ViewBuilder buttons: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 13) {
            Text("\(number)").font(.subheadline.bold()).frame(width: 32, height: 32).background(Color.white.opacity(0.08), in: Circle())
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.headline).padding(.top, 5)
                if let detail { Text(detail).font(.subheadline).foregroundStyle(Theme.muted) }
                HStack(spacing: 10) { buttons() }.buttonStyle(.plain)
            }
        }
    }

    private func copy(_ name: String, _ text: String) -> some View {
        Button {
            UIPasteboard.general.string = text
            withAnimation { copied = name }
        } label: { label(copied == name ? "Copied" : "Copy \(name)", copied == name ? "checkmark" : "doc.on.doc") }
            .sensoryFeedback(.success, trigger: copied) { _, now in now == name }
    }

    private func label(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon).font(.subheadline.weight(.semibold))
            .padding(.horizontal, 15).frame(minHeight: 44)
            .background(Color.white.opacity(0.07), in: Capsule())
            .overlay { Capsule().strokeBorder(Theme.edge) }
    }
}
