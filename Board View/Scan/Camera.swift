import AVFoundation
import CoreImage
import SwiftUI
import Combine
import OSLog

/// Camera milestones, visible in Xcode's console when a phone shows no picture.
private let log = Logger(subsystem: "BoardView", category: "camera")

enum InputSource: Equatable {
    case camera, photo, sample(Int)
}

enum ScanState: Equatable {
    case waiting, denied, interrupted, noPicture, failure(String), ready(ScanResult)
}

@MainActor
final class Scanner: ObservableObject {
    @Published private(set) var source: InputSource
    @Published private(set) var state: ScanState = .waiting
    @Published private(set) var still: CGImage?
    @Published private(set) var paused = false
    @Published private(set) var torch = false
    @Published private(set) var canLight = false
    @Published private(set) var zoom: CGFloat = 1
    static let zoomRange: ClosedRange<CGFloat> = 1...5

    private let catalog: Catalog
    private let engine = CameraEngine()
    private var active = false
    private var token = UUID()
    var session: AVCaptureSession { engine.session }
    let hasCamera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
    let usesText = Detector.modelURL == nil

    init(catalog: Catalog) {
        self.catalog = catalog
        source = hasCamera ? .camera : .sample(0)
        // Get the model ready while the camera starts, so the first scan doesn't wait for it.
        if hasCamera { engine.loadDetector(catalog) }
    }

    func setActive(_ value: Bool) {
        active = value
        guard source == .camera, !paused else { return }
        if active { startCamera() } else { stopCamera() }
    }

    func select(_ next: InputSource) {
        stopCamera()
        paused = false
        still = nil
        source = next
        state = .waiting
        if active, next == .camera { startCamera() }
    }

    func togglePause() {
        if paused {
            paused = false
            still = nil
            if active { startCamera() }
        } else if case .ready = state {
            paused = true
            stopCamera(freeze: true)
        }
    }

    func toggleTorch() {
        let current = token
        engine.setLight(!torch) { [weak self] enabled in
            Task { @MainActor in
                guard let self, self.token == current else { return }
                self.torch = enabled
            }
        }
    }

    /// Pause on the last analyzed frame and return its picture and what was found in it.
    func freeze() async -> (image: CGImage, result: ScanResult)? {
        if source == .camera, !paused { togglePause() }
        // The camera hands over its last frame a moment after it stops.
        for _ in 0..<60 where still == nil && paused { try? await Task.sleep(for: .milliseconds(25)) }
        guard let still, case .ready(let result) = state else { return nil }
        return (still, result)
    }

