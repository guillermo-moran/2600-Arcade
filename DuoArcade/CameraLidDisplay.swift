import AVFoundation
import SwiftUI

@MainActor
protocol LidCameraSession: AnyObject {
    var authorization: AVAuthorizationStatus { get }
    func requestAccess() async -> Bool
    func start() async throws
    func stop() async
}

private enum LidCameraError: LocalizedError {
    case unavailable, failed
    var errorDescription: String? {
        switch self {
        case .unavailable: return "No camera is available on this device."
        case .failed: return "The camera session could not start."
        }
    }
}

/// Only a video input and a discard-only output. No microphone, recording,
/// sample-buffer delegate, file writer, or network destination is installed.
private actor LidCaptureWorker {
    private let session = AVCaptureSession()

    func start() throws {
        if session.isRunning { return }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(for: .video) else { throw LidCameraError.unavailable }
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        session.beginConfiguration()
        if session.canSetSessionPreset(.low) { session.sessionPreset = .low }
        guard session.canAddInput(input) else {
            session.commitConfiguration(); throw LidCameraError.failed
        }
        session.addInput(input)
        guard session.canAddOutput(output) else {
            session.removeInput(input); session.commitConfiguration(); throw LidCameraError.failed
        }
        session.addOutput(output)
        session.commitConfiguration()
        session.startRunning()
        guard session.isRunning else { stop(); throw LidCameraError.failed }
    }

    func stop() {
        if session.isRunning { session.stopRunning() }
        session.beginConfiguration()
        for input in session.inputs { session.removeInput(input) }
        for output in session.outputs { session.removeOutput(output) }
        session.commitConfiguration()
    }
}

@MainActor
private final class SystemLidCameraSession: LidCameraSession {
    private let worker = LidCaptureWorker()
    var authorization: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .video) }
    func requestAccess() async -> Bool { await AVCaptureDevice.requestAccess(for: .video) }
    func start() async throws { try await worker.start() }
    func stop() async { await worker.stop() }
}

@MainActor
final class CameraLidDisplay: ObservableObject {
    static let shared = CameraLidDisplay(defaults: .standard)
    private static let preferenceKey = "cameraPoweredLidEnabled"
    @Published private(set) var enabled: Bool
    @Published private(set) var cameraIsRunning = false
    @Published private(set) var accessoryIsAvailable = false
    @Published private(set) var status = "Camera off." {
        didSet {
            #if DEBUG
            if status != oldValue { print("Camera lid: \(status)") }
            #endif
        }
    }
    private let camera: LidCameraSession
    private let defaults: UserDefaults?
    private var eligible = false
    private var waitingReason = "Waiting for an open, active Duo."
    private var revision = 0
    private var update: Task<Void, Never>?

    init(camera: LidCameraSession? = nil, defaults: UserDefaults? = nil) {
        self.camera = camera ?? SystemLidCameraSession()
        self.defaults = defaults
        enabled = defaults?.bool(forKey: Self.preferenceKey) ?? false
    }

    func setEnabled(_ value: Bool) async {
        enabled = value
        defaults?.set(value, forKey: Self.preferenceKey)
        scheduleUpdate()
        await update?.value
    }

    func updateEligibility(_ value: Bool, waitingReason: String = "Waiting for an open, active Duo.") {
        self.waitingReason = waitingReason
        guard eligible != value else {
            if enabled && !value && !cameraIsRunning { status = waitingReason }
            return
        }
        eligible = value
        scheduleUpdate()
    }

    /// Compare in one physical display coordinate space, independent of scene
    /// orientation. UIWindowScene.isFullScreen is supported only on Mac Catalyst.
    static func fillsDisplay(sceneFrame: CGRect, displayFrame: CGRect) -> Bool {
        guard !sceneFrame.isEmpty, !displayFrame.isEmpty,
              !sceneFrame.isInfinite, !displayFrame.isInfinite else { return false }
        return abs(sceneFrame.minX - displayFrame.minX) <= 1
            && abs(sceneFrame.minY - displayFrame.minY) <= 1
            && abs(sceneFrame.maxX - displayFrame.maxX) <= 1
            && abs(sceneFrame.maxY - displayFrame.maxY) <= 1
    }

    func reportAccessoryAvailability(_ value: Bool) {
        guard accessoryIsAvailable != value else { return }
        accessoryIsAvailable = value
        updateRunningStatus()
    }

    func waitForUpdate() async { await update?.value }

    private func updateRunningStatus() {
        guard cameraIsRunning else { return }
        status = accessoryIsAvailable ? "Lid display active. Camera in use." : "Camera in use. Waiting for the outer display."
    }

    private func scheduleUpdate() {
        revision += 1
        let generation = revision
        let previous = update
        // Serialize transitions. An in-flight start must finish and stop before
        // a newer transition can start another session or release the camera.
        update = Task { @MainActor [weak self] in
            await previous?.value
            guard let self, self.revision == generation else { return }
            guard self.enabled && self.eligible else {
                await self.camera.stop()
                guard self.revision == generation else { return }
                self.cameraIsRunning = false
                self.status = self.enabled ? self.waitingReason : "Camera off."
                return
            }
            self.status = "Requesting camera access…"
            var allowed = self.camera.authorization == .authorized
            if self.camera.authorization == .notDetermined { allowed = await self.camera.requestAccess() }
            guard self.revision == generation else { return }
            guard allowed else {
                await self.camera.stop()
                guard self.revision == generation else { return }
                self.cameraIsRunning = false
                self.enabled = false
                self.defaults?.set(false, forKey: Self.preferenceKey)
                self.status = "Camera access is unavailable. Allow Camera in iOS Settings to use this mode."
                return
            }
            do {
                try await self.camera.start()
                guard self.revision == generation else {
                    await self.camera.stop()
                    self.cameraIsRunning = false
                    return
                }
                self.cameraIsRunning = true
                self.updateRunningStatus()
            } catch {
                await self.camera.stop()
                guard self.revision == generation else { return }
                self.cameraIsRunning = false
                self.enabled = false
                self.defaults?.set(false, forKey: Self.preferenceKey)
                self.status = error.localizedDescription
            }
        }
    }
}

@available(iOS 27.1, *)
@MainActor
final class CameraLidSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    static func configuration() -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "2600 Arcade Lid")
        configuration.delegateClass = CameraLidSceneDelegate.self
        return configuration
    }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        let controller = CameraLidHostingController(rootView: ClosedConsoleView().preferredColorScheme(.dark))
        window.rootViewController = controller
        window.isUserInteractionEnabled = false
        self.window = window
        // A static companion must not steal the gameplay scene's key window.
        window.isHidden = false
        #if DEBUG
        print("Camera lid: accessory scene connected; lid artwork visible.")
        #endif
    }

    func supportedInterfaceOrientations(for windowScene: UIWindowScene) -> UIInterfaceOrientationMask { .landscape }
}

@available(iOS 27.1, *)
@MainActor
private final class CameraLidHostingController<Content: View>: UIHostingController<Content> {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
}
