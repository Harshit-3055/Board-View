import AVFoundation
import CoreImage
import SwiftUI
import Combine

enum InputSource: Equatable {
    case camera, photo, sample(Int)
}

enum ScanState: Equatable {
    case waiting, denied, failure(String), ready(ScanResult)
}

@MainActor
final class Scanner: ObservableObject {
    @Published private(set) var source: InputSource
    @Published private(set) var state: ScanState = .waiting
    @Published private(set) var still: CGImage?
    @Published private(set) var paused = false
    @Published private(set) var torch = false
    @Published private(set) var canLight = false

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
                let result = try Detector(catalog: catalog).analyzePhoto(CIImage(cgImage: cropped))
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

    override init() {
        super.init()
        for event in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(interrupted), name: event, object: session)
        }
    }

    @objc private func interrupted() {
        queue.async { [self] in
            send?(.failure("Camera interrupted. Close other camera apps and try again."), false)
            send = nil
        }
    }

    func start(catalog: Catalog, emit: @escaping (ScanState, Bool) -> Void) {
        queue.async { [self] in
            do {
                if camera == nil { try configure() }
                if detector == nil { detector = try Detector(catalog: catalog) }
                detector?.reset()
                lastTime = -.infinity
                send = emit
                if !session.isRunning { session.startRunning() }
                if !session.isRunning { emit(.failure("The camera couldn’t start. Try again."), false) }
            } catch { emit(.failure(error.localizedDescription), false) }
        }
    }

    func stop(freeze: Bool, completion: @escaping (CGImage?, ScanResult?) -> Void) {
        queue.async { [self] in
            send = nil
            if camera?.isTorchActive == true { _ = changeLight(false) }
            if session.isRunning { session.stopRunning() }
            if freeze, let (frame, result) = last {
                completion(CIContext().createCGImage(frame, from: frame.extent), result)
            }
            last = nil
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

    private func configure() throws {
        let unavailable = NSError(domain: "BoardView.Camera", code: 1,
                                  userInfo: [NSLocalizedDescriptionKey: "A rear camera is required. Try a photo instead."])
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        else { throw unavailable }
        let input = try AVCaptureDeviceInput(device: device)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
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

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard let send, let detector, now - lastTime >= interval,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastTime = now
        do {
            let square = Detector.square(CIImage(cvPixelBuffer: pixelBuffer))
            let result = try autoreleasepool { try detector.analyzeFrame(square, at: now) }
            last = (square, result)
            send(.ready(result), camera?.hasTorch == true)
        } catch {
            self.send = nil
            send(.failure(error.localizedDescription), false)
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
        view.preview.videoGravity = .resizeAspectFill
        view.preview.session = session
        view.updateAngle()
        return view
    }
    func updateUIView(_ view: CameraView, context: Context) { view.updateAngle() }
}
