import SwiftUI

/// Duo's inner scene can rotate independently of supported orientation masks.
/// Counter-rotate the arcade surface so it stays on the physical hinge axis.
@MainActor
final class ArcadeOrientationState: ObservableObject {
    static let shared = ArcadeOrientationState()
    @Published var isDuo = false
    @Published var isClosed = false
    @Published var interfaceOrientation: UIInterfaceOrientation = .portrait
    @Published var contentIsFlipped = false
    @Published var scenePhase: ScenePhase = .inactive

    var locksCabinetAxis: Bool { isDuo && !isClosed }

    var rotationDegrees: Double {
        guard locksCabinetAxis else { return 0 }
        let correction: Double
        switch interfaceOrientation {
        case .landscapeLeft: correction = 90
        case .landscapeRight: correction = -90
        case .portraitUpsideDown: return 0 // This native half-turn is permitted.
        default: correction = 0
        }
        return correction + (contentIsFlipped ? 180 : 0)
    }

    func cabinetSize(in available: CGSize) -> CGSize {
        guard locksCabinetAxis else { return available }
        return CGSize(width: min(available.width, available.height), height: max(available.width, available.height))
    }

    func deviceDidRotate(_ orientation: UIDeviceOrientation) {
        guard locksCabinetAxis else { return }
        switch orientation {
        case .portrait: contentIsFlipped = false
        case .portraitUpsideDown: contentIsFlipped = true
        default: break // Quarter-turns never change the cabinet's physical axis.
        }
    }

    func sceneDidRotate(_ orientation: UIInterfaceOrientation) {
        interfaceOrientation = orientation
        if orientation == .portrait { contentIsFlipped = false }
        if orientation == .portraitUpsideDown { contentIsFlipped = true }
    }
}

struct ArcadeRootView: View {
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
    }

    @ViewBuilder private var cabinet: some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--closed-console-preview") {
            ClosedConsoleView()
        } else {
            CabinetView()
        }
        #else
        CabinetView()
        #endif
    }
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
        // The inner display needs native full-screen sizing. Its arcade surface
        // enforces the hinge axis independently of the scene orientation.
        return hingeIsClosed ? .landscape : .all
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.orientations
    }

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Existing installs may restore a session created by the previous SwiftUI
        // lifecycle. Give that session the same window owner as fresh installs.
        sceneConnectionObserver = NotificationCenter.default.addObserver(forName: UIScene.willConnectNotification, object: nil, queue: .main) { [weak self] notification in
            MainActor.assumeIsolated {
                guard let scene = notification.object as? UIWindowScene,
                      !(scene.delegate is ArcadeSceneDelegate) else { return }
                let delegate = ArcadeSceneDelegate()
                self?.restoredSceneDelegates[scene.session.persistentIdentifier] = delegate
                scene.delegate = delegate
                delegate.connect(scene)
            }
        }
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Arcade", sessionRole: connectingSceneSession.role)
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
        let window = UIWindow(windowScene: scene)
        window.rootViewController = ArcadeHostingController(rootView: ArcadeRootView())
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
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        ArcadeOrientationState.shared.scenePhase = .background
    }

    @available(iOS 27.0, *)
    func supportedInterfaceOrientations(for windowScene: UIWindowScene) -> UIInterfaceOrientationMask {
        ArcadeAppDelegate.orientations
    }
}

@MainActor
final class ArcadeHostingController: UIHostingController<ArcadeRootView> {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { ArcadeAppDelegate.orientations }
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self, selector: #selector(deviceOrientationChanged), name: UIDevice.orientationDidChangeNotification, object: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        applyOrientationPolicy()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        UIDevice.current.endGeneratingDeviceOrientationNotifications()
    }

    @objc private func deviceOrientationChanged() {
        ArcadeOrientationState.shared.deviceDidRotate(UIDevice.current.orientation)
    }

    func applyOrientationPolicy() {
        setNeedsUpdateOfSupportedInterfaceOrientations()
        guard let scene = viewIfLoaded?.window?.windowScene else { return }
        let state = ArcadeOrientationState.shared
        state.isDuo = ArcadeAppDelegate.hasHinge
        state.isClosed = ArcadeAppDelegate.hingeIsClosed
        if #available(iOS 26.0, *) {
            state.sceneDidRotate(scene.effectiveGeometry.interfaceOrientation)
        } else {
            state.sceneDidRotate(scene.interfaceOrientation)
        }
        let current = UIInterfaceOrientationMask(rawValue: 1 << state.interfaceOrientation.rawValue)
        if ArcadeAppDelegate.orientations.intersection(current).isEmpty {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: ArcadeAppDelegate.orientations))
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
