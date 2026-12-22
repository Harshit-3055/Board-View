import SwiftUI

/// The same wire has the same color on the map and in the list.
enum WireStyle {
    private static let signals: [Color] = [
        Color(red: 1.0, green: 0.80, blue: 0.30), Color(red: 0.35, green: 0.72, blue: 1.0), Color(red: 0.42, green: 0.93, blue: 0.62),
        Color(red: 0.78, green: 0.57, blue: 1.0), Color(red: 1.0, green: 0.60, blue: 0.32), Color(red: 1.0, green: 0.56, blue: 0.76),
        Color(red: 0.42, green: 0.90, blue: 0.92)
    ]
    static let power = Color(red: 1.0, green: 0.37, blue: 0.35)
    static let ground = Color(white: 0.62)

    static func role(_ wire: Project.Wire) -> PinRole {
        let ends = [Board.role(ofPin: wire.pin), Board.role(ofPin: wire.toPin)]
        return ends.contains(.ground) ? .ground : ends.contains(.power) ? .power : .signal
    }

    static func color(_ index: Int, in project: Project) -> Color {
        switch role(project.wires[index]) {
        case .power: return power
        case .ground: return ground
        case .signal: return signals[project.wires[..<index].filter { role($0) == .signal }.count % signals.count]
        }
    }
}

/// A picture of the whole circuit with the controller in the middle. Tap a part to see only its wires.
struct WiringMap: View {
    let project: Project
    let catalog: Catalog
    @Binding var focus: String?

