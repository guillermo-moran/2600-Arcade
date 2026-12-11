import SwiftUI
import UniformTypeIdentifiers
import Combine

@MainActor
private func arcadeOrientationLock(for controller: UIViewController) -> Bool {
    guard #available(iOS 26.0, *), let scene = controller.viewIfLoaded?.window?.windowScene,
          !ArcadeAppDelegate.hasHinge || !ArcadeAppDelegate.hingeIsClosed else { return false }
    let current = UIInterfaceOrientationMask(rawValue: 1 << scene.effectiveGeometry.interfaceOrientation.rawValue)
    return !ArcadeAppDelegate.orientations.intersection(current).isEmpty
}

/// Keep the arcade on the same physical halves as the inner scene turns.
@MainActor
final class ArcadeOrientationState: ObservableObject {
    static let shared = ArcadeOrientationState()
    @Published var isDuo = false
    @Published var isClosed = false
    @Published var interfaceOrientation: UIInterfaceOrientation = .portrait
    @Published var scenePhase: ScenePhase = .inactive
    var cameraLidIsActive = false

    var locksCabinetAxis: Bool { isDuo && !isClosed }

    var rotationDegrees: Double {
        guard locksCabinetAxis else { return 0 }
        switch interfaceOrientation {
        case .landscapeLeft: return -90
        case .landscapeRight: return 90
        case .portraitUpsideDown: return 0
        default: return 180
        }
    }

    func cabinetSize(in available: CGSize) -> CGSize {
        guard locksCabinetAxis else { return available }
        return CGSize(width: min(available.width, available.height), height: max(available.width, available.height))
    }

    var keepsLidAwake: Bool { isDuo && (isClosed || cameraLidIsActive) && scenePhase == .active }

    func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = keepsLidAwake
    }

}

@MainActor
struct ArcadeRootView: View {
    @StateObject private var model: ArcadeModel

    init(model: ArcadeModel? = nil) {
        _model = StateObject(wrappedValue: model ?? ArcadeModel())
    }

    @ObservedObject private var orientation = ArcadeOrientationState.shared
    var body: some View {
        GeometryReader { geometry in
            let size = orientation.cabinetSize(in: geometry.size)
            ZStack {
                Color.black.ignoresSafeArea()
                cabinet
                    .frame(width: size.width, height: size.height)
                    .rotationEffect(.degrees(orientation.rotationDegrees))
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .ignoresSafeArea(.container, edges: orientation.isDuo ? .all : [])
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .environment(\.scenePhase, orientation.scenePhase)
        .modifier(ArcadeNativePresentations(model: model, emulator: model.emulator))
    }

    @ViewBuilder private var cabinet: some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--closed-console-preview") {
            ClosedConsoleView()
        } else {
            CabinetView(model: model, alignsToFold: orientation.locksCabinetAxis)
        }
        #else
        CabinetView(model: model, alignsToFold: orientation.locksCabinetAxis)
        #endif
    }
}

/// Present UIKit controllers that retain the cabinet's native orientation lock.
@MainActor
struct ArcadeNativePresentations: ViewModifier {
    @ObservedObject var model: ArcadeModel
    @ObservedObject var emulator: AtariEmulator

    func body(content: Content) -> some View {
        content.background(ArcadePresentationBridge(model: model, emulator: emulator).frame(width: 0, height: 0))
    }
}

@MainActor
private struct ArcadePresentationBridge: UIViewControllerRepresentable {
    @ObservedObject var model: ArcadeModel
    @ObservedObject var emulator: AtariEmulator

    func makeUIViewController(context: Context) -> ArcadeModalPresenter { ArcadeModalPresenter() }
    func updateUIViewController(_ controller: ArcadeModalPresenter, context: Context) {
        controller.model = model
        controller.scheduleUpdate()
    }
}

