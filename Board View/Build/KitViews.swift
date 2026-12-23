import SwiftUI

/// "I have this", which turns into a counter once the part is owned.
struct OwnControl: View {
    let board: Board
    @EnvironmentObject private var kit: Kit

    var body: some View {
        let count = kit.count(board.id)
        Group {
            if count == 0 {
                Button { change { kit.add(board.id) } } label: {
                    Label("I have this", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .foregroundStyle(Theme.mint)
                        .background(Theme.mint.opacity(0.1), in: Capsule())
                        .overlay { Capsule().strokeBorder(Theme.mint.opacity(0.4)) }
                }
                .accessibilityLabel("I have this. Add \(board.name) to My Parts")
            } else if Board.packs.contains(board.id) {
                // The number doesn't matter for things sold in packs.
                Button { change { kit.set(board.id, to: 0) } } label: {
                    Label("In My Parts", systemImage: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .foregroundStyle(Theme.ink)
                        .background(Theme.mint, in: Capsule())
                }
                .accessibilityLabel("\(board.name) is in My Parts")
                .accessibilityHint("Removes it")
            } else {
                HStack(spacing: 2) {
                    step("minus", "Remove one \(board.name)") { kit.remove(board.id) }
                    Text("\(count) in My Parts").font(.subheadline.weight(.semibold)).monospacedDigit()
                        .contentTransition(.numericText())
                    step("plus", "Add another \(board.name)") { kit.add(board.id) }
                }
                .foregroundStyle(Theme.ink)
                .background(Theme.mint, in: Capsule())
            }
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .light), trigger: count)
        .accessibilityIdentifier("own-\(board.id)")
    }

    private func step(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button { change(action) } label: {
            Image(systemName: icon).font(.subheadline.bold()).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    private func change(_ action: () -> Void) { withAnimation(.snappy(duration: 0.25), action) }
}

/// Artwork on a small piece of bench. Parts you don't have yet look like an empty outline.
struct PartTile: View {
    let board: Board?
    var icon = "shippingbox"
    var owned = true
    var width: CGFloat = 56
    var height: CGFloat = 48

    var body: some View {
        ZStack {
            Mat(fine: true)
            if let board { BoardArt(board: board).padding(width * 0.11) }
            else { Image(systemName: icon).font(.system(size: height * 0.38)).foregroundStyle(Theme.muted) }
        }
        .frame(width: width, height: height)
        .saturation(owned ? 1 : 0)
        .opacity(owned ? 1 : 0.42)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(owned ? Theme.edge : Color.orange.opacity(0.75), style: StrokeStyle(lineWidth: owned ? 1 : 1.4, dash: owned ? [] : [4, 3]))
        }
    }
}

/// Tap parts to put them on the workbench.
struct PartPicker: View {
    let catalog: Catalog
    @EnvironmentObject private var kit: Kit
    @Environment(\.dismiss) private var dismiss
    @ViewState private var query = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    Text("Tap a part to add it. Tap again if you have more than one.")
                        .font(.subheadline).foregroundStyle(Theme.muted)
                    let groups = catalog.kinds.compactMap { kind -> (String, [Board])? in
                        let boards = catalog.boards.filter { $0.kind == kind && (query.isEmpty || $0.matches(query)) }
                        return boards.isEmpty ? nil : (kind, boards)
                    }
                    if groups.isEmpty {
                        ContentUnavailableView.search(text: query).padding(.top, 30)
                    }
                    ForEach(groups, id: \.0) { kind, boards in
                        Text(kind == "Single-board computer" ? "Computers" : kind + "s").font(.title3.bold()).padding(.top, 8)
                            .accessibilityAddTraits(.isHeader)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 102), spacing: 12)], spacing: 12) {
                            ForEach(boards) { tile($0) }
                        }
                    }
                }
                .padding(.horizontal, 18).padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Theme.base.ignoresSafeArea())
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a part")
            .navigationTitle("Add parts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(Theme.mint)
    }

    private func tile(_ board: Board) -> some View {
        let count = kit.count(board.id)
        let isPack = Board.packs.contains(board.id)
        return Button { withAnimation(.snappy(duration: 0.22)) { isPack ? kit.set(board.id, to: count > 0 ? 0 : 1) : kit.add(board.id) } } label: {
            VStack(spacing: 8) {
                BoardArt(board: board).frame(height: 62).padding(.horizontal, 10)
                Text(board.name).font(.caption.weight(.medium)).multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true).minimumScaleFactor(0.85)
            }
            .padding(.vertical, 12).padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .background { Mat(fine: true).clipShape(RoundedRectangle(cornerRadius: 17)) }
            .overlay {
                RoundedRectangle(cornerRadius: 17).strokeBorder(count > 0 ? Theme.mint : Theme.edge, lineWidth: count > 0 ? 2 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if count > 0 {
                Group {
                    if isPack { Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(Theme.ink, Theme.mint) } else { CountBadge(count: count) }
                }
                .padding(6).allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topLeading) {
            if count > 0, !isPack {
                Button { withAnimation(.snappy(duration: 0.22)) { kit.remove(board.id) } } label: {
                    Image(systemName: "minus").font(.caption.bold()).foregroundStyle(.white)
                        .frame(width: 26, height: 26).background(.black.opacity(0.65), in: Circle())
                        .frame(width: 40, height: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove one \(board.name)")
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: count)
        .accessibilityLabel(isPack ? "\(board.name), \(count > 0 ? "owned" : "not owned")" : "\(board.name), \(count) owned")
        .accessibilityHint(isPack ? "Adds or removes it" : "Adds one to My Parts")
    }
}

struct CountBadge: View {
    let count: Int
    var body: some View {
        Text("×\(count)").font(.caption.bold()).monospacedDigit().contentTransition(.numericText())
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Theme.mint, in: Capsule())
    }
}
