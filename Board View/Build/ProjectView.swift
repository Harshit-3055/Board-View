import SwiftUI

/// One project: a map of the circuit, then its parts, wiring, steps and code.
struct ProjectView: View {
    let catalog: Catalog
    @ViewState private var project: Project
    @EnvironmentObject private var kit: Kit
    @EnvironmentObject private var workshop: Workshop
    @Environment(\.dismiss) private var dismiss
    @ViewState private var page = Page.parts
    @ViewState private var focus: String?
    @ViewState private var change = ""
    @ViewState private var copied = false
    @ViewState private var confirmingDelete = false
    @ViewState private var reading: Page?
    @ViewState private var isStuck = false
    @ViewState private var isSimulating = false
    @ViewState private var codeFile: URL?

    private enum Page: String, CaseIterable, Identifiable {
        var id: String { rawValue }
        case parts = "Parts", wiring = "Wiring", steps = "Steps", code = "Code"
    }

    init(project: Project, catalog: Catalog) {
        _project = ViewState(initialValue: project)
        self.catalog = catalog
    }

    var body: some View {
        let result = WiringCheck(project, catalog: catalog)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("\(project.level.rawValue) · \(Self.time(project.minutes))".uppercased())
                            .font(.caption.bold()).tracking(1.1).foregroundStyle(Theme.mint)
                        Text(project.title).font(.largeTitle.bold()).tracking(-1).accessibilityAddTraits(.isHeader)
                        Text(project.summary).foregroundStyle(Color(white: 0.84)).lineSpacing(4)
                    }
                    WiringMap(project: project, catalog: catalog, focus: $focus)
                    safety(result)
                    Picker("Section", selection: $page) {
                        ForEach(Page.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    switch page {
                    case .parts: parts
                    case .wiring: wiring(result)
                    case .steps: steps
                    case .code: code
                    }
                    stuck
                    if workshop.hasKey { changes }
                }
                .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 36)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.base.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { id in
                if let board = catalog[id] { BoardProfile(board: board, catalog: catalog) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                if project.isGenerated {
                    ToolbarItem(placement: .primaryAction) {
                        Button(role: .destructive) { confirmingDelete = true } label: { Image(systemName: "trash") }
                            .accessibilityLabel("Delete project")
                    }
                }
            }
            .confirmationDialog("Delete this project?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { workshop.delete(project); dismiss() }
            }
        }
        .tint(Theme.mint)
        .presentationDragIndicator(.visible)
        .fullScreenCover(item: $reading) { page in
            ReadAloudView(project: project, instructions: page == .wiring ? project.wireInstructions : project.stepInstructions)
        }
        .sheet(isPresented: $isStuck) { TroubleView(project: project, catalog: catalog) }
        .sheet(isPresented: $isSimulating) {
            if let simulation = Simulation(project) { SimulatorView(project: project, simulation: simulation) }
        }
        .task(id: project.id) {
            // Each project gets its own folder, so two with the same name don't mix.
            codeFile = try? project.writeCode(to: .temporaryDirectory.appendingPathComponent("Code/\(project.id)"))
        }
        // Hands are busy while building, so keep the screen on.
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    static func time(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        let hours = Double(minutes) / 60
        return "\(hours.formatted(.number.precision(.fractionLength(0...1)))) h"
    }

    // MARK: Safety

    private func safety(_ result: WiringCheck) -> some View {
        let (icon, title, color): (String, String, Color) =
            !result.isSupported ? ("questionmark.circle.fill", "Wiring not checked", .orange)
            : !result.stops.isEmpty ? ("exclamationmark.octagon.fill", "Don't build this yet", WireStyle.power)
            : result.cautions.isEmpty ? ("checkmark.seal.fill", "No wiring problems found", Theme.mint)
            : ("exclamationmark.triangle.fill", "Check before you connect power", .orange)
        return VStack(alignment: .leading, spacing: 9) {
            Label(title, systemImage: icon).font(.headline).foregroundStyle(color)
            if !result.isSupported {
                Text("The app can't check wiring for this controller. Compare every pin with its documentation.").font(.subheadline)
            }
            ForEach(result.issues) { issue in
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Circle().fill(issue.level == .stop ? WireStyle.power : .orange).frame(width: 6, height: 6)
                    Text(issue.text).font(.subheadline).lineSpacing(2)
                }
            }
            if project.isGenerated {
                Text("Planned by AI, which can make mistakes. Compare each pin with the labels on your parts.")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(color.opacity(0.25)) }
    }