@MainActor
private final class ArcadeModalPresenter: UIViewController, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    var model: ArcadeModel?
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { ArcadeAppDelegate.orientations }
    @available(iOS 26.0, *)
    override var prefersInterfaceOrientationLocked: Bool { arcadeOrientationLock(for: self) }
    private enum Kind: Equatable { case importer, help, library, licenses, error(String) }
    private var kind: Kind?
    private var modal: UIViewController?
    private var transitioning = false

    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); scheduleUpdate() }

    func scheduleUpdate() { Task { @MainActor [weak self] in self?.updatePresentation() } }

    private var requested: Kind? {
        guard let model else { return nil }
        if model.importingROM { return .importer }
        if model.showHelp { return .help }
        if model.showLibrary { return .library }
        if model.showLicenses { return .licenses }
        if let error = model.emulator.errorMessage { return .error(error) }
        return nil
    }

    private func updatePresentation() {
        guard let model, !transitioning else { return }
        let requested = requested
        if let modal {
            guard kind != requested else { return }
            transitioning = true
            modal.dismiss(animated: true) { [weak self] in
                guard let self else { return }
                self.modal = nil; self.kind = nil; self.transitioning = false
                self.scheduleUpdate()
            }
            return
        }
        guard let requested, viewIfLoaded?.window != nil else { return }
        let controller: UIViewController
        switch requested {
        case .importer:
            let picker = ArcadeDocumentPicker(forOpeningContentTypes: [.item], asCopy: false)
            picker.allowsMultipleSelection = false
            picker.delegate = self
            controller = picker
        case .help:
            controller = ArcadeModalHostingController(rootView: CabinetHelpView(model: model))
        case .library:
            controller = ArcadeModalHostingController(rootView: CabinetSettingsView(model: model, emulator: model.emulator))
        case .licenses:
            controller = ArcadeModalHostingController(rootView: NavigationStack {
                ArcadeLicensesView().toolbar { ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { model.showLicenses = false }.tint(CabinetInk.yellow)
                } }
            })
        case .error(let message):
            controller = ArcadeModalHostingController(rootView: NavigationStack {
                ScrollView { Text(message).frame(maxWidth: .infinity, alignment: .leading).padding(24) }
                    .navigationTitle("Emulator").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) {
                        Button("OK") { model.emulator.errorMessage = nil }.tint(CabinetInk.yellow)
                    } }
            })
        }
        // Keep the cabinet in the hierarchy so its hinge interaction and camera
        // eligibility continue updating while Files or another native flow is open.
        let presentation = ArcadeCabinetModal(content: controller)
        presentation.modalPresentationStyle = .overFullScreen
        presentation.overrideUserInterfaceStyle = .dark
        self.modal = presentation; kind = requested; transitioning = true
        present(presentation, animated: true) { [weak self] in
            guard let self else { return }
            self.transitioning = false
            presentation.presentationController?.delegate = self
            self.scheduleUpdate()
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if let url = urls.first { Task { await model?.finishROMImport(.success(url)) } }
        else { model?.importingROM = false }
        scheduleUpdate()
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        model?.importingROM = false
        scheduleUpdate()
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        switch kind {
        case .importer: model?.importingROM = false
        case .help: model?.showHelp = false
        case .library: model?.showLibrary = false
        case .licenses: model?.showLicenses = false
        case .error: model?.emulator.errorMessage = nil
        case nil: break
        }
        modal = nil; kind = nil; transitioning = false
    }
}

/// Presents native content in the cabinet's coordinate system. UIKit owns the
/// modal transition and the child controller continues to handle its own input.
@MainActor
private final class ArcadeCabinetModal: UIViewController {
    private let content: UIViewController