    /// Parts on each side of the controller. Parts wired to each other stay together,
    /// so no wire has to pass behind the controller and look connected to it.
    private var columns: [[Project.Part]] {
        let links = project.wires.filter { $0.part != project.controller && $0.to != project.controller }
        var left = project.parts.filter { part in
            part.ref != project.controller && project.wires.contains { $0.part == part.ref || $0.to == part.ref }
        }
        var groups = [[Project.Part]]()
        while let first = left.first {
            var refs: Set = [first.ref]
            while true {
                let more = links.filter { refs.contains($0.part) || refs.contains($0.to) }.flatMap { [$0.part, $0.to] }
                if refs.isSuperset(of: more) { break }
                refs.formUnion(more)
            }
            var group = left.filter { refs.contains($0.ref) }
            left.removeAll { refs.contains($0.ref) }
            // Put the busiest part second, between the parts that connect to it.
            func partners(_ part: Project.Part) -> Int { links.filter { $0.part == part.ref || $0.to == part.ref }.count }
            if group.count > 2, let hub = group.indices.max(by: { partners(group[$0]) < partners(group[$1]) }) {
                group.insert(group.remove(at: hub), at: 1)
            }
            groups.append(group)
        }
        var sides = [[Project.Part]](repeating: [], count: 2)
        for group in groups.enumerated().sorted(by: { ($1.element.count, $0.offset) < ($0.element.count, $1.offset) }).map(\.element) {
            sides[sides[0].count <= sides[1].count ? 0 : 1] += group
        }
        return sides
    }
    private var around: [Project.Part] { columns.flatMap { $0 } }
    private var rows: Int { max(1, columns.map(\.count).max() ?? 1) }
    private let rowHeight: CGFloat = 98
    private var height: CGFloat { max(212, CGFloat(rows) * rowHeight + 26) }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let spots = positions(width)
            ZStack {
                Mat(fine: true)
                Canvas { context, _ in draw(&context, spots, width) }
                ForEach(around, id: \.ref) { part in
                    if let spot = spots[part.ref] {
                        Button { withAnimation(.easeOut(duration: 0.2)) { focus = focus == part.ref ? nil : part.ref } } label: {
                            node(part, tile: 74, 56)
                        }
                        .buttonStyle(.plain)
                        .opacity(focus == nil || focus == part.ref ? 1 : 0.45)
                        .accessibilityLabel(part.name)
                        .accessibilityHint("Shows only this part's wires")
                        .accessibilityAddTraits(focus == part.ref ? .isSelected : [])
                        .position(spot)
                    }
                }
                if let controller = project.controllerPart, let spot = spots[controller.ref] {
                    node(controller, tile: 104, 80).position(spot)
                }
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(Theme.edge) }
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { focus = nil } }
    }

    private func node(_ part: Project.Part, tile width: CGFloat, _ height: CGFloat) -> some View {
        VStack(spacing: 4) {
            PartTile(board: part.board.flatMap { catalog[$0] }, icon: Self.icon(part.name), width: width, height: height)
                .overlay {
                    if focus == part.ref { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.mint, lineWidth: 2) }
                }
            Text(part.name).font(.system(size: 10.5, weight: .semibold)).lineLimit(2).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 9))
                .frame(maxWidth: width + 30)
        }
        .contentShape(Rectangle())
    }

    private func positions(_ width: CGFloat) -> [String: CGPoint] {
        var spots = [project.controller: CGPoint(x: width / 2, y: height / 2 + 8)]
        for (side, parts) in columns.enumerated() {
            let top = (height - CGFloat(parts.count) * rowHeight) / 2
            for (row, part) in parts.enumerated() {
                spots[part.ref] = CGPoint(x: side == 0 ? 53 : width - 53, y: top + rowHeight * (CGFloat(row) + 0.5))
            }
        }
        return spots
    }

    private func draw(_ context: inout GraphicsContext, _ spots: [String: CGPoint], _ width: CGFloat) {
        let total = CGFloat(max(1, project.wires.count - 1))
        for (index, wire) in project.wires.enumerated() {
            guard let a = spots[wire.part], let b = spots[wire.to] else { continue }
            let siblings = project.wires.indices.filter { project.wires[$0].part == wire.part && project.wires[$0].to == wire.to }
            let place = CGFloat(siblings.firstIndex(of: index) ?? 0) - CGFloat(siblings.count - 1) / 2
            let isLit = focus == nil || focus == wire.part || focus == wire.to
            let color = WireStyle.color(index, in: project)
            var path = Path()
            let start: CGPoint, end: CGPoint
            if abs(a.x - b.x) < 20 {
                // Two parts in the same column: bow toward the middle.
                let side: CGFloat = a.x < width / 2 ? 1 : -1
                start = CGPoint(x: a.x + side * 38, y: a.y + place * 5)
                end = CGPoint(x: b.x + side * 38, y: b.y + place * 5)
                // Wires that skip a row bow further out.
                let bow = side * (abs(a.y - b.y) > rowHeight * 1.5 ? 42 : 24) + place * 5
                path.move(to: start)
                path.addCurve(to: end, control1: CGPoint(x: start.x + bow, y: start.y), control2: CGPoint(x: end.x + bow, y: end.y))
            } else {
                let direction: CGFloat = a.x < b.x ? 1 : -1
                let isBoard = wire.to == project.controller
                // Spread the wires along the controller's edge so they can be told apart.
                let spread = isBoard ? (CGFloat(index) / total - 0.5) * 64 : place * 5
                start = CGPoint(x: a.x + direction * 38, y: a.y - 8 + place * 6)
                end = CGPoint(x: b.x - direction * (isBoard ? 53 : 38), y: b.y - 9 + spread)
                let bend = abs(end.x - start.x) * 0.55
                path.move(to: start)
                path.addCurve(to: end, control1: CGPoint(x: start.x + direction * bend, y: start.y),
                              control2: CGPoint(x: end.x - direction * bend, y: end.y))
            }
            context.opacity = isLit ? 1 : 0.13
            context.stroke(path, with: .color(.black.opacity(0.55)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
            for point in [start, end] {
                context.fill(Path(ellipseIn: CGRect(x: point.x - 3.2, y: point.y - 3.2, width: 6.4, height: 6.4)), with: .color(color))
            }
        }
        context.opacity = 1
    }

    /// A symbol for parts that aren't in the catalog.
    static func icon(_ name: String) -> String {
        let name = name.lowercased()
        let icons = [("led", "lightbulb"), ("resistor", "alternatingcurrent"), ("battery", "battery.75percent"), ("power", "powerplug"),
                     ("motor", "gearshape.2"), ("fan", "fan"), ("pump", "drop"), ("wire", "cable.connector"), ("breadboard", "rectangle.grid.3x2"),
                     ("button", "button.programmable"), ("frame", "car"), ("wheel", "car"), ("box", "shippingbox"), ("speaker", "speaker.wave.2")]
        return icons.first { name.contains($0.0) }?.1 ?? "shippingbox"
    }
}

/// Moving signals along wires while the AI is working.
struct WorkingCard: View {
    let text: String
    let cancel: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
                Canvas { context, size in
                    let time = timeline.date.timeIntervalSinceReferenceDate
                    let colors = [WireStyle.power, Color(red: 1, green: 0.8, blue: 0.3), Theme.mint, Color(red: 0.35, green: 0.72, blue: 1)]
                    for (index, color) in colors.enumerated() {
                        let y = size.height * (CGFloat(index) + 0.5) / CGFloat(colors.count)
                        let bend = size.height * 0.5
                        var path = Path()
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addCurve(to: CGPoint(x: size.width, y: size.height - y),
                                      control1: CGPoint(x: size.width * 0.4, y: y + bend * (index % 2 == 0 ? 0.6 : -0.6)),
                                      control2: CGPoint(x: size.width * 0.6, y: size.height - y - bend * (index % 2 == 0 ? 0.6 : -0.6)))
                        context.stroke(path, with: .color(color.opacity(0.3)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        let head = reduceMotion ? 0.6 : (time * 0.55 + Double(index) * 0.27).truncatingRemainder(dividingBy: 1.25)
                        context.stroke(path.trimmedPath(from: max(0, head - 0.25), to: min(1, head)), with: .color(color),
                                       style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
                    }
                }
            }
            .frame(height: 62)
            .accessibilityHidden(true)
            HStack {
                Text(text + "…").font(.headline).contentTransition(.opacity)
                Spacer()
                Button("Cancel", action: cancel).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.muted)
                    .frame(minHeight: 44).buttonStyle(.plain)
            }
        }
        .padding(18)
        .panel()
        .accessibilityElement(children: .contain)
    }
}
