import SwiftUI

/// Something to label with pin names: a frozen picture and the board found in it.
struct PinnedBoard: Identifiable {
    let id = UUID()
    let image: CGImage
    let board: Board
    /// Where the board is, or nil when only its printed name was found.
    let box: CGRect?

    init(image: CGImage, board: Board, reading: Reading) {
        self.image = image
        self.board = board
        box = reading.isLettering ? nil : reading.box
    }
}

/// The frozen picture with a name beside every pin.
struct PinView: View {
    let subject: PinnedBoard
    let layout: PinLayout
    @Environment(\.dismiss) private var dismiss
    @ViewState private var pose: BoardPose?
    @ViewState private var isCertain = true
    @ViewState private var isAdjusting = false
    @ViewState private var selected: Int?
    @ViewState private var filter = "All"
    @ViewState private var zoom: CGFloat = 1
    @ViewState private var startZoom: CGFloat = 1
    @ViewState private var offset = CGSize.zero
    @ViewState private var startOffset = CGSize.zero
    @ViewState private var full = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Picker("Highlight pins", selection: $filter) {
                    ForEach(["All", "Power", "Ground", "Signals"], id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.segmented).padding(.horizontal, 16)
                picture
                info.padding(.horizontal, 16)
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    button("Flip", "arrow.triangle.2.circlepath") { withAnimation { pose?.turn(); pose?.turn() }; isCertain = true }
                    button(isAdjusting ? "Done" : "Fit corners", isAdjusting ? "checkmark" : "crop") {
                        withAnimation { isAdjusting.toggle(); selected = nil; if isAdjusting { recenter() } else { isCertain = true } }
                    }
                    button("Full pinout", "list.bullet.rectangle") { full = true }
                }
                .disabled(pose == nil)
                .padding(.horizontal, 16)
                Text("Positions fit the \(layout.version). Other versions can differ, so compare each name with the print on your board.")
                    .font(.footnote).foregroundStyle(Theme.muted).padding(.horizontal, 18).padding(.bottom, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 8)
            .background(Theme.base.ignoresSafeArea())
            .navigationTitle("Pin names").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(Theme.mint)
        .sheet(isPresented: $full) { PinList(board: subject.board, layout: layout) }
        .task {
            let layout = layout, image = subject.image, box = subject.box
            let found = await Task.detached(priority: .userInitiated) { PoseFinder.find(layout, in: image, box: box) }.value
            withAnimation { pose = found.pose; isCertain = found.isCertain }
        }
    }

    // MARK: Picture

    private var picture: some View {
        GeometryReader { geo in
            let side = geo.size.width
            ZStack {
                Image(decorative: subject.image, scale: 1).resizable().scaledToFit()
                    .overlay(Color.black.opacity(pose == nil ? 0 : 0.28))
                if let pose {
                    Canvas { context, _ in draw(&context, pose, side) }
                    if isAdjusting { handles(side) }
                } else {
                    ProgressView().controlSize(.large)
                }
            }
            .frame(width: side, height: side)
            .scaleEffect(zoom)
            .offset(offset)
            .frame(width: side, height: side)
            .clipped()
            .contentShape(Rectangle())
            .gesture(isAdjusting ? nil : pinch(side).simultaneously(with: pan(side)))
            .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                guard !isAdjusting else { return }
                let middle = side / 2
                pick(CGPoint(x: (tap.location.x - middle - offset.width) / zoom + middle, y: (tap.location.y - middle - offset.height) / zoom + middle), side)
            })
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel("Picture of the \(subject.board.name) with pin names")
        .accessibilityHint("Use Full pinout to go through the pins as a list")
    }

    private func matches(_ pin: PinLayout.Pin) -> Bool {
        filter == "All" || filter == (pin.kind == .power ? "Power" : pin.kind == .ground ? "Ground" : "Signals")
    }

    private func draw(_ context: inout GraphicsContext, _ pose: BoardPose, _ side: CGFloat) {
        func place(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let point = pose.point(x, y)
            return CGPoint(x: point.x * side, y: point.y * side)
        }
        if isAdjusting {
            var edge = Path()
            edge.addLines(pose.corners.map { CGPoint(x: $0.x * side, y: $0.y * side) })
            edge.closeSubpath()
            context.stroke(edge, with: .color(Theme.mint), style: StrokeStyle(lineWidth: 1.5 / zoom, dash: [6, 4]))
        }
        // Text stays readable when the picture is enlarged, without covering its neighbors.
        let size = min(11, max(5, spacing(pose) * side * 0.72))
        for (index, pin) in layout.pins.enumerated() {
            let spot = place(pin.x, pin.y), isPicked = index == selected
            let color: Color = pin.kind == .power ? Color(red: 1, green: 0.42, blue: 0.38) : pin.kind == .ground ? Color(white: 0.8) : Theme.mint
            context.opacity = isPicked ? 1 : !matches(pin) ? 0.15 : selected == nil ? 1 : 0.45
            let radius = isPicked ? size * 0.55 : size * 0.3
            context.fill(Path(ellipseIn: CGRect(x: spot.x - radius, y: spot.y - radius, width: radius * 2, height: radius * 2)), with: .color(color))
            // Write each name toward the free side of its row, turned with the board.
            let next = switch pin.label {
            case .above: place(pin.x, pin.y - 0.01)
            case .below: place(pin.x, pin.y + 0.01)
            case .left: place(pin.x - 0.01, pin.y)
            case .right: place(pin.x + 0.01, pin.y)
            }
            var angle = atan2(next.y - spot.y, next.x - spot.x)
            let isBackward = abs(angle) > .pi / 2 + 0.01
            if isBackward { angle += .pi }
            let text = context.resolve(Text(pin.name).font(.system(size: isPicked ? size * 1.5 : size, weight: .bold, design: .monospaced)).foregroundStyle(isPicked ? Theme.ink : color))
            let box = text.measure(in: CGSize(width: 200, height: 40))
            var local = context
            local.translateBy(x: spot.x, y: spot.y)
            local.rotate(by: .radians(angle))
            let start = isBackward ? -box.width - radius - 3 : radius + 3
            let plate = CGRect(x: start - 2, y: -box.height / 2, width: box.width + 4, height: box.height)
            local.fill(Path(roundedRect: plate, cornerRadius: 2.5), with: .color(isPicked ? Theme.mint : .black.opacity(0.72)))
            local.draw(text, at: CGPoint(x: start, y: 0), anchor: .leading)
        }
    }

    /// Distance between neighboring pins, as a share of the picture.
    private func spacing(_ pose: BoardPose) -> CGFloat {
        let a = pose.point(0, 0), b = pose.point(1, 0)
        return hypot(b.x - a.x, b.y - a.y) * 2.54 / layout.size.width
    }

    private func pick(_ point: CGPoint, _ side: CGFloat) {
        guard let pose else { return }
        let near = layout.pins.indices.filter { matches(layout.pins[$0]) }.map { index in
            let spot = pose.point(layout.pins[index].x, layout.pins[index].y)
            return (index, hypot(spot.x * side - point.x, spot.y * side - point.y))
        }.min { $0.1 < $1.1 }
        withAnimation(.easeOut(duration: 0.15)) { selected = near.flatMap { $0.1 < 30 / zoom ? $0.0 : nil } }
    }

    private func handles(_ side: CGFloat) -> some View {
        ForEach(0..<4, id: \.self) { index in
            Circle().fill(Theme.mint.opacity(0.35)).overlay { Circle().strokeBorder(.white, lineWidth: 2) }
                .overlay { if index == 0 { Text("1").font(.caption.bold()) } }
                .frame(width: 34, height: 34)
                .frame(width: 60, height: 60).contentShape(Circle())
                .position(x: (pose?.corners[index].x ?? 0) * side, y: (pose?.corners[index].y ?? 0) * side)
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("picture")).onChanged { drag in
                    pose?.corners[index] = CGPoint(x: min(max(drag.location.x / side, 0), 1), y: min(max(drag.location.y / side, 0), 1))
                })
        }
        .frame(width: side, height: side)
        .coordinateSpace(.named("picture"))
    }

    private func pinch(_ side: CGFloat) -> some Gesture {
        MagnifyGesture().onChanged { value in
            zoom = min(max(startZoom * value.magnification, 1), 6)
            offset = limited(offset, side)
        }.onEnded { _ in startZoom = zoom; startOffset = offset }
    }

    private func pan(_ side: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8).onChanged { drag in
            offset = limited(CGSize(width: startOffset.width + drag.translation.width, height: startOffset.height + drag.translation.height), side)
        }.onEnded { _ in startOffset = offset }
    }

    private func limited(_ value: CGSize, _ side: CGFloat) -> CGSize {
        let room = side * (zoom - 1) / 2
        return CGSize(width: min(max(value.width, -room), room), height: min(max(value.height, -room), room))
    }

    private func recenter() { zoom = 1; startZoom = 1; offset = .zero; startOffset = .zero }

    // MARK: Details

    private var info: some View {
        VStack(alignment: .leading, spacing: 6) {
            if isAdjusting {
                Text("Drag the corners to the board's edges").font(.headline)
                Text("Leave out connectors that stick out. Corner 1 is the top left when the board's name reads upright.").font(.subheadline).foregroundStyle(Theme.muted)
            } else if let selected {
                Text(layout.pins[selected].name).font(.system(.title2, design: .monospaced).bold()).foregroundStyle(Theme.mint)
                Text(PinRoles.describe(layout.pins[selected].name, on: subject.board.id)).font(.subheadline).lineSpacing(2)
            } else if pose == nil {
                Text("Finding the pins").font(.headline)
                Text("Looking for the board's edges and the words printed on it.").font(.subheadline).foregroundStyle(Theme.muted)
            } else if isCertain {
                Text("Tap a pin to see what it does").font(.headline)
                Text("Pinch to zoom in.").font(.subheadline).foregroundStyle(Theme.muted)
            } else {
                Label("Check that the names line up", systemImage: "exclamationmark.triangle.fill").font(.headline).foregroundStyle(.orange)
                Text("The app isn't sure how the board lies. Tap Flip if it's upside down, or Fit corners if the names are off. A picture from straight above works best.").font(.subheadline)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
        .padding(15).panel(radius: 18)
    }

    private func button(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(Color.white.opacity(0.07), in: Capsule()).overlay { Capsule().strokeBorder(Theme.edge) }
        }
        .buttonStyle(.plain)
    }
}

/// The same pins as a list, for reading or for VoiceOver.
private struct PinList: View {
    let board: Board
    let layout: PinLayout
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(Array(layout.pins.enumerated()), id: \.offset) { _, pin in
                VStack(alignment: .leading, spacing: 4) {
                    Text(pin.name).font(.system(.headline, design: .monospaced)).foregroundStyle(pin.kind == .power ? .orange : pin.kind == .ground ? .white : Theme.mint)
                    Text(PinRoles.describe(pin.name, on: board.id)).font(.subheadline).foregroundStyle(Theme.muted)
                }
                .listRowBackground(Theme.panel)
                .accessibilityElement(children: .combine)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.base)
            .navigationTitle(layout.version).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(Theme.mint)
    }
}
