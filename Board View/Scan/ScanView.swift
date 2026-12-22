import SwiftUI
import PhotosUI

struct ScanView: View {
    @ObservedObject var scanner: Scanner
    @Binding var picking: Bool
    let catalog: Catalog
    let open: (Board) -> Void
    let showGuide: () -> Void
    let browse: () -> Void
    @ViewState private var pickerItem: PhotosPickerItem?
    @ViewState private var loading = false
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var samples: [Board] {
        ["arduino-uno", "esp32", "rpi-4-b"].compactMap { catalog[$0] }
    }

    private var sampleIndex: Int? {
        if case .sample(let index) = scanner.source, samples.indices.contains(index) { return index }
        return nil
    }

    private var match: Reading? {
        if case .ready(.match(let match)) = scanner.state { return match }
        return nil
    }

    private var currentBoard: Board? {
        if let sampleIndex { return samples[sampleIndex] }
        return match?.board
    }

    var body: some View {
        GeometryReader { proxy in
            let width = min(450, proxy.size.width - 36)
            let side = min(width, max(265, proxy.size.height - 354))
            ScrollView {
                VStack(spacing: 0) {
                    header
                        .padding(.top, 8)
                    Spacer(minLength: 16)
                    viewfinder
                        .frame(width: side, height: side)
                    controls
                        .frame(minHeight: 66)
                        .padding(.vertical, 4)
                    if let board = currentBoard {
                        resultCard(board)
                    } else {
                        guidance
                    }
                    Spacer(minLength: 18)
                }
                .frame(width: width)
                .frame(maxWidth: .infinity)
                .frame(minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
        .photosPicker(isPresented: $picking, selection: $pickerItem, matching: .images)
        .task(id: pickerItem) {
            guard let pickerItem else { return }
            loading = true
            let data = try? await pickerItem.loadTransferable(type: Data.self)
            guard !Task.isCancelled else { loading = false; return }
            await scanner.loadPhoto(data)
            loading = false
            self.pickerItem = nil
        }
        .sensoryFeedback(.success, trigger: match != nil) { _, now in now && !scanner.paused }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Wordmark()
            Spacer(minLength: 4)
            Button { picking = true } label: {
                CircleIcon(symbol: "photo.on.rectangle")
            }
            .accessibilityLabel("Scan a photo")
            .disabled(loading)
            Button(action: showGuide) { CircleIcon(symbol: "questionmark") }
                .accessibilityLabel("Scan guide")
        }
        .buttonStyle(.plain)
    }

    private var viewfinder: some View {
        GeometryReader { geo in
            let side = geo.size.width
            ZStack {
                Mat()
                if let index = sampleIndex {
                    BoardArt(board: samples[index], showcase: true)
                        .frame(width: side * (index == 0 ? 0.87 : 0.73), height: side * 0.77)
                        .rotationEffect(.degrees(index == 0 ? 0 : -11))
                        .offset(y: side * 0.026)
                        .id(index)
                        .transition(.opacity)
                    TargetOverlay(box: CGRect(x: 0.08, y: 0.155, width: 0.84, height: 0.737), locked: true)
                } else {
                    input
                    if let match {
                        TargetOverlay(box: match.box, locked: true)
                    } else if case .ready = scanner.state, scanner.source == .camera {
                        TargetOverlay(box: CGRect(x: 0.12, y: 0.19, width: 0.76, height: 0.68), locked: false)
                    }
                }
                if loading {
                    Color.black.opacity(0.6)
                    ProgressView()
                }
            }
            .frame(width: side, height: side)
            .overlay(alignment: .topLeading) {
                if !loading { badge.padding(13) }
            }
            .overlay(alignment: .topTrailing) {
                if scanner.canLight {
                    Button { scanner.toggleTorch() } label: {
                        CircleIcon(symbol: scanner.torch ? "bolt.fill" : "bolt.slash", highlighted: scanner.torch)
                            .background(.black.opacity(0.6), in: Circle())
                    }
                    .padding(10)
                    .accessibilityLabel(scanner.torch ? "Turn off light" : "Turn on light")
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 28))
            .overlay { RoundedRectangle(cornerRadius: 28).strokeBorder(.white.opacity(0.14)) }
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { drag in
                if sampleIndex != nil, abs(drag.translation.width) > abs(drag.translation.height) {
                    step(drag.translation.width > 0 ? -1 : 1)
                }
            })
        }
    }

    @ViewBuilder private var input: some View {
        if let still = scanner.still {
            Image(decorative: still, scale: 1).resizable().scaledToFill()
        } else {
            switch scanner.state {
            case .denied:
                placeholder("camera.fill", "Camera access is off")
            case .failure:
                placeholder("exclamationmark.triangle", "Scan unavailable")
            case .waiting: ProgressView().controlSize(.large)
            case .ready:
                if scanner.source == .camera { CameraPreview(session: scanner.session) }
            }
        }
    }

    private func placeholder(_ icon: String, _ title: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: icon).font(.system(size: 40, weight: .regular)).foregroundStyle(Theme.mint)
            Text(title).font(.headline)
        }
    }

    private var status: String {
        if sampleIndex != nil { return "Sample scan" }
        if scanner.paused { return "Paused" }
        if scanner.source == .photo { return "Photo" }
        switch scanner.state {
        case .ready(.match): return scanner.usesText ? "Text match" : "Identified"
        case .ready(.confirming): return "Hold steady"
        case .ready: return scanner.usesText ? "Reading labels" : "Live scan"
        case .waiting: return "Starting"
        default: return ""
        }
    }

    @ViewBuilder private var badge: some View {
        if !status.isEmpty {
            HStack(spacing: 7) {
                Circle().fill(scanner.paused ? Color.orange : Theme.mint).frame(width: 7, height: 7)
                Text(status)
                if let match, !scanner.usesText {
                    Text(match.score.formatted(.percent.precision(.fractionLength(0))))
                        .foregroundStyle(Theme.mint).monospacedDigit()
                }
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.black.opacity(0.73), in: Capsule())
            .overlay { Capsule().strokeBorder(Theme.edge) }
        }
    }

    private func step(_ direction: Int) {
        guard let index = sampleIndex else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            scanner.select(.sample((index + direction + samples.count) % samples.count))
        }
    }

    @ViewBuilder private var controls: some View {
        HStack(spacing: 14) {
            if let index = sampleIndex {
                Button { step(-1) } label: { CircleIcon(symbol: "chevron.left", size: 44) }
                    .accessibilityLabel("Previous sample")
                HStack(spacing: 7) {
                    ForEach(samples.indices, id: \.self) { i in
                        Capsule().fill(i == index ? Theme.mint : Color.white.opacity(0.27))
                            .frame(width: i == index ? 19 : 6, height: 6)
                    }
                }
                .frame(width: 62)
                .accessibilityElement()
                .accessibilityLabel("Sample \(index + 1) of \(samples.count)")
                Button { step(1) } label: { CircleIcon(symbol: "chevron.right", size: 44) }
                    .accessibilityLabel("Next sample")
                if scanner.hasCamera {
                    Spacer()
                    action("Camera", "camera") { scanner.select(.camera) }
                }
            } else if scanner.source == .photo {
                action("New photo", "photo") { picking = true }
                if scanner.hasCamera {
                    action("Camera", "camera") { scanner.select(.camera) }
                } else {
                    action("Samples", "square.stack") { scanner.select(.sample(0)) }
                }
            } else if case .ready = scanner.state {
                action(scanner.paused ? "Resume scan" : "Pause scan", scanner.paused ? "play.fill" : "pause.fill") {
                    scanner.togglePause()
                }
            } else if scanner.state != .waiting {
                action("Try a sample", "square.stack") { scanner.select(.sample(0)) }
            }
        }
        .buttonStyle(.plain)
    }

    private func action(_ title: String, _ symbol: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 17).frame(minHeight: 44)
                .background(Color.white.opacity(0.07), in: Capsule())
                .overlay { Capsule().strokeBorder(Theme.edge) }
        }
    }

    private func resultCard(_ board: Board) -> some View {
        VStack(spacing: 18) {
            HStack {
                Button { open(board) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(board.kind.uppercased(), systemImage: "cpu")
                            .font(.caption.weight(.bold)).tracking(0.95)
                            .foregroundStyle(Theme.mint)
                        Text(board.name)
                            .font(.system(.title, weight: .bold)).tracking(-0.8)
                            .multilineTextAlignment(.leading)
                        if let match, scanner.usesText {
                            Text("Printed label · \(match.rawLabel)")
                                .font(.footnote).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                BookmarkButton(board: board).background(.white.opacity(0.07), in: Circle())
            }
            Button { open(board) } label: { ActionLabel(title: "View details", icon: "arrow.right") }
                .accessibilityIdentifier("open-details")
        }
        .buttonStyle(.plain)
        .padding(19)
        .panel()
    }

    private var message: (String, String) {
        if scanner.paused { return ("Scan paused", "Resume to look for another component.") }
        let photo = scanner.source == .photo
        switch scanner.state {
        case .waiting:
            return photo ? ("Reading photo", "Looking for a match on this device.") : ("Opening camera", "Center one board in the frame.")
        case .denied:
            return ("Allow camera access", "Enable Camera in Settings, choose a photo or explore the catalog.")
        case .failure(let error):
            return ("Couldn’t scan", error)
        case .ready(.confirming):
            return ("Hold steady", "Checking for a consistent match across frames.")
        case .ready(.uncertain),
             .ready(.searching) where photo:
            return ("No clear match", scanner.usesText ? "Use a closer view with one printed model name upright and in focus." : "Try a clearer angle with one board in the center.")
        default:
            return scanner.usesText
                ? ("Center the printed name", "Face the model name toward the camera. Keep it upright, close and in focus.")
                : ("Center one board", "Fit the whole board inside the frame. Try a closer view or change the angle.")
        }
    }

    private var guidance: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(message.0).font(.title2.bold())
            Text(message.1).font(.subheadline).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            switch scanner.state {
            case .denied:
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: { ActionLabel(title: "Open Settings", icon: "arrow.up.right") }
            case .failure where scanner.source == .camera:
                Button { scanner.select(.camera) } label: { ActionLabel(title: "Try again", icon: "arrow.clockwise") }
            default:
                Button(action: browse) {
                    Label("Browse catalog", systemImage: "square.grid.2x2")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mint)
                        .frame(minHeight: 40)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
        .padding(19)
        .panel()
    }
}

private struct TargetOverlay: View {
    let box: CGRect
    let locked: Bool

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let rect = box.applying(.init(scaleX: w, y: w))
            let pad: CGFloat = locked && rect.height < 60 ? 7 : 0
            let bounds = rect.insetBy(dx: -pad, dy: -pad)
                .intersection(CGRect(origin: .zero, size: geo.size).insetBy(dx: 3, dy: 3))
            let color = locked ? Theme.mint : Color.white
            if !bounds.isEmpty {
                let r = min(15, min(bounds.width, bounds.height) * 0.25)
                ZStack {
                    if locked {
                        RoundedRectangle(cornerRadius: r).stroke(color.opacity(0.43), lineWidth: 1)
                    }
                    Corners(radius: r)
                        .stroke(color, style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
                        .shadow(color: .black.opacity(0.28), radius: 3)
                }
                .frame(width: bounds.width, height: bounds.height)
                .position(x: bounds.midX, y: bounds.midY)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct Corners: Shape {
    let radius: CGFloat
    func path(in rect: CGRect) -> Path {
        let length = min(31, min(rect.width, rect.height) * 0.4)
        var path = Path()
        for x in [CGFloat(-1), 1] {
            for y in [CGFloat(-1), 1] {
                let corner = CGPoint(x: x < 0 ? rect.maxX : rect.minX, y: y < 0 ? rect.maxY : rect.minY)
                path.move(to: CGPoint(x: corner.x + x * length, y: corner.y))
                path.addLine(to: CGPoint(x: corner.x + x * radius, y: corner.y))
                path.addQuadCurve(to: CGPoint(x: corner.x, y: corner.y + y * radius), control: corner)
                path.addLine(to: CGPoint(x: corner.x, y: corner.y + y * length))
            }
        }
        return path
    }
}
