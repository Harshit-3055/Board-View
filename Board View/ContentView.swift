import Combine
import SwiftUI

// Use the SwiftUI property wrapper directly so iOS 17 builds also work without a macro host.
typealias ViewState<Value> = SwiftUI.State<Value>

private enum SectionTab: String, CaseIterable {
    case scan = "Scan"
    case build = "Build"
    case catalog = "Catalog"
    case saved = "Saved"

    var symbol: String {
        switch self {
        case .scan: "viewfinder"
        case .build: "hammer"
        case .catalog: "square.grid.2x2"
        case .saved: "bookmark"
        }
    }
}

/// Keeps the scanner for the life of the app without redrawing every tab each time it reads a frame.
@MainActor
private final class ScannerHolder: ObservableObject {
    let scanner: Scanner
    init(catalog: Catalog) { scanner = Scanner(catalog: catalog) }
}

struct ContentView: View {
    private let catalog: Catalog
    @StateObject private var holder: ScannerHolder
    @StateObject private var saved = Bookmarks()
    @StateObject private var kit = Kit()
    @StateObject private var history = History()
    @StateObject private var testSet = TestSet()
    @StateObject private var workshop: Workshop
    @ViewState private var tab = SectionTab.scan
    /// Tabs stay loaded once they've been opened, so searches, ideas and scroll positions aren't lost.
    @ViewState private var opened: Set<SectionTab> = [.scan]
    @ViewState private var selected: Board?
    @ViewState private var guide = false
    @ViewState private var picking = false
    @Environment(\.scenePhase) private var phase

    init(catalog: Catalog = .bundled()) {
        self.catalog = catalog
        _holder = StateObject(wrappedValue: ScannerHolder(catalog: catalog))
        _workshop = StateObject(wrappedValue: Workshop(catalog: catalog))
    }

    private var scanner: Scanner { holder.scanner }

    private var scanActive: Bool {
        phase == .active && tab == .scan && selected == nil && !guide && !picking
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                ForEach(SectionTab.allCases, id: \.self) { item in
                    if opened.contains(item) {
                        content(item)
                            .opacity(item == tab ? 1 : 0)
                            .allowsHitTesting(item == tab)
                            .accessibilityHidden(item != tab)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            tabBar
        }
        .background(Theme.base.ignoresSafeArea())
        .foregroundStyle(.white)
        .onChange(of: scanActive, initial: true) { _, value in scanner.setActive(value) }
        .onChange(of: workshop.draft) { _, draft in
            guard draft != nil else { return }
            selected = nil
            show(.build)
        }
        .sheet(item: $selected) { board in
            BoardDetails(board: board, catalog: catalog)
        }
        .sheet(isPresented: $guide) {
            ScanGuide(usesText: scanner.usesText, hasCamera: scanner.hasCamera, catalog: catalog) {
                scanner.select(.sample(0))
                guide = false
            } analyzeExample: {
                scanner.select(.photo)
                guide = false
                Task {
                    let url = Bundle.main.url(forResource: "UnoSample", withExtension: "png")
                    let data = url.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }
                    await scanner.loadPhoto(data)
                }
            }
        }
        .environmentObject(saved)
        .environmentObject(kit)
        .environmentObject(history)
        .environmentObject(testSet)
        .environmentObject(workshop)
    }

    @ViewBuilder private func content(_ item: SectionTab) -> some View {
        switch item {
        case .scan:
            ScanView(scanner: scanner, picking: $picking, catalog: catalog, open: { selected = $0 },
                     showGuide: { guide = true }, browse: { show(.catalog) })
        case .build:
            BuildView(catalog: catalog, isShown: tab == .build && selected == nil, open: { selected = $0 }, scan: { show(.scan) })
        case .catalog, .saved:
            LibraryView(catalog: catalog, savedOnly: item == .saved, open: { selected = $0 }, browse: { show(.catalog) })
        }
    }

    private func show(_ item: SectionTab) {
        // A hidden tab would otherwise keep the keyboard open.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        opened.insert(item)
        tab = item
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(SectionTab.allCases, id: \.self) { item in
                let active = item == tab
                let hasNews = item == .build && !active && workshop.unopened != nil
                Button { show(item) } label: {
                    VStack(spacing: 5) {
                        Image(systemName: item.symbol)
                            .symbolVariant(active && item != .scan ? .fill : .none)
                            .font(.system(size: 21, weight: active ? .semibold : .medium))
                            .frame(height: 24)
                            .overlay(alignment: .topTrailing) {
                                if hasNews { Circle().fill(Theme.mint).frame(width: 9, height: 9).offset(x: 7, y: -2) }
                            }
                        Text(item.rawValue).font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(active ? Theme.mint : Theme.muted)
                    .padding(.top, 11).padding(.bottom, 6)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityValue(hasNews ? "New project ready" : "")
                .accessibilityIdentifier("tab-\(item.rawValue)")
            }
        }
        .padding(.horizontal, 18)
        .overlay(alignment: .top) { Rectangle().fill(Theme.edge).frame(height: 1) }
        .background(Theme.base)
    }
}
