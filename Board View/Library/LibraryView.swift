import SwiftUI

struct LibraryView: View {
    let catalog: Catalog
    let savedOnly: Bool
    let open: (Board) -> Void
    let browse: () -> Void
    @EnvironmentObject private var saved: Bookmarks
    @ViewState private var query = ""
    @ViewState private var filter: String?
    @ViewState private var sort = SortOrder.featured
    @FocusState private var isSearching: Bool

    private enum SortOrder: String, CaseIterable {
        case featured = "Featured"
        case alphabetical = "Name"
        case maker = "Manufacturer"
    }

    private var collection: [Board] {
        savedOnly ? saved.ids.compactMap { catalog[$0] } : catalog.boards
    }

    private var results: [Board] {
        let rows = collection.filter { board in
            (filter == nil || filter == board.kind) && (query.isEmpty || board.matches(query))
        }
        switch sort {
        case .featured: return rows
        case .alphabetical: return rows.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .maker:
            return rows.sorted { ($0.maker + $0.name).localizedStandardCompare($1.maker + $1.name) == .orderedAscending }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(savedOnly ? "Saved" : "Catalog")
                    .font(.largeTitle.bold()).tracking(-1)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if !collection.isEmpty {
                    Menu {
                        Picker("Sort by", selection: $sort) {
                            ForEach(SortOrder.allCases, id: \.self) { item in
                                Text(savedOnly && item == .featured ? "Recently saved" : item.rawValue).tag(item)
                            }
                        }
                    } label: { CircleIcon(symbol: "arrow.up.arrow.down") }
                    .accessibilityLabel("Sort components")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 18)

            if collection.isEmpty {
                emptyLibrary
            } else {
                searchBox.padding(.horizontal, 18)
                if !savedOnly { categories.padding(.top, 14) }
                let rows = results
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if !rows.isEmpty {
                            Text("\(rows.count) \(rows.count == 1 ? "component" : "components")")
                                .font(.subheadline.weight(.medium)).foregroundStyle(Theme.muted)
                                .padding(.top, 16).padding(.bottom, 3)
                            ForEach(rows) { board in
                                HStack(spacing: 4) {
                                    Button {
                                        isSearching = false
                                        open(board)
                                    } label: {
                                        BoardRow(board: board)
                                    }.buttonStyle(.plain)
                                    BookmarkButton(board: board)
                                }
                                .padding(.vertical, 12)
                                Divider().overlay(Theme.edge)
                            }
                        } else {
                            ContentUnavailableView {
                                Label("No matches", systemImage: "magnifyingglass")
                            } description: {
                                Text("Try a board name, processor or model number.")
                            } actions: {
                                Button("Clear search and filters") {
                                    query = ""
                                    filter = nil
                                    isSearching = false
                                }
                                .foregroundStyle(Theme.mint)
                            }
                            .padding(.top, 26)
                        }
                    }
                    .padding(.horizontal, 18)
                }
                .scrollDismissesKeyboard(.immediately)
                .scrollIndicators(.hidden)
                .id("\(filter ?? "")-\(query)-\(sort.rawValue)")
            }
        }
    }

    private var searchBox: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
            TextField("Find a board or component", text: $query)
                .focused($isSearching)
                .submitLabel(.search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("catalog-search")
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted) }
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 15)
        .frame(minHeight: 49)
        .panel(radius: 15)
    }

    private var categories: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("All", nil)
                ForEach(catalog.kinds, id: \.self) { kind in
                    chip(kind == "Single-board computer" ? "Computers" : kind + "s", kind)
                }
            }
            .padding(.horizontal, 18)
        }
    }

    private func chip(_ text: String, _ kind: String?) -> some View {
        let chosen = filter == kind
        return Button { filter = kind } label: {
            Text(text).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 15)
                .padding(.vertical, 10)
                .foregroundStyle(chosen ? Theme.ink : .white)
                .background(chosen ? Theme.mint : Theme.panel, in: Capsule())
                .overlay { Capsule().strokeBorder(Theme.edge) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private var emptyLibrary: some View {
        VStack(spacing: 17) {
            Spacer()
            ZStack {
                Mat(fine: true).clipShape(Circle())
                Image(systemName: savedOnly ? "bookmark" : "folder.badge.questionmark")
                    .font(.system(size: 46, weight: .regular)).foregroundStyle(Theme.mint)
            }.frame(width: 114, height: 114)
            Text(savedOnly ? "No saved components" : "Catalog unavailable")
                .font(.title2.bold())
            Text(savedOnly ? "Tap the bookmark on a component to keep it here for quick access." : "The bundled catalog couldn’t be loaded.")
                .foregroundStyle(Theme.muted)
                .lineSpacing(3)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
            if savedOnly {
                Button(action: browse) { ActionLabel(title: "Browse catalog", icon: "arrow.right") }
                    .frame(maxWidth: 235)
                    .padding(.top, 8)
            }
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
    }
}

struct BoardRow: View {
    let board: Board
    @EnvironmentObject private var kit: Kit
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Mat(fine: true)
                BoardArt(board: board)
                    .padding(10).rotationEffect(.degrees(-9))
            }
            .frame(width: 88, height: 74)
            .clipShape(RoundedRectangle(cornerRadius: 15))
            .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(Theme.edge) }
            VStack(alignment: .leading, spacing: 6) {
                Text(board.name).font(.headline).foregroundStyle(.white)
                Text(board.kind).font(.footnote).foregroundStyle(Theme.muted)
                if kit.count(board.id) > 0 {
                    Label(Board.packs.contains(board.id) ? "In My Parts" : "\(kit.count(board.id)) in My Parts", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(Theme.mint)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
