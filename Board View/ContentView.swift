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

struct ContentView: View {
    private let catalog: Catalog
    @StateObject private var scanner: Scanner
    @StateObject private var saved = Bookmarks()
    @StateObject private var kit = Kit()
    @StateObject private var workshop: Workshop
    @ViewState private var tab = SectionTab.scan
    @ViewState private var selected: Board?
    @ViewState private var guide = false
    @ViewState private var picking = false
    @Environment(\.scenePhase) private var phase

    init(catalog: Catalog = .bundled()) {
        self.catalog = catalog
        _scanner = StateObject(wrappedValue: Scanner(catalog: catalog))
        _workshop = StateObject(wrappedValue: Workshop(catalog: catalog))
    }

    private var scanActive: Bool {
        phase == .active && tab == .scan && selected == nil && !guide && !picking
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch tab {
                case .scan:
                    ScanView(scanner: scanner, picking: $picking, catalog: catalog, open: { selected = $0 },
                             showGuide: { guide = true }, browse: { tab = .catalog })
                case .build:
                    BuildView(catalog: catalog, open: { selected = $0 }, scan: { tab = .scan })
                case .catalog, .saved:
                    LibraryView(catalog: catalog, savedOnly: tab == .saved,
                                open: { selected = $0 }, browse: { tab = .catalog })
                        .id(tab)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            tabBar
        }
        .background(Theme.base.ignoresSafeArea())
        .foregroundStyle(.white)
        .onChange(of: scanActive, initial: true) { _, value in scanner.setActive(value) }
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
        .environmentObject(workshop)
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(SectionTab.allCases, id: \.self) { item in
                let active = item == tab
                Button { tab = item } label: {
                    VStack(spacing: 5) {
                        Image(systemName: item.symbol)
                            .symbolVariant(active && item != .scan ? .fill : .none)
                            .font(.system(size: 21, weight: active ? .semibold : .medium))
                            .frame(height: 24)
                        Text(item.rawValue).font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(active ? Theme.mint : Theme.muted)
                    .padding(.top, 11).padding(.bottom, 6)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityIdentifier("tab-\(item.rawValue)")
            }
        }
        .padding(.horizontal, 18)
        .overlay(alignment: .top) { Rectangle().fill(Theme.edge).frame(height: 1) }
        .background(Theme.base)
    }
}