    init(content: UIViewController) {
        self.content = content
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { ArcadeAppDelegate.orientations }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation { ArcadeAppDelegate.preferredOrientation }
    @available(iOS 26.0, *)
    override var prefersInterfaceOrientationLocked: Bool { arcadeOrientationLock(for: self) }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        addChild(content)
        view.addSubview(content.view)
        content.didMove(toParent: self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let state = ArcadeOrientationState.shared
        content.view.bounds = CGRect(origin: .zero, size: state.cabinetSize(in: view.bounds.size))
        content.view.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        content.view.transform = CGAffineTransform(rotationAngle: state.rotationDegrees * .pi / 180)
    }
}

@MainActor
final class ArcadeDocumentPicker: UIDocumentPickerViewController {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { ArcadeAppDelegate.orientations }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation { ArcadeAppDelegate.preferredOrientation }
    @available(iOS 26.0, *)
    override var prefersInterfaceOrientationLocked: Bool { arcadeOrientationLock(for: self) }
    @available(iOS 26.0, *)
    override var childForInterfaceOrientationLock: UIViewController? { nil }
}

@MainActor
private final class ArcadeModalHostingController<Content: View>: UIHostingController<Content> {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { ArcadeAppDelegate.orientations }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation { ArcadeAppDelegate.preferredOrientation }
    @available(iOS 26.0, *)
    override var prefersInterfaceOrientationLocked: Bool { arcadeOrientationLock(for: self) }
    @available(iOS 26.0, *)
    override var childForInterfaceOrientationLock: UIViewController? { nil }
}

@main
@MainActor
final class ArcadeAppDelegate: UIResponder, UIApplicationDelegate {
    private var sceneConnectionObserver: NSObjectProtocol?
    private var restoredSceneDelegates: [String: ArcadeSceneDelegate] = [:]
    static var hasHinge = false
    static var hingeIsClosed = false

    static var orientations: UIInterfaceOrientationMask {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--closed-console-preview") { return .landscape }
        #endif
        guard hasHinge else { return .portrait }
        return hingeIsClosed ? .landscape : .all
    }

    static var preferredOrientation: UIInterfaceOrientation {
        guard hasHinge else { return .portrait }
        return hingeIsClosed ? .landscapeRight : ArcadeOrientationState.shared.interfaceOrientation
    }

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Existing installs may restore a session created by the previous SwiftUI
        // lifecycle. Give that session the same window owner as fresh installs.
        sceneConnectionObserver = NotificationCenter.default.addObserver(forName: UIScene.willConnectNotification, object: nil, queue: .main) { [weak self] notification in
            MainActor.assumeIsolated {
                guard let scene = notification.object as? UIWindowScene,
                      !(scene.delegate is ArcadeSceneDelegate) else { return }
                guard scene.session.role == .windowApplication else { return }
                let restoredDelegate = scene.session.configuration.delegateClass.map(NSStringFromClass) ?? ""
                // Migrate only a saved SwiftUI app lifecycle. UIKit also connects
                // auxiliary window scenes; those must keep their own delegates.
                guard restoredDelegate.contains("SwiftUI") && restoredDelegate.contains("SceneDelegate") else { return }
                let delegate = ArcadeSceneDelegate()
                self?.restoredSceneDelegates[scene.session.persistentIdentifier] = delegate
                scene.delegate = delegate
                delegate.connect(scene)
            }
        }
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        Self.configuration(for: connectingSceneSession.role)
    }

    static func configuration(for role: UISceneSession.Role) -> UISceneConfiguration {
        if #available(iOS 27.1, *), role == .windowCameraCaptureAccessory { return CameraLidSceneDelegate.configuration() }
        let configuration = UISceneConfiguration(name: "Arcade", sessionRole: role)
        configuration.delegateClass = ArcadeSceneDelegate.self
        return configuration
    }
}

