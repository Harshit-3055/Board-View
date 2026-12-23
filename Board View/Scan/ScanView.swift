import SwiftUI
import PhotosUI

struct ScanView: View {
    @ObservedObject var scanner: Scanner
    @Binding var picking: Bool
    let catalog: Catalog
    let open: (Board) -> Void
    let showGuide: () -> Void
    let browse: () -> Void
    @EnvironmentObject private var kit: Kit
    @EnvironmentObject private var history: History
    @EnvironmentObject private var testSet: TestSet
    @EnvironmentObject private var workshop: Workshop
    @ViewState private var showsHistory = false
    @ViewState private var mistake: Mistake?
    @ViewState private var pinned: PinnedBoard?
    /// The right part, after someone corrected the scanner.
    @ViewState private var corrected: (wrong: String, right: Board?)?
    @ViewState private var notice: String?
    @ViewState private var isFreezing = false
    @ViewState private var startZoom: CGFloat = 1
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

    /// Every part to outline: one from the camera, or several from a photo.
    private var parts: [Reading] {
        if case .ready(.several(let parts)) = scanner.state { return parts }
        return match.map { [$0] } ?? []
    }

    private var currentBoard: Board? {
        if let sampleIndex { return samples[sampleIndex] }
        if let match, let corrected, corrected.wrong == match.board.id { return corrected.right }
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
                    } else if match != nil, corrected != nil {
                        unlistedCard
                    } else if !parts.isEmpty {
                        partsCard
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
        .sensoryFeedback(.success, trigger: !parts.isEmpty) { _, now in now && !scanner.paused }
        .onChange(of: parts.map(\.board.id)) {
            guard sampleIndex == nil else { return }
            for part in parts.reversed() where catalog[part.board.id] != nil { history.add(part.board.id, isSure: part.isSure) }
        }
        .onChange(of: scanner.paused) { _, paused in if !paused { corrected = nil } }
        .onChange(of: scanner.still == nil) { corrected = nil }
        .task(id: notice) {
            guard notice != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { withAnimation { notice = nil } }
        }
        .sheet(isPresented: $showsHistory) { HistoryView(catalog: catalog) }
        .sheet(item: $mistake) { mistake in
            CorrectionView(mistake: mistake, catalog: catalog) { truth in
                keep(mistake.image, mistake.reading, truth: truth)
                withAnimation { corrected = (mistake.reading.board.id, catalog[truth]) }
            }
        }
        .fullScreenCover(item: $pinned) { subject in
            if let layout = PinLayout.find(subject.board.id) { PinView(subject: subject, layout: layout) }
        }
    }

    // MARK: Checking a result

    /// Freeze the picture, then do something with it and the part in it.
    private func freeze(_ part: Reading, then use: @escaping (CGImage, Reading) -> Void) {
        guard !isFreezing else { return }
        isFreezing = true
        Task {
            defer { isFreezing = false }
            guard let (image, result) = await scanner.freeze() else {
                withAnimation { notice = "The picture wasn't ready. Try again." }
                return
            }
            // The last frame can be newer than the one on screen, so use the part's place in that frame.
            let found: [Reading] = switch result {
            case .match(let reading): [reading]
            case .several(let readings): readings
            default: []
            }
            let same = found.filter { $0.board.id == part.board.id }
            use(image, same.max { $0.box.overlap(part.box) < $1.box.overlap(part.box) } ?? part)
        }
    }

    private func keep(_ image: CGImage, _ reading: Reading, truth: String) {
        do {
            try testSet.add(image, reading, truth: truth)
            withAnimation { notice = "Kept in your test photos." }
        } catch { withAnimation { notice = "The photo couldn't be saved." } }
    }

    private func confirm(_ part: Reading) {
        let wasLive = scanner.source == .camera && !scanner.paused
        freeze(part) { image, reading in
            keep(image, reading, truth: reading.board.id)
            if wasLive, scanner.paused { scanner.togglePause() }
        }
    }

    /// "Is this right?" with a yes and a no.
    @ViewBuilder private func question(_ part: Reading) -> some View {
        if let notice {
            Label(notice, systemImage: "checkmark.circle").font(.footnote).foregroundStyle(Theme.muted).frame(minHeight: 40)
        } else if corrected?.wrong != part.board.id {
            HStack(spacing: 8) {
                Text("Is this right?").font(.subheadline).foregroundStyle(Theme.muted)
                Spacer(minLength: 0)
                answer("Yes", "checkmark") { confirm(part) }.accessibilityHint("Keeps the photo on this iPhone")
                answer("No", "xmark") { freeze(part) { mistake = Mistake(image: $0, reading: $1) } }.accessibilityHint("Lets you pick the right part")
            }
            .disabled(isFreezing)
        }
    }