    // MARK: Parts

    private var parts: some View {
        let missing = project.missing(from: kit.counts)
        let listed = project.parts.filter { $0.board != nil }
        return VStack(alignment: .leading, spacing: 14) {
            ForEach(listed, id: \.ref) { part in
                if let board = part.board.flatMap({ catalog[$0] }) {
                    let need = missing.first { $0.id == board.id }
                    HStack(spacing: 13) {
                        NavigationLink(value: board.id) {
                            HStack(spacing: 13) {
                                PartTile(board: board, owned: need == nil, width: 72, height: 60)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(part.name + (part.quantity > 1 ? " ×\(part.quantity)" : "")).font(.headline)
                                    if let note = part.note { Text(note).font(.footnote).foregroundStyle(Theme.muted) }
                                    Label(need == nil ? "You have this" : "You need \(need!.count)",
                                          systemImage: need == nil ? "checkmark.circle.fill" : "cart")
                                        .font(.footnote).foregroundStyle(need == nil ? Theme.mint : .orange)
                                }
                                .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if need != nil {
                            Button("Got it") { withAnimation(.snappy) { kit.add(board.id) } }
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mint)
                                .padding(.horizontal, 13).frame(minHeight: 40)
                                .background(Theme.mint.opacity(0.1), in: Capsule())
                                .buttonStyle(.plain)
                                .accessibilityLabel("I have \(board.name). Add it to My Parts")
                        }
                    }
                }
            }
            if !project.extras.isEmpty {
                Divider().overlay(Theme.edge)
                Text("You also need").font(.headline)
                ForEach(project.extras, id: \.ref) { part in
                    let key = "extra-\(part.ref)", hasIt = workshop.isDone(key, in: project)
                    Button { withAnimation(.snappy(duration: 0.25)) { workshop.toggle(key, in: project) } } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Image(systemName: hasIt ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(hasIt ? Theme.mint : Theme.muted).frame(width: 24)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(part.name + (part.quantity > 1 ? " ×\(part.quantity)" : ""))
                                if let note = part.note { Text(note).font(.footnote).foregroundStyle(Theme.muted) }
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 40).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(hasIt ? "You have this" : "You need this")
                }
            }
            if let others = project.alternatives, !others.isEmpty {
                Text(others.contains("rpi-5") ? "Works with any Raspberry Pi that has the 40-pin header."
                     : "Also works with \(others.compactMap { catalog[$0]?.name }.formatted(.list(type: .or))).")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).panel()
    }

    // MARK: Wiring

    private func wiring(_ result: WiringCheck) -> some View {
        let shown = project.wires.indices.filter { index in
            focus == nil || project.wires[index].part == focus || project.wires[index].to == focus
        }
        let groups = Dictionary(grouping: shown) { project.wires[$0].part }.sorted { $0.value[0] < $1.value[0] }
        return VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(focus.flatMap { project.part($0)?.name }.map { "Wires for \($0)" } ?? "Tap each wire once it's connected")
                    .font(.subheadline).foregroundStyle(Theme.muted)
                Spacer(minLength: 0)
                if focus != nil { Button("Show all") { withAnimation { focus = nil } }.font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mint) }
            }
            readAloud("Read the wires to me", .wiring)
            ForEach(groups, id: \.key) { ref, wires in
                VStack(alignment: .leading, spacing: 10) {
                    Text(project.part(ref)?.name ?? ref).font(.headline)
                    ForEach(wires, id: \.self) { index in
                        wire(index, isWrong: result.stops.contains { $0.wire == index })
                    }
                }
            }
            HStack(spacing: 16) {
                legend("Power", WireStyle.power)
                legend("Ground", WireStyle.ground)
                Text("Other colors are signals").font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).panel()
    }

    private func wire(_ index: Int, isWrong: Bool) -> some View {
        let wire = project.wires[index], key = "wire-\(index)"
        let isDone = workshop.isDone(key, in: project), color = WireStyle.color(index, in: project)
        let end = wire.to == project.controller ? wire.toPin : "\(wire.toPin) · \(project.part(wire.to)?.name ?? wire.to)"
        return Button { withAnimation(.snappy(duration: 0.25)) { workshop.toggle(key, in: project) } } label: {
            HStack(spacing: 10) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle").font(.title3)
                    .foregroundStyle(isDone ? Theme.mint : Theme.muted)
                pin(wire.pin, color)
                HStack(spacing: 0) {
                    Circle().fill(color).frame(width: 7, height: 7)
                    Rectangle().fill(color).frame(height: 3).frame(minWidth: 14)
                    Circle().fill(color).frame(width: 7, height: 7)
                }
                pin(end, color)
                if isWrong { Image(systemName: "exclamationmark.octagon.fill").foregroundStyle(WireStyle.power) }
            }
            .opacity(isDone ? 0.5 : 1)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isDone)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(wire.pin) to \(end)\(isWrong ? ", has a problem" : "")")
        .accessibilityValue(isDone ? "Connected" : "Not connected")
        .accessibilityAddTraits(.isButton)
    }

    private func pin(_ name: String, _ color: Color) -> some View {
        Text(name).font(.system(.footnote, design: .monospaced).weight(.semibold))
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 9))
            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(color.opacity(0.5)) }
            .layoutPriority(1)
    }

    private func legend(_ name: String, _ color: Color) -> some View {
        HStack(spacing: 6) { Circle().fill(color).frame(width: 8, height: 8); Text(name).font(.caption).foregroundStyle(Theme.muted) }
    }

    // MARK: Steps

    private var steps: some View {
        let progress = workshop.progress(project)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ProgressView(value: progress).tint(Theme.mint)
                Text(progress.formatted(.percent.precision(.fractionLength(0)))).font(.caption.bold()).monospacedDigit()
                    .foregroundStyle(Theme.muted)
            }
            readAloud("Read the steps to me", .steps)
            ForEach(project.steps.indices, id: \.self) { index in
                let key = "step-\(index)", isDone = workshop.isDone(key, in: project)
                Button { withAnimation(.snappy(duration: 0.25)) { workshop.toggle(key, in: project) } } label: {
                    HStack(alignment: .top, spacing: 13) {
                        ZStack {
                            Circle().fill(isDone ? Theme.mint : Color.white.opacity(0.08))
                            if isDone { Image(systemName: "checkmark").font(.footnote.bold()).foregroundStyle(Theme.ink) }
                            else { Text("\(index + 1)").font(.subheadline.bold()) }
                        }
                        .frame(width: 32, height: 32)
                        Text(project.steps[index]).lineSpacing(4).multilineTextAlignment(.leading)
                            .foregroundStyle(isDone ? Theme.muted : .white)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 5)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(isDone ? "Done" : "Not done")
            }
            if progress == 1 {
                VStack(alignment: .leading, spacing: 8) {
                    Label("You built it!", systemImage: "party.popper.fill").font(.title3.bold()).foregroundStyle(Theme.mint)
                    Button("Start again") { withAnimation { workshop.reset(project) } }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.muted)
                }
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .sensoryFeedback(.success, trigger: progress == 1) { _, now in now }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).panel()
    }

    private func readAloud(_ title: String, _ page: Page) -> some View {
        Button { reading = page } label: { chip(title, "speaker.wave.2") }.buttonStyle(.plain)
            .accessibilityHint("Shows one at a time in large type and reads it aloud")
    }

    /// Help for a project that's built but doesn't behave.
    private var stuck: some View {
        Button { isStuck = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "stethoscope").font(.title2).foregroundStyle(Theme.mint).frame(width: 32)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Why isn't it working?").font(.headline)
                    Text("Find a loose wire, a wrong setting or a mistake in the code").font(.footnote).foregroundStyle(Theme.muted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Theme.muted)
            }
            .padding(16).panel(radius: 18).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Code

    private var code: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !project.libraries.isEmpty {
                Text("Install first: \(project.libraries.formatted(.list(type: .and)))").font(.subheadline)
            }
            HStack(spacing: 10) {
                Button {
                    UIPasteboard.general.string = project.code
                    copied = true
                } label: { chip(copied ? "Copied" : "Copy", copied ? "checkmark" : "doc.on.doc") }
                if let codeFile { ShareLink(item: codeFile) { chip("Send .\(project.language.fileExtension) file", "square.and.arrow.up") } }
            }
            .buttonStyle(.plain)
            .task(id: copied) {
                guard copied else { return }
                try? await Task.sleep(for: .seconds(2))
                copied = false
            }
            if Simulation(project) != nil {
                Button { isSimulating = true } label: { chip("Try it in a simulator", "play.laptopcomputer") }.buttonStyle(.plain)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Text(Self.highlighted(project.code, project.language)).font(.system(size: 12.5, design: .monospaced)).lineSpacing(3)
                    .textSelection(.enabled).fixedSize().padding(14)
            }
            .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
            Text(project.isGenerated ? "AI wrote this code and nobody has tested it. Read it before you run it." : uploadHint)
                .font(.footnote).foregroundStyle(Theme.muted)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).panel()
    }

    private var uploadHint: String {
        switch project.language {
        case .arduino: "Upload it from the Arduino IDE on a computer."
        case .python: "Save it on the Raspberry Pi and run it with python3."
        case .microPython: "Run it from the Thonny editor on a computer."
        }
    }

    /// Dim the comments so the instructions stand out.
    static func highlighted(_ code: String, _ language: Controller.Language = .arduino) -> AttributedString {
        let marker = language == .arduino ? "//" : "#"
        var result = AttributedString()
        let lines = code.split(separator: "\n", omittingEmptySubsequences: false)
        for (index, line) in lines.enumerated() {
            // Leave web addresses alone.
            let comment = line.range(of: marker).flatMap { $0.lowerBound > line.startIndex && line[line.index(before: $0.lowerBound)] == ":" ? nil : $0.lowerBound }
            var plain = AttributedString(line[..<(comment ?? line.endIndex)])
            plain.foregroundColor = line.hasPrefix("#") || (language != .arduino && (line.hasPrefix("import ") || line.hasPrefix("from "))) ? Color(red: 0.78, green: 0.57, blue: 1) : Color(white: 0.92)
            result += plain
            if let comment {
                var note = AttributedString(line[comment...])
                note.foregroundColor = Color(red: 0.45, green: 0.72, blue: 0.58)
                result += note
            }
            if index < lines.count - 1 { result += AttributedString("\n") }
        }
        return result
    }

    private func chip(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon).font(.subheadline.weight(.semibold))
            .padding(.horizontal, 15).frame(minHeight: 44)
            .background(Color.white.opacity(0.07), in: Capsule())
            .overlay { Capsule().strokeBorder(Theme.edge) }
    }

    // MARK: Changes with AI

    private var changes: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Change it").font(.title3.bold()).accessibilityAddTraits(.isHeader)
            if let working = workshop.working {
                WorkingCard(text: working) { workshop.cancel() }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(["Use only my parts", "Make it simpler", "Use an ESP32", "Add a display"], id: \.self) { text in
                            Button { send(text) } label: { chip(text, "wand.and.stars") }
                        }
                    }
                    .buttonStyle(.plain)
                }
                IdeaField(text: $change, prompt: "Or describe a change") { send(change) }
                if let problem = workshop.problem { ProblemNote(text: problem) }
            }
        }
    }

    private func send(_ text: String) {
        workshop.ask(text, kit: kit.counts, changing: project) { plan in
            change = ""
            withAnimation { project = plan; page = .parts; focus = nil }
        }
    }
}