@MainActor
final class ArcadeSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        connect(scene)
    }

    func connect(_ scene: UIWindowScene) {
        #if DEBUG
        print("Arcade main scene: \(type(of: scene)), role=\(scene.session.role.rawValue)")
        #endif
        let window = UIWindow(windowScene: scene)
        let controller = ArcadeHostingController(rootView: ArcadeRootView())
        window.rootViewController = controller
        self.window = window
        window.makeKeyAndVisible()
    }

    @available(iOS 26.0, *)
    func windowScene(_ windowScene: UIWindowScene, didUpdateEffectiveGeometry previousEffectiveGeometry: UIWindowScene.Geometry) {
        (window?.rootViewController as? ArcadeHostingController)?.applyOrientationPolicy()
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        ArcadeOrientationState.shared.scenePhase = .active
        (window?.rootViewController as? ArcadeHostingController)?.applyOrientationPolicy()
    }

    func sceneWillResignActive(_ scene: UIScene) {
        ArcadeOrientationState.shared.scenePhase = .inactive
        ArcadeOrientationState.shared.updateIdleTimer()
        CameraLidDisplay.shared.updateEligibility(false, waitingReason: "Camera paused while the app is inactive.")
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        ArcadeOrientationState.shared.scenePhase = .background
        ArcadeOrientationState.shared.updateIdleTimer()
        CameraLidDisplay.shared.updateEligibility(false, waitingReason: "Camera paused while the app is in the background.")
    }

    func sceneDidDisconnect(_ scene: UIScene) { CameraLidDisplay.shared.updateEligibility(false) }

    @available(iOS 27.0, *)
    func supportedInterfaceOrientations(for windowScene: UIWindowScene) -> UIInterfaceOrientationMask {
        ArcadeAppDelegate.orientations
    }
}

@MainActor
final class ArcadeHostingController: UIHostingController<ArcadeRootView> {
    private var lidRegistration: AnyObject?
    private var lidObservation: AnyCancellable?
    private(set) var cameraLidIsEligible = false
    private var orientationLockRequested = false
    private var lastOrientationDiagnostic = ""
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { ArcadeAppDelegate.orientations }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation { ArcadeAppDelegate.preferredOrientation }
    @available(iOS 26.0, *)
    override var prefersInterfaceOrientationLocked: Bool { orientationLockRequested }
    @available(iOS 26.0, *)
    override var childForInterfaceOrientationLock: UIViewController? { nil }
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        applyOrientationPolicy()
        if #available(iOS 26.0, *) { setNeedsUpdateOfPrefersInterfaceOrientationLocked() }
    }

    @available(iOS 26.0, *)
    override func updateProperties() {
        super.updateProperties()
        if #available(iOS 27.1, *), let registration = lidRegistration as? UISceneAccessoryRegistration {
            CameraLidDisplay.shared.reportAccessoryAvailability(registration.isAvailable)
        }
    }

    private func updateCameraLid(in scene: UIWindowScene) {
        guard #available(iOS 27.1, *), ArcadeAppDelegate.hasHinge else { return }
        let lid = CameraLidDisplay.shared
        if lidRegistration == nil {
            let registration = registerSceneAccessory(.cameraCapture(sceneConfiguration: CameraLidSceneDelegate.configuration()))
            registration.isEnabled = lid.enabled
            lidRegistration = registration
            lidObservation = Publishers.CombineLatest3(lid.$enabled, lid.$cameraIsRunning, lid.$accessoryIsAvailable)
                .sink { [weak self] enabled, running, available in
                    guard let self else { return }
                    (self.lidRegistration as? UISceneAccessoryRegistration)?.isEnabled = enabled
                    let state = ArcadeOrientationState.shared
                    state.cameraLidIsActive = enabled && running && available
                    state.updateIdleTimer()
                }
        }
        let displaySpace = scene.screen.fixedCoordinateSpace
        let sceneFrame = scene.coordinateSpace.convert(scene.coordinateSpace.bounds, to: displaySpace)
        let fillsDisplay = CameraLidDisplay.fillsDisplay(sceneFrame: sceneFrame, displayFrame: displaySpace.bounds)
        let active = ArcadeOrientationState.shared.scenePhase == .active && scene.activationState == .foregroundActive
        cameraLidIsEligible = !ArcadeAppDelegate.hingeIsClosed && active && fillsDisplay
        let waitingReason: String
        if ArcadeAppDelegate.hingeIsClosed { waitingReason = "Open Duo to use the lid display." }
        else if !active { waitingReason = "Camera paused while the app is inactive." }
        else { waitingReason = "Make 2600 Arcade full screen on the inner display." }
        lid.updateEligibility(cameraLidIsEligible, waitingReason: waitingReason)
    }

    func applyOrientationPolicy() {
        setNeedsUpdateOfSupportedInterfaceOrientations()
        guard let scene = viewIfLoaded?.window?.windowScene else { return }
        let state = ArcadeOrientationState.shared
        state.isDuo = ArcadeAppDelegate.hasHinge
        state.isClosed = ArcadeAppDelegate.hingeIsClosed
        state.updateIdleTimer()
        updateCameraLid(in: scene)
        let orientation: UIInterfaceOrientation
        if #available(iOS 26.0, *) { orientation = scene.effectiveGeometry.interfaceOrientation }
        else { orientation = scene.interfaceOrientation }
        state.interfaceOrientation = orientation
        let current = UIInterfaceOrientationMask(rawValue: 1 << orientation.rawValue)
        let matches = !ArcadeAppDelegate.orientations.intersection(current).isEmpty
        if #available(iOS 26.0, *) {
            // Never latch an old, restored sideways orientation. The native lock
            // is requested once the scene reaches its one supported orientation.
            let lock = (!ArcadeAppDelegate.hasHinge || !ArcadeAppDelegate.hingeIsClosed) && matches
            if orientationLockRequested != lock {
                orientationLockRequested = lock
                setNeedsUpdateOfPrefersInterfaceOrientationLocked()
            }
            #if DEBUG
            let diagnostic = "orientation=\(orientation.rawValue), locked=\(scene.effectiveGeometry.isInterfaceOrientationLocked), size=\(scene.coordinateSpace.bounds.size)"
            if diagnostic != lastOrientationDiagnostic {
                lastOrientationDiagnostic = diagnostic
                print("Arcade scene: \(diagnostic)")
            }
            #endif
        }
        var presented = presentedViewController
        while let controller = presented {
            controller.setNeedsUpdateOfSupportedInterfaceOrientations()
            controller.viewIfLoaded?.setNeedsLayout()
            if #available(iOS 26.0, *) { controller.setNeedsUpdateOfPrefersInterfaceOrientationLocked() }
            presented = controller.presentedViewController
        }
        if !matches {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: ArcadeAppDelegate.orientations)) { error in
                #if DEBUG
                print("Arcade scene: orientation request failed: \(error.localizedDescription)")
                #endif
            }
        }
    }
}

