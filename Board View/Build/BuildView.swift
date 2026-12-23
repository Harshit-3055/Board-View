import SwiftUI

/// From an idea or a drawer of parts to something you can build.
struct BuildView: View {
    let catalog: Catalog
    let isShown: Bool
    let open: (Board) -> Void
    let scan: () -> Void
    @EnvironmentObject private var kit: Kit
    @EnvironmentObject private var workshop: Workshop
    @ViewState private var idea = ""
    @ViewState private var picking = false
    @ViewState private var explaining = false
    @ViewState private var selected: Project?

    var body: some View {
        let rows = workshop.suggestions(for: kit.counts)
        let ready = kit.items.isEmpty ? [] : rows.filter { $0.missing.isEmpty }
        let close = kit.items.isEmpty ? [] : rows.filter { $0.missing.count == 1 }
        let rest = rows.filter { row in !ready.contains { $0.project.id == row.project.id } && !close.contains { $0.project.id == row.project.id } }
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                Text("Build").font(.largeTitle.bold()).tracking(-1).accessibilityAddTraits(.isHeader)
                ideas
                workbench
                if !workshop.saved.isEmpty {
                    section("Your projects", workshop.saved.map { ($0, workshop.shortage($0, kit: kit.counts)) })
                }
                if !ready.isEmpty { section("Ready to build", ready.map { ($0.project, $0.missing) }) }
                if !close.isEmpty { section("One part away", close.map { ($0.project, $0.missing) }) }
                if !rest.isEmpty { section(ready.isEmpty && close.isEmpty ? "Projects to try" : "More ideas", rest.map { ($0.project, $0.missing) }) }
            }
            .padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .sheet(isPresented: $picking) { PartPicker(catalog: catalog) }
        .sheet(isPresented: $explaining) { AIInfo() }
        .sheet(item: $selected, onDismiss: openFinished) { ProjectView(project: $0, catalog: catalog) }
        .onChange(of: isShown) { openFinished() }
        .onChange(of: workshop.unopened) { openFinished() }
        .onChange(of: workshop.draft, initial: true) { _, draft in
            guard let draft else { return }
            idea = draft
            selected = nil
            picking = false
            workshop.draft = nil
        }
    }

    /// Open a finished plan, unless something else is on screen. The tab shows a dot until then.
    private func openFinished() {
        guard isShown, selected == nil, !picking, !explaining, let project = workshop.unopened else { return }
        workshop.unopened = nil
        selected = project
    }

    // MARK: Ideas

    private var ideas: some View {
        let matches = idea.count > 2 ? workshop.builtIn.filter { $0.matches(idea) }.prefix(2) : []
        return VStack(alignment: .leading, spacing: 15) {
            Text("What do you want to build?").font(.title2.bold())
            if let working = workshop.working {
                Text("“\(idea)”").foregroundStyle(Theme.muted).lineLimit(2)
                WorkingCard(text: working) { workshop.cancel() }
            } else {
                IdeaField(text: $idea, prompt: "A robot that follows a line…") { ask(idea) }
                ForEach(Array(matches)) { project in
                    Button { selected = project } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "bolt.fill").foregroundStyle(Theme.mint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(project.title).font(.subheadline.weight(.semibold))
                                Text("Already in the app. Works offline.").font(.caption).foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Theme.muted)
                        }
                        .padding(.vertical, 4).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if let problem = workshop.problem { ProblemNote(text: problem) }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip("Surprise me", "dice", highlighted: true) { surprise() }
                        ForEach(["Smart doorbell", "Water my plants", "Room temperature on my phone", "Obstacle-avoiding robot"], id: \.self) { text in
                            chip(text, "lightbulb") { idea = text; ask(text) }
                        }
                    }
                }
                Button { explaining = true } label: {
                    Label("Ideas are sent to Google Gemini. Leave out personal details.", systemImage: "info.circle")
                        .font(.caption).foregroundStyle(Theme.muted).multilineTextAlignment(.leading)
                        .frame(minHeight: 30, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Explains how AI projects work")
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { LinearGradient(colors: [Theme.mint.opacity(0.16), Theme.panel.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing) }
        .clipShape(RoundedRectangle(cornerRadius: 26))
        .overlay { RoundedRectangle(cornerRadius: 26).strokeBorder(Theme.mint.opacity(0.22)) }
    }

    private func chip(_ title: String, _ icon: String, highlighted: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.subheadline.weight(.semibold))
                .foregroundStyle(highlighted ? Theme.mint : .white)
                .padding(.horizontal, 14).frame(minHeight: 42)
                .background(highlighted ? Theme.mint.opacity(0.12) : Color.white.opacity(0.07), in: Capsule())
                .overlay { Capsule().strokeBorder(highlighted ? Theme.mint.opacity(0.35) : Theme.edge) }
        }
        .buttonStyle(.plain)
    }

    private func ask(_ text: String) {
        workshop.ask(text, kit: kit.counts) { project in
            idea = ""
            workshop.unopened = project
        }
    }

    /// With AI, invent something from the owned parts. Without it, pick the closest built-in project.
    private func surprise() {
        if workshop.hasKey, !kit.items.isEmpty {
            idea = "Surprise me with a fun project I can build from the parts I own"
            ask(idea)
        } else {
            let rows = workshop.suggestions(for: kit.counts)
            let fewest = rows.map(\.missing.count).min() ?? 0
            selected = (kit.items.isEmpty ? rows : rows.filter { $0.missing.count == fewest }).randomElement()?.project
        }
    }

    // MARK: Workbench

    private var workbench: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .firstTextBaseline) {
                Text("My Parts").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                if !kit.items.isEmpty {
                    Text("\(kit.items.reduce(0) { $0 + $1.count })").font(.subheadline.bold()).foregroundStyle(Theme.muted).monospacedDigit()
                }
                Spacer()
                Button { picking = true } label: { Label("Add", systemImage: "plus").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mint).frame(minHeight: 40) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add parts")
            }
            Group {
                if kit.items.isEmpty {
                    VStack(spacing: 14) {
                        HStack(spacing: -8) {
                            ForEach(["arduino-uno", "hc-sr04", "servo"], id: \.self) { id in
                                PartTile(board: catalog[id], owned: false, width: 70, height: 58)
                                    .rotationEffect(.degrees(id == "arduino-uno" ? -7 : id == "servo" ? 7 : 0))
                            }
                        }
                        .accessibilityHidden(true)
                        Text("Your workbench is empty").font(.headline)
                        Text("Add the parts you own to see what you can build with them.")
                            .font(.subheadline).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                        HStack(spacing: 10) {
                            chip("Scan parts", "viewfinder", highlighted: true, action: scan)
                            chip("Pick from list", "square.grid.2x2") { picking = true }
                        }
                    }
                    .padding(.vertical, 24).padding(.horizontal, 16)
                    .frame(maxWidth: .infinity)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 14) {
                            ForEach(kit.items, id: \.id) { item in
                                if let board = catalog[item.id] { part(board, item.count) }
                            }
                            Button { picking = true } label: {
                                VStack(spacing: 8) {
                                    Image(systemName: "plus").font(.title2.bold()).foregroundStyle(Theme.mint)
                                    Text("Add").font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                                }
                                .frame(width: 84, height: 108)
                                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.mint.opacity(0.4), style: StrokeStyle(lineWidth: 1.4, dash: [5, 4])) }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Add parts")
                        }
                        .padding(16)
                    }
                    .frame(height: 146)
                }
            }
            .background { Mat() }
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(Theme.edge) }
            if !kit.items.isEmpty { basics }
        }
    }

    /// Almost every project needs these, and they're easy to forget.
    @ViewBuilder private var basics: some View {
        let missing = Board.basics.filter { kit.count($0) == 0 }.compactMap { catalog[$0] }
        if !missing.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                Text("Do you have these too?").font(.subheadline).foregroundStyle(Theme.muted)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(missing) { board in
                            chip(Board.packs.contains(board.id) && !board.name.hasSuffix("s") ? board.name + "s" : board.name, "plus") {
                                withAnimation(.snappy(duration: 0.25)) { kit.add(board.id) }
                            }
                            .accessibilityLabel("Add \(board.name) to My Parts")
                        }
                    }
                }
            }
        }
    }

    private func part(_ board: Board, _ count: Int) -> some View {
        Button { open(board) } label: {
            VStack(spacing: 7) {
                BoardArt(board: board).frame(width: 104, height: 68)
                Text(board.name).font(.caption.weight(.semibold)).lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.center).minimumScaleFactor(0.85).frame(width: 108)
            }
            .frame(height: 108)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) { if count > 1, !Board.packs.contains(board.id) { CountBadge(count: count) } }
        .contextMenu {
            Button { kit.add(board.id) } label: { Label("Add one", systemImage: "plus") }
            Button { kit.remove(board.id) } label: { Label("Remove one", systemImage: "minus") }
            Button(role: .destructive) { withAnimation { kit.set(board.id, to: 0) } } label: { Label("Remove from My Parts", systemImage: "trash") }
        }
        .transition(.scale(scale: 0.6).combined(with: .opacity))
        .accessibilityLabel(Board.packs.contains(board.id) ? board.name : "\(board.name), \(count) owned")
        .accessibilityHint("Shows details. Touch and hold to change the number")
    }

    // MARK: Projects

    private func section(_ title: String, _ rows: [(Project, Shortage)]) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            ForEach(rows, id: \.0.id) { project, missing in
                Button { selected = project } label: {
                    ProjectCard(project: project, missing: missing, progress: workshop.progress(project), catalog: catalog, showsNeeds: !kit.items.isEmpty)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct ProjectCard: View {
    let project: Project
    let missing: Shortage
    let progress: Double
    let catalog: Catalog
    let showsNeeds: Bool

    private var boards: [Board] {
        project.parts.compactMap(\.board).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.compactMap { catalog[$0] }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: -10) {
                ForEach(boards.prefix(4)) { board in
                    PartTile(board: board, owned: !showsNeeds || !missing.parts.contains { $0.id == board.id }, width: 64, height: 54)
                }
                Spacer(minLength: 0)
                if progress > 0 {
                    ZStack {
                        Circle().stroke(Color.white.opacity(0.1), lineWidth: 4)
                        Circle().trim(from: 0, to: progress).stroke(Theme.mint, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90))
                        Image(systemName: progress == 1 ? "checkmark" : "hammer.fill").font(.caption.bold()).foregroundStyle(Theme.mint)
                    }
                    .frame(width: 38, height: 38)
                    .accessibilityLabel("\(Int(progress * 100)) percent built")
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(project.title).font(.headline)
                Text(project.summary).font(.subheadline).foregroundStyle(Theme.muted).lineLimit(2)
            }
            .multilineTextAlignment(.leading)
            HStack(spacing: 8) {
                if showsNeeds { status }
                Text("\(project.level.rawValue) · \(ProjectView.time(project.minutes))").font(.caption.weight(.medium)).foregroundStyle(Theme.muted)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(radius: 22)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var status: some View {
        let count = missing.count
        let name = missing.parts.first.flatMap { catalog[$0.id]?.name } ?? missing.extras.first?.name ?? "part"
        let text = count == 0 ? "Ready to build" : count == 1 ? "Needs \(name)" : "Needs \(count) parts"
        return Text(text).font(.caption.bold()).lineLimit(1)
            .foregroundStyle(count == 0 ? Theme.ink : .orange)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(count == 0 ? AnyShapeStyle(Theme.mint) : AnyShapeStyle(Color.orange.opacity(0.13)), in: Capsule())
    }
}

/// What happens to the words someone types. Linked from the idea box.
struct AIInfo: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Gemini plans it, the app checks it").font(.title2.bold()).tracking(-0.4)
                    Text("Google's AI picks the parts, wiring, steps and code. This app then checks the wiring for mistakes. AI can still be wrong, so compare each pin with your own parts.")
                        .foregroundStyle(Theme.muted).lineSpacing(3)
                    VStack(alignment: .leading, spacing: 14) {
                        note("paperplane", "The idea you type and your parts list are sent to Google. If you ask why a project doesn't work, so are its wiring and code. Scans and photos never are.")
                        note("eye", "Google may use what you type to improve its products, and people may read it. Leave out personal details.")
                        note("person.badge.shield.checkmark", "Google requires people using Gemini here to be 18 or older.")
                        note("bolt", "The built-in projects don't use AI and work offline.")
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading).panel(radius: 18)
                }
                .padding(22)
            }
            .background(Theme.base.ignoresSafeArea())
            .navigationTitle("About AI projects").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(Theme.mint)
        .presentationDetents([.medium, .large])
    }

    private func note(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon).foregroundStyle(Theme.mint).frame(width: 24)
            Text(text).font(.subheadline).lineSpacing(3)
        }
    }
}
