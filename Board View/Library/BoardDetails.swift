import PDFKit
import SwiftUI

struct BoardDetails: View {
    let board: Board
    let catalog: Catalog
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            BoardProfile(board: board, catalog: catalog)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                }
                .navigationDestination(for: String.self) { id in
                    if let next = catalog[id] { BoardProfile(board: next, catalog: catalog) }
                }
        }
        .tint(Theme.mint)
        .presentationDragIndicator(.visible)
    }
}

/// Everything about one part. Used in its own sheet and inside projects.
struct BoardProfile: View {
    let board: Board
    let catalog: Catalog
    @EnvironmentObject private var kit: Kit
    @EnvironmentObject private var workshop: Workshop
    @ViewState private var diagram = false
    @ViewState private var project: Project?
    @ViewState private var showsAllProjects = false

    private var pinoutURL: URL? {
        guard let part = board.pinout else { return nil }
        return Bundle.main.url(forResource: part + "-full-pinout", withExtension: "pdf")
    }
    private var headerMap: HeaderMap? { HeaderMap(board: board) }
    private var related: [Board] { board.related.compactMap { catalog[$0] } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                hero
                VStack(alignment: .leading, spacing: 10) {
                    Text(board.kind.uppercased())
                        .font(.caption.bold()).tracking(1.1).foregroundStyle(Theme.mint)
                    Text(board.name).font(.largeTitle.bold()).tracking(-1)
                        .accessibilityAddTraits(.isHeader)
                    Text(board.overview).foregroundStyle(Color(white: 0.84)).lineSpacing(4)
                    OwnControl(board: board).padding(.top, 4)
                }
                VStack(alignment: .leading, spacing: 9) {
                    Label("Check the markings", systemImage: "viewfinder").font(.headline).foregroundStyle(Theme.mint)
                    Text(board.check).font(.subheadline).lineSpacing(3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(17)
                .background(Theme.mint.opacity(0.075), in: RoundedRectangle(cornerRadius: 18))

                if !board.specs.isEmpty {
                    specs
                    if pinoutURL != nil || headerMap != nil {
                        Button { diagram = true } label: {
                            HStack(spacing: 13) {
                                Image(systemName: "rectangle.connected.to.line.below")
                                    .font(.title2).foregroundStyle(Theme.mint)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Pinout diagram").font(.headline)
                                    Text(headerMap?.title ?? "\(board.reference) · Offline PDF")
                                        .font(.caption).foregroundStyle(Theme.muted)
                                }
                                Spacer()
                                Image(systemName: "arrow.up.left.and.arrow.down.right").font(.subheadline.bold())
                            }
                            .padding(18)
                            .panel(radius: 18)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("pinout-diagram")
                    }
                }

                if let pins = board.pins, !pins.isEmpty {
                    VStack(alignment: .leading, spacing: 13) {
                        heading("Connections")
                        VStack(spacing: 0) {
                            ForEach(pins.indices, id: \.self) { index in
                                if index > 0 { Divider() }
                                connection(pins[index])
                            }
                        }
                        .padding(.horizontal, 16)
                        .panel(radius: 18)
                        Text("The pin order varies between makers. Follow the labels on your part, not the order of this list.")
                            .font(.footnote).foregroundStyle(Theme.muted)
                    }
                }

                PartQuestions(board: board, catalog: catalog)

                projects

                if !board.projects.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        heading("Project ideas")
                        ForEach(board.projects, id: \.self) { idea in
                            Button { workshop.draft = Self.request(idea, with: board) } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 13) {
                                    Image(systemName: "lightbulb").foregroundStyle(Theme.mint)
                                    Text(idea).lineSpacing(3).multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                    Image(systemName: "arrow.up.right").font(.footnote.bold()).foregroundStyle(Theme.muted)
                                }
                                .padding(15).panel(radius: 16).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Puts this idea in the Build tab")
                        }
                    }
                }