/// Use the SDK's hinge signal, rather than a device-name guess. Ordinary iPhones
/// retain the portrait mask declared in Info.plist, including larger Pro models.
struct HingeObserver: UIViewRepresentable {
    var onPartiallyOpenChange: (Bool) -> Void = { _ in }
    var onClosedChange: (Bool) -> Void = { _ in }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        if #available(iOS 27.1, *) {
            view.addInteraction(UIHingeInteraction { viewInteraction, update in
                // A nil update means this view temporarily left the hinge's
                // hierarchy (for example during rotation), not that the hardware
                // stopped being a Duo. Preserve the last known posture and mask.
                guard let hinge = update.hinge else { return }
                let hasHinge = true
                let partiallyOpen = hinge.status == .partiallyOpen
                let closed = hinge.status == .closed
                Task { @MainActor in
                    onPartiallyOpenChange(partiallyOpen)
                    onClosedChange(closed)
                }
                guard ArcadeAppDelegate.hasHinge != hasHinge || ArcadeAppDelegate.hingeIsClosed != closed else { return }
                ArcadeAppDelegate.hasHinge = hasHinge
                ArcadeAppDelegate.hingeIsClosed = closed
                guard let scene = viewInteraction.view?.window?.windowScene else { return }
                scene.windows.forEach {
                    ($0.rootViewController as? ArcadeHostingController)?.applyOrientationPolicy()
                }
            })
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