    private func answer(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 40)
                .background(Color.white.opacity(0.07), in: Capsule()).overlay { Capsule().strokeBorder(Theme.edge) }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Wordmark()
            Spacer(minLength: 4)
            Button { showsHistory = true } label: { CircleIcon(symbol: "clock.arrow.circlepath") }
                .accessibilityLabel("Recent scans")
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
                    if !parts.isEmpty {
                        ForEach(parts.indices, id: \.self) { TargetOverlay(box: parts[$0].box, locked: true) }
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
                if scanner.canLight { lightButton }
            }
            .overlay(alignment: .bottomTrailing) {
                if canZoom { zoomButton }
            }
            .clipShape(RoundedRectangle(cornerRadius: 28))
            .overlay { RoundedRectangle(cornerRadius: 28).strokeBorder(.white.opacity(0.14)) }
            .contentShape(Rectangle())
            .simultaneousGesture(pinch)
            .onChange(of: scanner.zoom) { _, zoom in if zoom == zoom.rounded() { startZoom = zoom } }
            .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { drag in
                if sampleIndex != nil, abs(drag.translation.width) > abs(drag.translation.height) {
                    step(drag.translation.width > 0 ? -1 : 1)
                }
            })
        }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { value in if canZoom { scanner.setZoom(startZoom * value.magnification) } }
            .onEnded { _ in startZoom = scanner.zoom }
    }

    private var lightButton: some View {
        Button { scanner.toggleTorch() } label: {
            CircleIcon(symbol: scanner.torch ? "bolt.fill" : "bolt.slash", highlighted: scanner.torch)
                .background(.black.opacity(0.6), in: Circle())
        }
        .padding(10)
        .accessibilityLabel(scanner.torch ? "Turn off light" : "Turn on light")
    }

    private var zoomButton: some View {
        let label = Double(scanner.zoom).formatted(.number.precision(.fractionLength(0...1)))
        // Tapping goes through 1, 2 and 3 times.
        return Button { scanner.setZoom(scanner.zoom >= 3 ? 1 : scanner.zoom.rounded(.down) + 1, smoothly: true) } label: {
            Text("\(label)×")
                .font(.subheadline.bold()).monospacedDigit().foregroundStyle(scanner.zoom > 1 ? Theme.mint : .white)
                .frame(width: 44, height: 44).background(.black.opacity(0.6), in: Circle()).overlay { Circle().strokeBorder(Theme.edge) }
        }
        .buttonStyle(.plain).padding(10)
        .accessibilityLabel("Zoom").accessibilityValue("\(label) times")
        .accessibilityHint("Changes between 1, 2 and 3 times")
    }

    private var canZoom: Bool {
        guard scanner.source == .camera, scanner.still == nil else { return false }
        switch scanner.state {
        case .waiting, .ready: return true
        default: return false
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
            case .interrupted:
                placeholder("video.slash", "Camera in use")
            case .waiting, .ready, .noPicture:
                // One case for all three, so the preview stays attached while the camera and model start.
                if scanner.source == .camera { CameraPreview(session: scanner.session) }
                if scanner.state == .waiting { ProgressView().controlSize(.large) }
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
        case .ready(.match(let match)): return match.isSure ? "Identified" : "Possible match"
        case .interrupted: return "Camera in use"
        case .noPicture: return "No picture"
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
                if let match, match.evidence == .shape {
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
                        if sampleIndex == nil, let match {
                            if corrected != nil { Label("Corrected by you", systemImage: "pencil").font(.footnote).foregroundStyle(Theme.muted) } else { evidence(match) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                BookmarkButton(board: board).background(.white.opacity(0.07), in: Circle())
            }
            HStack(spacing: 10) {
                OwnControl(board: board).fixedSize()
                if sampleIndex == nil, let match, PinLayout.find(board.id) != nil {
                    Button { freeze(match) { pinned = PinnedBoard(image: $0, board: board, reading: $1) } } label: {
                        Label("Pin names", systemImage: "mappin.and.ellipse").font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                            .padding(.horizontal, 12).frame(minHeight: 44)
                            .background(Color.white.opacity(0.07), in: Capsule()).overlay { Capsule().strokeBorder(Theme.edge) }
                    }
                    .disabled(isFreezing)
                    .accessibilityHint("Shows each pin's name over your board")
                }
                Spacer(minLength: 0)
            }
            Button { open(board) } label: { ActionLabel(title: "View details", icon: "arrow.right") }
                .accessibilityIdentifier("open-details")
            let uses = workshop.projects(using: board.id).count
            if uses > 0 {
                Text("Used in \(uses) \(uses == 1 ? "project" : "projects")").font(.footnote).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if sampleIndex == nil, let match { question(match) }
        }
        .buttonStyle(.plain)
        .padding(19)
        .panel()
    }

    /// Shown after someone says a part isn't in the catalog.
    private var unlistedCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Not in the catalog").font(.title2.bold())
            Text("Thanks. The photo is kept with your test photos, so a later model can be checked against it.").font(.subheadline).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(19).panel()
    }

    /// Say what a result is based on, so a guess never looks like a fact.
    private func evidence(_ reading: Reading) -> some View {
        let (icon, text) = reading.evidence == .print
            ? ("text.viewfinder", "Name read from the board")
            : reading.isSure ? ("checkmark.circle", "Matched by appearance")
                : ("questionmark.circle", "Possible match. Check the printed name.")
        return Label(text, systemImage: icon)
            .font(.footnote).foregroundStyle(reading.isSure ? Theme.muted : Color.orange)
            .multilineTextAlignment(.leading)
    }

    private var partsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(parts.count) parts found").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            ForEach(parts.indices, id: \.self) { index in
                let part = parts[index]
                if index > 0 { Divider().overlay(Theme.edge) }
                HStack(spacing: 4) {
                    Button { open(part.board) } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            BoardRow(board: part.board)
                            evidence(part)
                        }
                        .contentShape(Rectangle())
                    }
                    Menu {
                        if PinLayout.find(part.board.id) != nil {
                            Button { freeze(part) { pinned = PinnedBoard(image: $0, board: part.board, reading: $1) } } label: { Label("Pin names", systemImage: "mappin.and.ellipse") }
                        }
                        Button { confirm(part) } label: { Label("This is right", systemImage: "checkmark") }
                        Button { freeze(part) { mistake = Mistake(image: $0, reading: $1) } } label: { Label("Wrong part", systemImage: "xmark") }
                    } label: { Image(systemName: "ellipsis").font(.headline).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel("More for \(part.board.name)")
                    BookmarkButton(board: part.board)
                }
            }
            if let notice { Label(notice, systemImage: "checkmark.circle").font(.footnote).foregroundStyle(Theme.muted) }
            if parts.contains(where: { kit.count($0.board.id) == 0 }) {
                Button {
                    // Two of the same part in the photo count as two.
                    let seen = Dictionary(grouping: parts, by: \.board.id).mapValues(\.count)
                    withAnimation { for (id, count) in seen where kit.count(id) == 0 { kit.set(id, to: count) } }
                } label: { ActionLabel(title: "I have all of these", icon: "plus") }
            } else {
                Label("All in My Parts", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(Theme.mint)
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(19)
        .panel()
    }

    private var message: (String, String) {
        if scanner.paused { return ("Scan paused", "Resume to look for another component.") }
        let photo = scanner.source == .photo
        switch scanner.state {
        case .waiting:
            return photo ? ("Reading photo", "Looking for a match on this device.") : ("Getting ready", "Center one part in the frame. The first scan after an update can take longer.")
        case .denied:
            return ("Allow camera access", "Enable Camera in Settings, choose a photo or explore the catalog.")
        case .failure(let error):
            return ("Couldn’t scan", error)
        case .interrupted:
            return ("Camera in use", "Another app or a call is using the camera. Scanning continues when it's free.")
        case .noPicture:
            return ("The camera picture is black", "Make sure nothing covers the back camera. If Apple's Camera app is black too, restart your iPhone.")
        case .ready(.confirming):
            return ("Hold steady", "Checking for a consistent match across frames.")
        case .ready(.uncertain) where !photo:
            return ("Not sure yet", "Move closer, keep one part in the middle and show its printed name if it has one.")
        case .ready(.uncertain),
             .ready(.searching) where photo:
            return ("No clear match", scanner.usesText ? "Use a closer view with one printed model name upright and in focus." : "Try a closer, sharper photo that shows the printed name.")
        default:
            return scanner.usesText
                ? ("Center the printed name", "Face the model name toward the camera. Keep it upright, close and in focus.")
                : ("Center one part", "Fit the whole board or module inside the frame. Its printed name helps the most.")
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
