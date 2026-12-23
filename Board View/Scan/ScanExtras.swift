import SwiftUI

/// Parts found recently.
struct HistoryView: View {
    let catalog: Catalog
    @EnvironmentObject private var history: History
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    let rows = history.items.filter { catalog[$0.id] != nil }
                    if rows.isEmpty {
                        ContentUnavailableView("No recent scans", systemImage: "clock", description: Text("Parts you scan are listed here."))
                            .padding(.top, 60)
                    }
                    ForEach(rows) { item in
                        if let board = catalog[item.id] {
                            NavigationLink(value: board.id) {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        BoardRow(board: board)
                                        Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Theme.muted)
                                    }
                                    Text(item.date.formatted(.relative(presentation: .named)) + (item.isSure ? "" : " · possible match"))
                                        .font(.footnote).foregroundStyle(Theme.muted)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu { Button("Remove", systemImage: "trash", role: .destructive) { withAnimation { history.remove(item.id) } } }
                            .padding(.vertical, 12)
                            Divider().overlay(Theme.edge)
                        }
                    }
                }
                .padding(.horizontal, 18).padding(.bottom, 30)
            }
            .background(Theme.base.ignoresSafeArea())
            .navigationTitle("Recent scans").navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { id in
                if let board = catalog[id] { BoardProfile(board: board, catalog: catalog) }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                if !history.items.isEmpty { ToolbarItem(placement: .cancellationAction) { Button("Clear") { withAnimation { history.clear() } } } }
            }
        }
        .tint(Theme.mint)
    }
}

/// A result someone says is wrong, with the picture it came from.
struct Mistake: Identifiable {
    let id = UUID()
    let image: CGImage
    let reading: Reading
}

/// Pick the part it really is.
struct CorrectionView: View {
    let mistake: Mistake
    let catalog: Catalog
    let choose: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @ViewState private var query = ""

    /// The same kind of part first, because look-alikes are the usual mistake.
    private var boards: [Board] {
        let rows = catalog.boards.filter { $0.id != mistake.reading.board.id && (query.isEmpty || $0.matches(query)) }
        return rows.filter { $0.kind == mistake.reading.board.kind } + rows.filter { $0.kind != mistake.reading.board.kind }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 14) {
                        Image(decorative: mistake.image, scale: 1).resizable().scaledToFill().frame(width: 84, height: 84).clipShape(RoundedRectangle(cornerRadius: 14))
                        Text("It said \(mistake.reading.board.name). Your answer and this photo stay on this iPhone, where they show how often the scanner is right.")
                            .font(.subheadline).foregroundStyle(Theme.muted).lineSpacing(2)
                    }
                    .padding(.bottom, 14)
                    row { choose(LabeledPhoto.other); dismiss() } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "questionmark").font(.title2.bold()).foregroundStyle(Theme.mint)
                                .frame(width: 88, height: 60).background(Theme.panel, in: RoundedRectangle(cornerRadius: 15))
                            VStack(alignment: .leading, spacing: 5) {
                                Text("Something else").font(.headline)
                                Text("It isn't in this list, or it isn't a part").font(.footnote).foregroundStyle(Theme.muted)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    ForEach(boards) { board in
                        row { choose(board.id); dismiss() } label: { BoardRow(board: board) }
                    }
                }
                .padding(.horizontal, 18).padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Theme.base.ignoresSafeArea())
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find the right part")
            .navigationTitle("What is it really?").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .tint(Theme.mint)
    }

    private func row<Content: View>(action: @escaping () -> Void, @ViewBuilder label: () -> Content) -> some View {
        VStack(spacing: 0) {
            Button(action: action) { label().padding(.vertical, 11).contentShape(Rectangle()) }.buttonStyle(.plain)
            Divider().overlay(Theme.edge)
        }
    }
}

/// How often the scanner was right on photos someone labeled, and a way to share them.
struct TestSetView: View {
    let catalog: Catalog
    @EnvironmentObject private var testSet: TestSet
    @ViewState private var file: URL?
    @ViewState private var confirming = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let accuracy = testSet.accuracy {
                    let sure = testSet.photos.filter(\.wasSure)
                    HStack(spacing: 12) {
                        stat(accuracy.formatted(.percent.precision(.fractionLength(0))), "right")
                        stat("\(testSet.photos.count)", testSet.photos.count == 1 ? "photo" : "photos")
                        stat("\(sure.filter { !$0.isRight }.count)", "wrong but “Identified”")
                    }
                    Text("People answer more often when a result is wrong, so the real share is probably higher. For a fair score, answer for every part you scan, right or wrong.")
                        .font(.footnote).foregroundStyle(Theme.muted).lineSpacing(2)
                    if let file {
                        ShareLink(item: file) { ActionLabel(title: "Share the photos", icon: "square.and.arrow.up") }
                        Text("The project's README explains how to measure a new model on the same photos.").font(.footnote).foregroundStyle(Theme.muted)
                    }
                    VStack(spacing: 0) {
                        ForEach(testSet.photos) { photo in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Image(systemName: photo.isRight ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(photo.isRight ? Theme.mint : .orange)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(name(photo.truth)).font(.headline)
                                    if !photo.isRight { Text("Taken for \(name(photo.guess))").font(.footnote).foregroundStyle(Theme.muted) }
                                }
                                Spacer(minLength: 0)
                                Button { withAnimation { testSet.delete(photo) } } label: { Image(systemName: "trash").foregroundStyle(Theme.muted).frame(width: 44, height: 36) }
                                    .accessibilityLabel("Delete this photo")
                            }
                            .padding(.vertical, 10)
                            Divider().overlay(Theme.edge)
                        }
                    }
                    Button("Delete all test photos", role: .destructive) { confirming = true }
                } else {
                    ContentUnavailableView("No test photos yet", systemImage: "checkmark.seal", description: Text("Scan a part and answer “Is this right?”. The photo is kept here with the right name."))
                        .padding(.top, 50)
                }
            }
            .padding(20)
        }
        .background(Theme.base.ignoresSafeArea())
        .navigationTitle("Test photos").navigationBarTitleDisplayMode(.inline)
        .task(id: testSet.photos.count) { file = testSet.photos.isEmpty ? nil : try? testSet.export() }
        .confirmationDialog("Delete all test photos?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Delete all", role: .destructive) { withAnimation { testSet.deleteAll() } }
        }
    }

    private func name(_ id: String) -> String { id == LabeledPhoto.other ? "Not in the catalog" : catalog[id]?.name ?? id }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.title.bold()).foregroundStyle(Theme.mint).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
        .padding(13).panel(radius: 16)
        .accessibilityElement(children: .combine)
    }
}