    func setZoom(_ factor: CGFloat, smoothly: Bool = false) {
        let factor = min(max(factor, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        guard factor != zoom else { return }
        zoom = factor
        engine.setZoom(factor, smoothly: smoothly)
    }

    private func stopCamera(freeze: Bool = false) {
        token = UUID()
        torch = false
        canLight = false
        let current = token
        engine.stop(freeze: freeze) { [weak self] image, result in
            Task { @MainActor in
                guard let self, self.token == current, self.paused else { return }
                self.still = image
                if let result { self.state = .ready(result) }
            }
        }
    }

    private func startCamera() {
        state = .waiting
        token = UUID()
        let current = token
        Task { [weak self] in
            let allowed: Bool
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized: allowed = true
            case .notDetermined: allowed = await AVCaptureDevice.requestAccess(for: .video)
            default: allowed = false
            }
            guard let self, self.token == current else { return }
            guard allowed else { self.state = .denied; return }
            self.engine.start(catalog: self.catalog) { [weak self] event, light in
                Task { @MainActor in
                    guard let self, self.token == current else { return }
                    if self.state != event { self.state = event }
                    if self.canLight != light { self.canLight = light }
                    if case .failure = event { self.stopCamera() }
                }
            }
        }
    }

    func loadPhoto(_ data: Data?) async {
        select(.photo)
        guard let data else {
            state = .failure("The photo couldn’t be opened. Choose an image stored on this device.")
            return
        }
        let current = token
        let catalog = catalog
        do {
            let (image, result) = try await Task.detached(priority: .userInitiated) {
                let cropped = try Detector.photo(from: data)
                let result = try Detector(catalog: catalog, units: Detector.fastestReady).analyzePhoto(CIImage(cgImage: cropped))
                return (cropped, result)
            }.value
            guard current == token else { return }
            still = image
            state = .ready(result)
        } catch {
            guard current == token else { return }
            state = .failure(error.localizedDescription)
        }
    }
}

/// Capture, model access and the last analyzed frame are confined to a single queue.
/// Late frames are discarded, so inference cannot build up a backlog.
private final class CameraEngine: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "BoardView.camera", qos: .userInitiated)
    private let output = AVCaptureVideoDataOutput()
    private var camera: AVCaptureDevice?
    private var detector: Detector?
    private var send: ((ScanState, Bool) -> Void)?
    private var lastTime = -Double.infinity
    private var last: (CIImage, ScanResult)?
    private let interval = Detector.modelURL == nil ? 0.20 : 0.125
    // Text recognition can take a minute to load the first time, so it never runs on the camera queue.
    private let textQueue = DispatchQueue(label: "BoardView.text", qos: .utility)
    private let context = CIContext()
    private var reader: PrintReader?
    private var isReading = false
    private var run = 0
    private var frames = 0
    private var lastReport = 0.0
    private var isLoading = false
    private var blackSince: Double?
    private var hasRebuilt = false
    private var zoom: CGFloat = 1
    /// The camera's own zoom factor that looks like 1×. It's 2 when an ultra-wide lens is part of the camera.
    private var baseZoom: CGFloat = 1

    override init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(failed), name: AVCaptureSession.runtimeErrorNotification, object: session)
        center.addObserver(self, selector: #selector(interrupted), name: AVCaptureSession.wasInterruptedNotification, object: session)
    }

    @objc private func failed(_ note: Notification) {
        log.error("Session error: \(String(describing: note.userInfo?[AVCaptureSessionErrorKey]), privacy: .public)")
        queue.async { [self] in
            send?(.failure("The camera stopped. Try again."), false)
            send = nil
        }
    }

    /// The session resumes by itself after a call or another app, and the next frame replaces this state.
    @objc private func interrupted(_ note: Notification) {
        log.notice("Session interrupted, reason \(String(describing: note.userInfo?[AVCaptureSessionInterruptionReasonKey]), privacy: .public)")
        queue.async { [self] in
            detector?.reset()
            send?(.interrupted, false)
        }
    }

    func start(catalog: Catalog, emit: @escaping (ScanState, Bool) -> Void) {
        queue.async { [self] in
            do {
                if camera == nil {
                    // The plain lens is enough if the close-up camera can't be set up.
                    do { try configure() } catch { try configure(closeUp: false) }
                    prepareLens()
                }
                detector?.reset()
                run += 1
                frames = 0
                lastTime = -.infinity
                send = emit
                if !session.isRunning { session.startRunning() }
                applyZoom()
                log.notice("Session running: \(self.session.isRunning), preset \(self.session.sessionPreset.rawValue, privacy: .public)")
                if session.isRunning { loadDetector(catalog) }
                else { emit(.failure("The camera couldn’t start. Try again."), false) }
            } catch { emit(.failure(error.localizedDescription), false) }
        }
    }

    /// Preparing the model for the Neural Engine can take over 30 seconds, so start on the CPU and switch when it's ready.
    func loadDetector(_ catalog: Catalog) {
        queue.async { [self] in
            guard detector == nil, !isLoading else { return }
            isLoading = true
            let began = ProcessInfo.processInfo.systemUptime
            func elapsed() -> String { String(format: "%.1f s", ProcessInfo.processInfo.systemUptime - began) }
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                let loaded = Result {
                    (try Detector(catalog: catalog, units: Detector.fastestReady), PrintReader(catalog: catalog, usesShapes: Detector.modelURL != nil))
                }
                queue.async { [self] in
                    isLoading = false
                    switch loaded {
                    case .success(let (newDetector, newReader)):
                        detector = newDetector
                        reader = newReader
                        log.notice("Detector ready on the CPU after \(elapsed(), privacy: .public)")
                    case .failure(let error):
                        log.error("Detector failed to load: \(error.localizedDescription, privacy: .public)")
                        send?(.failure(error.localizedDescription), false)
                        send = nil
                    }
                }
                guard case .success = loaded else { return }
                do {
                    try Detector.prepareFastModel()
                    queue.async { [self] in
                        try? detector?.useFastModel()
                        log.notice("Detector switched to the Neural Engine after \(elapsed(), privacy: .public)")
                    }
                } catch {
                    // The CPU keeps working, only slower.
                    log.error("Fast model failed to load: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    func stop(freeze: Bool, completion: @escaping (CGImage?, ScanResult?) -> Void) {
        queue.async { [self] in
            send = nil
            run += 1
            if camera?.isTorchActive == true { _ = changeLight(false) }
            if session.isRunning { session.stopRunning() }
            if freeze, let (frame, result) = last {
                completion(context.createCGImage(frame, from: frame.extent), result)
            }
            last = nil
            blackSince = nil
            detector?.reset()
        }
    }

    func setLight(_ enabled: Bool, completion: @escaping (Bool) -> Void) {
        queue.async { [self] in completion(session.isRunning && changeLight(enabled)) }
    }

    private func changeLight(_ enabled: Bool) -> Bool {
        guard let camera, camera.hasTorch else { return false }
        do {
            try camera.lockForConfiguration()
            defer { camera.unlockForConfiguration() }
            if enabled { try camera.setTorchModeOn(level: 0.45) } else { camera.torchMode = .off }
        } catch { return camera.torchMode == .on }
        return enabled
    }

    func setZoom(_ factor: CGFloat, smoothly: Bool) {
        queue.async { [self] in
            zoom = factor
            applyZoom(smoothly: smoothly)
        }
    }

    private func applyZoom(smoothly: Bool = false) {
        guard let camera, (try? camera.lockForConfiguration()) != nil else { return }
        defer { camera.unlockForConfiguration() }
        let factor = min(max(baseZoom * zoom, camera.minAvailableVideoZoomFactor), camera.maxAvailableVideoZoomFactor)
        if smoothly { camera.ramp(toVideoZoomFactor: factor, withRate: 8) }
        else { camera.videoZoomFactor = factor }
    }

    /// Focus on nearby parts, and start from the usual 1× view.
    private func prepareLens() {
        guard let camera else { return }
        baseZoom = camera.isVirtualDevice ? camera.virtualDeviceSwitchOverVideoZoomFactors.first.map { CGFloat(truncating: $0) } ?? 1 : 1
        if (try? camera.lockForConfiguration()) != nil {
            if camera.isFocusModeSupported(.continuousAutoFocus) { camera.focusMode = .continuousAutoFocus }
            if camera.isAutoFocusRangeRestrictionSupported { camera.autoFocusRangeRestriction = .near }
            camera.unlockForConfiguration()
        }
        applyZoom()
        log.notice("Lens \(camera.localizedName, privacy: .public), 1x at \(self.baseZoom), closest focus \(camera.minimumFocusDistance) mm")
    }

    /// A camera that switches to its ultra-wide lens for close-ups, when that lens can focus.
    private static var closeUpCamera: AVCaptureDevice? {
        guard let camera = AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back),
              let wide = camera.constituentDevices.first(where: { $0.deviceType == .builtInUltraWideCamera }),
              wide.isFocusModeSupported(.continuousAutoFocus) else { return nil }
        return camera
    }

    private func configure(preset: AVCaptureSession.Preset = .hd1280x720, closeUp: Bool = true) throws {
        let unavailable = NSError(domain: "BoardView.Camera", code: 1,
                                  userInfo: [NSLocalizedDescriptionKey: "A rear camera is required. Try a photo instead."])
        guard let device = (closeUp ? Self.closeUpCamera : nil) ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        else { throw unavailable }
        let input = try AVCaptureDeviceInput(device: device)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }
        if session.canSetSessionPreset(preset) { session.sessionPreset = preset }
        guard session.canAddInput(input) else { throw unavailable }
        session.addInput(input)
        guard session.canAddOutput(output) else { throw unavailable }
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        session.addOutput(output)
        guard let connection = output.connection(with: .video),
              connection.isVideoRotationAngleSupported(90) else { throw unavailable }
        connection.videoRotationAngle = 90
        camera = device
    }

    /// Set the camera up again with the plain lens and another video format, once, if it only sends black frames.
    private func rebuild() {
        log.notice("Only black frames for 3 s, so setting the camera up again")
        let wasLit = camera?.isTorchActive == true
        session.stopRunning()
        do {
            try configure(preset: .high, closeUp: false)
            prepareLens()
            session.startRunning()
            if wasLit { _ = changeLight(true) }
            log.notice("Session running: \(self.session.isRunning), preset \(self.session.sessionPreset.rawValue, privacy: .public)")
        } catch {
            send?(.failure(error.localizedDescription), false)
            send = nil
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard let send, now - lastTime >= interval,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastTime = now
        frames += 1
        let hasLight = camera?.hasTorch == true
        if isBlack(pixelBuffer, at: now) {
            let since = blackSince ?? now
            blackSince = since
            if now - since >= 3, !hasRebuilt {
                hasRebuilt = true
                let current = run
                queue.async { [self] in if run == current, self.send != nil { rebuild() } }
            }
            // The first frames can be dark while the exposure settles.
            if now - since >= 1 { send(.noPicture, hasLight); return }
        } else {
            blackSince = nil
        }
        guard let detector else { send(.waiting, hasLight); return }
        do {
            let square = Detector.square(CIImage(cvPixelBuffer: pixelBuffer))
            let result = try autoreleasepool { try detector.analyzeFrame(square, at: now) }
            last = (square, result)
            send(.ready(result), hasLight)
            readText(in: square, with: detector, at: now)
        } catch {
            log.error("Analysis failed: \(error.localizedDescription, privacy: .public)")
            self.send = nil
            send(.failure(error.localizedDescription), false)
        }
    }

    /// Sample the brightness across a frame. Black is 16 in this video format, and any real scene
    /// has brighter spots. The values are logged once a second.
    private func isBlack(_ buffer: CVPixelBuffer, at now: Double) -> Bool {
        var low = 255, high = 0, total = 0, count = 0
        let format = CVPixelBufferGetPixelFormatType(buffer)
        if format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange || format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange {
            CVPixelBufferLockBaseAddress(buffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            if let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) {
                let row = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
                for y in stride(from: 0, to: CVPixelBufferGetHeightOfPlane(buffer, 0), by: 40) {
                    for x in stride(from: 0, to: CVPixelBufferGetWidthOfPlane(buffer, 0), by: 40) {
                        let value = Int(base.load(fromByteOffset: y * row + x, as: UInt8.self))
                        low = min(low, value)
                        high = max(high, value)
                        total += value
                        count += 1
                    }
                }
            }
        }
        guard count > 0 else { return false }
        if now - lastReport >= 1 {
            lastReport = now
            let average = total / count
            log.notice("Frame \(self.frames): brightness \(low) to \(high), average \(average), ISO \(self.camera?.iso ?? -1), exposure \(self.camera?.exposureDuration.seconds ?? -1) s, light \(self.camera?.isTorchActive == true), focus \(self.camera?.lensPosition ?? -1), interrupted \(self.session.isInterrupted)")
        }
        return high <= 24
    }

    /// Read printed names in the background, one frame at a time, and hand them back to the detector.
    private func readText(in square: CIImage, with detector: Detector, at time: Double) {
        guard !isReading, let reader, let job = detector.nextTextJob(at: time),
              // Copy the frame, because holding on to camera buffers can stall the feed.
              let copy = context.createCGImage(square, from: square.extent) else { return }
        isReading = true
        let current = run
        textQueue.async { [self] in
            // A failed text reading shouldn't stop the detector.
            let marks = autoreleasepool { (try? reader.marks(in: CIImage(cgImage: copy), turn: job.turn)) ?? [] }
            queue.async { [self] in
                isReading = false
                let now = ProcessInfo.processInfo.systemUptime
                if now - time > 3 { log.notice("Slow text reading: \(now - time) s") }
                // Ignore text from an earlier scan or from a frame that is long gone.
                guard run == current, now - time < 3 else { return }
                detector.finish(job, with: marks, at: now)
            }
        }
    }
}

final class CameraView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    override func layoutSubviews() {
        super.layoutSubviews()
        updateAngle()
    }

    func show(_ session: AVCaptureSession) {
        preview.videoGravity = .resizeAspectFill
        preview.session = session
        updateAngle()
        // The view appears before the camera is set up, so set the angle again once it runs.
        NotificationCenter.default.addObserver(self, selector: #selector(started),
                                               name: AVCaptureSession.didStartRunningNotification, object: session)
    }

    @objc nonisolated private func started() {
        Task { @MainActor [weak self] in
            self?.updateAngle()
            self?.report()
        }
    }

    /// Log whether the preview is attached and showing, shortly after the camera starts.
    func report() {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self else { return }
            let link = preview.connection
            log.notice("Preview \(Int(self.bounds.width))x\(Int(self.bounds.height)), in window: \(self.window != nil), showing: \(self.preview.isPreviewing), connection: \(link != nil), active: \(link?.isActive == true), enabled: \(link?.isEnabled == true), angle: \(link?.videoRotationAngle ?? -1)")
        }
    }

    func updateAngle() {
        if let c = preview.connection, c.isVideoRotationAngleSupported(90), c.videoRotationAngle != 90 {
            c.videoRotationAngle = 90
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> CameraView {
        let view = CameraView()
        view.show(session)
        return view
    }
    func updateUIView(_ view: CameraView, context: Context) { view.updateAngle() }
}