                if !related.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        heading("Works with")
                        ForEach(related) { other in
                            NavigationLink(value: other.id) {
                                HStack {
                                    BoardRow(board: other)
                                    Image(systemName: "chevron.right").foregroundStyle(Theme.muted)
                                }
                            }
                        }
                        Text("Check voltage levels and module versions before connecting components.")
                            .font(.footnote).foregroundStyle(Theme.muted)
                    }
                }

                if board.link != nil || board.datasheet != nil {
                    VStack(alignment: .leading, spacing: 12) {
                        heading("References")
                        if let link = board.link, link.scheme == "https" {
                            resource(board.id == "telosb" ? "CC2420 radio documentation" : "Documentation", link)
                        }
                        if let url = board.datasheet, url.scheme == "https" { resource("Datasheet", url) }
                        Text("External links require an internet connection.").font(.footnote).foregroundStyle(Theme.muted)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 34)
        }
        .background(Theme.base.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Component details").font(.headline)
            }
            ToolbarItem(placement: .topBarTrailing) { BookmarkButton(board: board) }
        }
        .sheet(item: $project) { ProjectView(project: $0, catalog: catalog) }
        .sheet(isPresented: $diagram) {
            NavigationStack {
                Group {
                    if let url = pinoutURL { PinoutDocument(url: url) }
                    else if let headerMap { HeaderDiagram(map: headerMap) }
                }
                .navigationTitle(headerMap?.title ?? board.reference)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { diagram = false }
                    }
                }
            }
            .presentationDetents([.large])
        }
    }

    /// Built-in and saved projects with this part, closest to ready first.
    @ViewBuilder private var projects: some View {
        let rows = workshop.projects(using: board.id).map { (project: $0, missing: workshop.shortage($0, kit: kit.counts)) }
            .enumerated().sorted { ($0.element.missing.count, $0.offset) < ($1.element.missing.count, $1.offset) }.map(\.element)
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 13) {
                heading("Used in \(rows.count) \(rows.count == 1 ? "project" : "projects")")
                ForEach(rows.prefix(showsAllProjects ? rows.count : 3), id: \.project.id) { row in
                    Button { project = row.project } label: {
                        ProjectCard(project: row.project, missing: row.missing, progress: workshop.progress(row.project), catalog: catalog, showsNeeds: !kit.items.isEmpty)
                    }
                    .buttonStyle(.plain)
                }
                if rows.count > 3, !showsAllProjects {
                    Button("Show all \(rows.count)") { withAnimation { showsAllProjects = true } }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mint).frame(minHeight: 40)
                }
            }
        }
    }

    /// An idea from the catalog as a request, naming the part if the idea doesn't.
    static func request(_ idea: String, with board: Board) -> String {
        let text = idea.hasSuffix(".") ? String(idea.dropLast()) : idea
        return text.localizedCaseInsensitiveContains(board.name) ? text : "\(text), using the \(board.name)"
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            Mat(fine: true)
            BoardArt(board: board, showcase: true)
                .padding(.horizontal, 40)
                .padding(.top, 16).padding(.bottom, 33)
            Text(board.id == "arduino-uno" ? "Family example" : "Illustration")
                .font(.caption.weight(.medium)).foregroundStyle(Theme.muted)
                .padding(.horizontal, 16).padding(.bottom, 12)
        }
        .frame(height: 218)
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(Theme.edge) }
    }

    private var specs: some View {
        VStack(alignment: .leading, spacing: 13) {
            heading("Specifications")
            Text("Reference model · \(board.reference)").font(.subheadline).foregroundStyle(Theme.muted)
            VStack(spacing: 0) {
                row("Manufacturer", board.maker)
                ForEach(board.specs, id: \.name) { item in
                    Divider()
                    row(item.name, item.value)
                }
                if !board.interfaces.isEmpty {
                    Divider()
                    row("Interfaces", board.interfaces.joined(separator: ", "))
                }
            }
            .padding(.horizontal, 16)
            .panel(radius: 18)
            if !catalog.labels.isEmpty, Detector.modelURL != nil {
                Label(catalog.covers(board) ? "The scanner can recognize this part" : "Not recognized by the scanner yet",
                      systemImage: catalog.covers(board) ? "viewfinder" : "book")
                    .font(.footnote).foregroundStyle(Theme.muted)
            }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.title3.bold()).accessibilityAddTraits(.isHeader)
    }
    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).foregroundStyle(Theme.muted)
            Spacer(minLength: 0)
            Text(value).fontWeight(.medium).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
    private func connection(_ pin: Board.Pin) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(pin.name).font(.system(.subheadline, design: .monospaced).weight(.semibold))
                .foregroundStyle(Theme.mint)
                .frame(maxWidth: 118, alignment: .leading)
            Text(pin.role).font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
    private func resource(_ name: String, _ url: URL) -> some View {
        Link(destination: url) {
            HStack {
                Text(name).fontWeight(.medium)
                Spacer()
                Image(systemName: "arrow.up.right")
            }
            .foregroundStyle(Theme.mint)
            .padding(16)
            .panel(radius: 16)
        }
    }
}

private struct PinoutDocument: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.backgroundColor = .secondarySystemBackground
        view.document = PDFDocument(url: url)
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.autoScales = true
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {}
}