struct IdeaField: View {
    @Binding var text: String
    let prompt: String
    var label = "Send idea"
    let send: () -> Void
    @FocusState private var isTyping: Bool
    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(prompt, text: $text, axis: .vertical)
                .lineLimit(1...4).focused($isTyping).submitLabel(.send)
                .padding(.vertical, 13).padding(.leading, 16)
                .onChange(of: text) { _, value in
                    // Return sends, as in a chat. Keep requests to a sensible size.
                    if value.hasSuffix("\n") { text = String(value.dropLast()); submit() }
                    else if value.count > 400 { text = String(value.prefix(400)) }
                }
                .accessibilityIdentifier("idea-field")
            Button(action: submit) {
                Image(systemName: "arrow.up").font(.headline.bold())
                    .foregroundStyle(isEmpty ? Theme.muted : Theme.ink)
                    .frame(width: 38, height: 38)
                    .background(isEmpty ? Color.white.opacity(0.08) : Theme.mint, in: Circle())
                    .frame(width: 48, height: 48).contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(isEmpty)
            .accessibilityLabel(label)
        }
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 24))
        .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(isTyping ? Theme.mint.opacity(0.7) : Theme.edge) }
    }

    private func submit() {
        guard !isEmpty else { return }
        isTyping = false
        send()
    }
}

struct ProblemNote: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill").font(.subheadline).foregroundStyle(.orange)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
