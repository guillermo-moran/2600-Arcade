import XCTest
import SwiftUI
import AVFoundation
@testable import DuoArcade

@MainActor
private final class TestLidCameraSession: LidCameraSession {
    var authorization = AVAuthorizationStatus.notDetermined
    var accessGranted = true
    var failStart = false
    var holdStart = false
    var startGate: CheckedContinuation<Void, Never>?
    var requests = 0
    var starts = 0
    var stops = 0
    var isRunning = false

    func requestAccess() async -> Bool {
        requests += 1
        authorization = accessGranted ? .authorized : .denied
        return accessGranted
    }

    func start() async throws {
        starts += 1
        if failStart { throw NSError(domain: "LidCamera", code: 1, userInfo: [NSLocalizedDescriptionKey: "No test camera available."]) }
        if holdStart { await withCheckedContinuation { startGate = $0 } }
        isRunning = true
    }

    func stop() async { stops += 1; isRunning = false }
}

@MainActor
final class AtariEmulatorTests: XCTestCase {
    private var directory: URL!

    func testCameraLidIsOffByDefaultAndNeverRequestsCameraWithoutOptIn() async {
        let camera = TestLidCameraSession()
        let lid = CameraLidDisplay(camera: camera)
        lid.updateEligibility(true)
        await lid.waitForUpdate()
        XCTAssertFalse(lid.enabled)
        XCTAssertFalse(lid.cameraIsRunning)
        XCTAssertEqual(camera.requests, 0)
        XCTAssertEqual(camera.starts, 0)
    }

    func testCameraLidFullScreenGeometryRejectsMultitaskingAndAcceptsDisplayRotations() {
        let display = CGRect(x: 0, y: 0, width: 669, height: 951)
        XCTAssertTrue(CameraLidDisplay.fillsDisplay(sceneFrame: display, displayFrame: display))
        let rotatedSpace = CGRect(x: 0, y: 0, width: 951, height: 669)
        XCTAssertTrue(CameraLidDisplay.fillsDisplay(sceneFrame: rotatedSpace, displayFrame: rotatedSpace))
        XCTAssertFalse(CameraLidDisplay.fillsDisplay(sceneFrame: CGRect(x: 0, y: 0, width: 330, height: 951), displayFrame: display))
        XCTAssertFalse(CameraLidDisplay.fillsDisplay(sceneFrame: CGRect(x: 339, y: 0, width: 330, height: 951), displayFrame: display))
        XCTAssertFalse(CameraLidDisplay.fillsDisplay(sceneFrame: CGRect(x: 0, y: 0, width: 669, height: 475), displayFrame: display))
        XCTAssertFalse(CameraLidDisplay.fillsDisplay(sceneFrame: display.offsetBy(dx: 50, dy: 0), displayFrame: display))
        XCTAssertFalse(CameraLidDisplay.fillsDisplay(sceneFrame: .zero, displayFrame: display))
        XCTAssertFalse(CameraLidDisplay.fillsDisplay(sceneFrame: .infinite, displayFrame: display))
    }

    func testCameraLidExplainsWhichEligibilityConditionIsMissing() async {
        let camera = TestLidCameraSession()
        let lid = CameraLidDisplay(camera: camera)
        await lid.setEnabled(true)
        lid.updateEligibility(false, waitingReason: "Open Duo to use the lid display.")
        XCTAssertEqual(lid.status, "Open Duo to use the lid display.")
        lid.updateEligibility(false, waitingReason: "Make 2600 Arcade full screen on the inner display.")
        XCTAssertEqual(lid.status, "Make 2600 Arcade full screen on the inner display.")
        XCTAssertEqual(camera.requests, 0)
        XCTAssertEqual(camera.starts, 0)
        await lid.setEnabled(false)
    }

    func testCameraLidStartsOnlyWhenOpenAndActiveAndStopsOnEveryExit() async {
        let camera = TestLidCameraSession()
        let lid = CameraLidDisplay(camera: camera)
        await lid.setEnabled(true)
        XCTAssertTrue(lid.enabled)
        XCTAssertEqual(camera.requests, 0, "Closed/inactive devices must not request camera access")
        lid.updateEligibility(true)
        await lid.waitForUpdate()
        XCTAssertEqual(camera.requests, 1)
        XCTAssertTrue(camera.isRunning)
        XCTAssertTrue(lid.cameraIsRunning)
        lid.reportAccessoryAvailability(true)
        XCTAssertEqual(lid.status, "Lid display active. Camera in use.")
        for _ in 0..<2 { // Folding and leaving the active scene use the same eligibility transition.
            lid.updateEligibility(false)
            await lid.waitForUpdate()
            XCTAssertFalse(camera.isRunning)
            XCTAssertFalse(lid.cameraIsRunning)
            XCTAssertTrue(lid.enabled, "Keep the opt-in for the next foreground/open session")
            lid.updateEligibility(true)
            await lid.waitForUpdate()
            XCTAssertTrue(camera.isRunning)
        }
        await lid.setEnabled(false)
        XCTAssertFalse(camera.isRunning)
        XCTAssertFalse(lid.cameraIsRunning)
        XCTAssertEqual(camera.requests, 1)
        XCTAssertEqual(lid.status, "Camera off.")
    }

    func testCameraLidDenialAndUnavailableCameraReturnToOff() async {
        for failure in ["denied", "restricted", "no hardware"] {
            let camera = TestLidCameraSession()
            if failure == "denied" { camera.accessGranted = false }
            else if failure == "restricted" { camera.authorization = .restricted }
            else { camera.authorization = .authorized; camera.failStart = true }
            let lid = CameraLidDisplay(camera: camera)
            lid.updateEligibility(true)
            await lid.setEnabled(true)
            XCTAssertFalse(lid.enabled, failure)
            XCTAssertFalse(lid.cameraIsRunning, failure)
            XCTAssertFalse(camera.isRunning, failure)
            XCTAssertEqual(camera.starts, failure == "no hardware" ? 1 : 0)
            XCTAssertNotEqual(lid.status, "Camera off.", "Show the user why enabling failed")
        }
    }

    func testDisablingCameraLidDuringStartCannotLeaveCameraRunning() async throws {
        let camera = TestLidCameraSession()
        camera.authorization = .authorized
        camera.holdStart = true
        let lid = CameraLidDisplay(camera: camera)
        lid.updateEligibility(true)
        let enable = Task { await lid.setEnabled(true) }
        for _ in 0..<100 {
            if camera.startGate != nil { break }
            await Task.yield()
        }
        let gate = try XCTUnwrap(camera.startGate)
        let disable = Task { await lid.setEnabled(false) }
        for _ in 0..<100 {
            if !lid.enabled { break }
            await Task.yield()
        }
        XCTAssertFalse(lid.enabled)
        gate.resume()
        await enable.value
        await disable.value
        XCTAssertFalse(camera.isRunning)
        XCTAssertFalse(lid.cameraIsRunning)
        XCTAssertEqual(camera.starts, 1)
    }

    func testCameraLidPreferencePersistsButNeverStartsAtInitialization() async throws {
        let name = "CameraLidTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let camera = TestLidCameraSession()
        let lid = CameraLidDisplay(camera: camera, defaults: defaults)
        XCTAssertFalse(lid.enabled)
        await lid.setEnabled(true)
        let reopened = CameraLidDisplay(camera: camera, defaults: defaults)
        XCTAssertTrue(reopened.enabled)
        XCTAssertEqual(camera.starts, 0)
        XCTAssertEqual(camera.requests, 0)
        await reopened.setEnabled(false)
        XCTAssertFalse(CameraLidDisplay(camera: camera, defaults: defaults).enabled)
    }

    func testCameraLidMenuRequiresDisclosureBeforeRequestingCamera() async throws {
        guard #available(iOS 27.1, *) else { throw XCTSkip("Requires iOS 27.1") }
        let oldHinge = ArcadeAppDelegate.hasHinge
        defer { ArcadeAppDelegate.hasHinge = oldHinge }
        let camera = TestLidCameraSession()
        let lid = CameraLidDisplay(camera: camera)
        let model = ArcadeModel(emulator: AtariEmulator(directory: directory.appending(path: "Library")), cameraLid: lid)
        model.soundEnabled = false
        model.showCoreSettings = true
        ArcadeAppDelegate.hasHinge = false
        XCTAssertFalse(model.coreSettingsMenuSections.flatMap(\.rows).contains { $0.id == "app.cameraLid" })
        ArcadeAppDelegate.hasHinge = true
        model.refreshCoreSettingsMenu()
        model.settingsMenu.focus("app.cameraLid")
        model.jump()
        XCTAssertTrue(model.showCameraLidConsent)
        XCTAssertFalse(lid.enabled)
        XCTAssertEqual(camera.requests, 0)
        XCTAssertEqual(model.cameraLidConsentMenu.selectedID, "lid.cancel")
        model.move(0, vertical: -1)
        XCTAssertEqual(model.cameraLidConsentMenu.selectedID, "lid.enable")
        XCTAssertEqual(model.settingsMenu.selectedID, "app.cameraLid", "Consent navigation must not edit the settings behind it")
        XCTAssertTrue(model.showCoreSettings)
        model.faceButtonAction(.b)
        XCTAssertFalse(model.showCameraLidConsent)
        XCTAssertFalse(lid.enabled)
        model.move(1)
        XCTAssertTrue(model.showCameraLidConsent, "Joystick adjustment also goes through the disclosure")
        model.startPause()
        XCTAssertFalse(model.showCameraLidConsent)
        XCTAssertTrue(model.showCoreSettings)
        model.move(1)
        model.consoleSelect()
        XCTAssertFalse(model.showCameraLidConsent)
        model.move(1)
        model.faceButtonAction(.x) // Cancel is selected by default.
        XCTAssertFalse(model.showCameraLidConsent)
        XCTAssertFalse(lid.enabled)
        model.move(1)
        model.move(0, vertical: -1)
        model.faceButtonAction(.a)
        for _ in 0..<100 {
            if lid.enabled { break }
            await Task.yield()
        }
        await lid.waitForUpdate()
        XCTAssertTrue(lid.enabled, "Only the explicit Enable action grants the opt-in")
        XCTAssertFalse(model.showCameraLidConsent)
        XCTAssertEqual(camera.requests, 0, "Capture still waits until Duo is open and active")
        await lid.setEnabled(false)
    }

    func testCameraAccessoryHasAnIsolatedSceneAndLandscapeLid() throws {
        guard #available(iOS 27.1, *) else { throw XCTSkip("Requires iOS 27.1") }
        let accessory = ArcadeAppDelegate.configuration(for: .windowCameraCaptureAccessory)
        XCTAssertTrue(accessory.delegateClass === CameraLidSceneDelegate.self)
        let main = ArcadeAppDelegate.configuration(for: .windowApplication)
        XCTAssertTrue(main.delegateClass === ArcadeSceneDelegate.self)
        XCTAssertNotEqual(main.name, accessory.name)
    }

    func testDuoRuntimeKeepsCabinetOnTallAxisAndFillsScene() async throws {
        guard #available(iOS 27.1, *) else { throw XCTSkip("Requires iOS 27.1") }
        for _ in 0..<20 {
            if ArcadeAppDelegate.hasHinge { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard ArcadeAppDelegate.hasHinge, !ArcadeAppDelegate.hingeIsClosed else {
            throw XCTSkip("Requires an open Duo simulator")
        }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { scene in
            scene.windows.contains { $0.isKeyWindow }
        })
        let controller = try XCTUnwrap(scene.keyWindow?.rootViewController as? ArcadeHostingController)
        controller.applyOrientationPolicy()
        for _ in 0..<30 {
            if scene.effectiveGeometry.isInterfaceOrientationLocked { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertTrue(scene.effectiveGeometry.isInterfaceOrientationLocked)
        XCTAssertTrue(controller.prefersInterfaceOrientationLocked)
        XCTAssertTrue(controller.cameraLidIsEligible, "A full-screen, active, open iOS Duo must reach camera startup without relying on the Mac Catalyst-only isFullScreen property")
        let camera = TestLidCameraSession()
        let lid = CameraLidDisplay(camera: camera)
        lid.updateEligibility(controller.cameraLidIsEligible)
        await lid.setEnabled(true)
        XCTAssertEqual(camera.requests, 1)
        XCTAssertTrue(camera.isRunning, "Exercise the capture path with the actual iOS scene eligibility")
        await lid.setEnabled(false)
        let available = scene.effectiveGeometry.coordinateSpace.bounds.size
        XCTAssertEqual(controller.view.bounds.size, available, "No narrow compatibility viewport")
        let cabinet = ArcadeOrientationState.shared.cabinetSize(in: available)
        XCTAssertEqual(cabinet, CGSize(width: min(available.width, available.height), height: max(available.width, available.height)))
        XCTAssertTrue(controller.view.transform.isIdentity)
    }

    func testCabinetScreenStaysOnTheSamePhysicalHalfThroughEverySceneRotation() {
        let state = ArcadeOrientationState()
        state.isDuo = true
        let poses: [(UIInterfaceOrientation, CGPoint)] = [
            (.landscapeLeft, CGPoint(x: -1, y: 0)), // The user's landscape screenshot.
            (.landscapeRight, CGPoint(x: 1, y: 0)),
            (.portrait, CGPoint(x: 0, y: 1)),
            (.portraitUpsideDown, CGPoint(x: 0, y: -1))
        ]
        for (orientation, expectedScreenEdge) in poses {
            state.interfaceOrientation = orientation
            let rotation = CGAffineTransform(rotationAngle: state.rotationDegrees * .pi / 180)
            let screenEdge = CGPoint(x: 0, y: -1).applying(rotation)
            XCTAssertEqual(screenEdge.x, expectedScreenEdge.x, accuracy: 0.0001)
            XCTAssertEqual(screenEdge.y, expectedScreenEdge.y, accuracy: 0.0001)
        }
        state.interfaceOrientation = .landscapeLeft
        state.isClosed = true
        XCTAssertEqual(state.rotationDegrees, 0)
        state.isClosed = false
        state.isDuo = false
        XCTAssertEqual(state.rotationDegrees, 0)
    }

    func testCameraConsentStaysInsideTheCabinetInsteadOfPresentingAPopover() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.keyWindow != nil })
        let window = try XCTUnwrap(scene.keyWindow)
        let original = window.rootViewController
        let camera = TestLidCameraSession()
        let lid = CameraLidDisplay(camera: camera)
        let model = ArcadeModel(emulator: AtariEmulator(directory: directory.appending(path: "Library")), cameraLid: lid)
        model.showCoreSettings = true
        model.showCameraLidConsent = true
        let host = ArcadeHostingController(rootView: ArcadeRootView(model: model))
        window.rootViewController = host
        defer {
            model.cancelCameraLidConsent()
            window.rootViewController = original
        }
        try await Task.sleep(for: .milliseconds(200))
        host.view.layoutIfNeeded()
        XCTAssertNil(host.presentedViewController, "No system popover can rotate or clip independently of the cabinet")
        XCTAssertTrue(model.showCameraLidConsent)
        XCTAssertEqual(camera.requests, 0)
    }

    func testLidKeepAwakeOnlyAppliesToAnActiveClosedDuo() {
        let previous = UIApplication.shared.isIdleTimerDisabled
        defer { UIApplication.shared.isIdleTimerDisabled = previous }
        let state = ArcadeOrientationState()
        state.scenePhase = .active
        state.isClosed = true
        XCTAssertFalse(state.keepsLidAwake, "Ordinary phones keep their normal idle policy")
        state.isDuo = true
        state.updateIdleTimer()
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
        for phase in [ScenePhase.inactive, .background] {
            state.scenePhase = phase
            state.updateIdleTimer()
            XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
        }
        state.scenePhase = .active
        state.isClosed = false
        XCTAssertFalse(state.keepsLidAwake)
        state.cameraLidIsActive = true
        XCTAssertTrue(state.keepsLidAwake)
        state.scenePhase = .background
        XCTAssertFalse(state.keepsLidAwake)
    }

    func testROMImporterCompletionUsesTheSharedLibraryAndIgnoresCancellation() async throws {
        let emulator = AtariEmulator(directory: directory.appending(path: "Library"))
        let model = ArcadeModel(emulator: emulator)
        model.soundEnabled = false
        model.importingROM = true
        await model.finishROMImport(.failure(NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)))
        XCTAssertFalse(model.importingROM)
        XCTAssertNil(emulator.errorMessage)
        let source = directory.appending(path: "Import.a26")
        try diagnosticData().write(to: source)
        model.importingROM = true
        await model.finishROMImport(.success(source))
        XCTAssertEqual(emulator.cartridges.count, 1)
        XCTAssertEqual(model.librarySelectionIndex, 1)
        XCTAssertTrue(model.showGames)
        XCTAssertFalse(model.playing)
        XCTAssertFalse(model.importingROM)
    }

    func testNativeFilePickerSharesTheCabinetSceneOrientation() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { scene in scene.windows.contains { $0.isKeyWindow } })
        let window = try XCTUnwrap(scene.keyWindow)
        let original = window.rootViewController
        let emulator = AtariEmulator(directory: directory.appending(path: "Library"))
        let model = ArcadeModel(emulator: emulator)
        let host = ArcadeHostingController(rootView: ArcadeRootView(model: model))
        window.rootViewController = host
        defer {
            model.importingROM = false
            host.dismiss(animated: false)
            window.rootViewController = original
        }
        try await Task.sleep(for: .milliseconds(300))
        let orientationBeforeImport = scene.interfaceOrientation
        model.importingROM = true
        for _ in 0..<40 {
            if host.presentedViewController != nil { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let presented = try XCTUnwrap(host.presentedViewController)
        try await Task.sleep(for: .milliseconds(500))
        func findPicker(_ controller: UIViewController) -> UIDocumentPickerViewController? {
            if let picker = controller as? UIDocumentPickerViewController { return picker }
            for child in controller.children {
                if let found = findPicker(child) { return found }
            }
            return nil
        }
        let picker = try XCTUnwrap(findPicker(presented))
        XCTAssertTrue(picker.view.window === window)
        XCTAssertEqual(scene.interfaceOrientation, orientationBeforeImport)
        let state = ArcadeOrientationState.shared
        let expectedTransform = CGAffineTransform(rotationAngle: state.rotationDegrees * .pi / 180)
        let origin = picker.view.convert(CGPoint.zero, to: window)
        let right = picker.view.convert(CGPoint(x: 1, y: 0), to: window)
        XCTAssertEqual(right.x - origin.x, expectedTransform.a, accuracy: 0.001)
        XCTAssertEqual(right.y - origin.y, expectedTransform.b, accuracy: 0.001)
        if state.locksCabinetAxis {
            XCTAssertEqual(picker.view.bounds.size, state.cabinetSize(in: window.bounds.size))
        }
        model.importingROM = false
        for _ in 0..<30 {
            if host.presentedViewController == nil { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertNil(host.presentedViewController)
    }

    func testNativeSceneSupportsFullSizeDuoWhilePhonesStayPortrait() {
        let previousHinge = ArcadeAppDelegate.hasHinge
        let previousClosed = ArcadeAppDelegate.hingeIsClosed
        defer {
            ArcadeAppDelegate.hasHinge = previousHinge
            ArcadeAppDelegate.hingeIsClosed = previousClosed
        }
        let controller = ArcadeHostingController(rootView: ArcadeRootView())
        ArcadeAppDelegate.hasHinge = false
        ArcadeAppDelegate.hingeIsClosed = false
        XCTAssertEqual(controller.supportedInterfaceOrientations, .portrait)
        ArcadeAppDelegate.hasHinge = true
        XCTAssertEqual(controller.supportedInterfaceOrientations, .all)
        XCTAssertEqual(controller.preferredInterfaceOrientationForPresentation, ArcadeOrientationState.shared.interfaceOrientation)
        ArcadeAppDelegate.hingeIsClosed = true
        XCTAssertEqual(controller.supportedInterfaceOrientations, .landscape)
    }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        DA2600Shutdown()
        try FileManager.default.removeItem(at: directory)
    }

    private func diagnosticData() throws -> Data {
        let bundle = Bundle(for: ArcadeAppDelegate.self)
        return try Data(contentsOf: XCTUnwrap(bundle.url(forResource: "DuoColorTest", withExtension: "a26")))
    }

    private func coreState() throws -> Data {
        let count = DA2600StateSize()
        var data = Data(count: count)
        XCTAssertFalse(data.isEmpty)
        XCTAssertTrue(data.withUnsafeMutableBytes { DA2600SaveState($0.bindMemory(to: UInt8.self).baseAddress, count) })
        return data
    }

    private func manualStateFile(in library: URL) throws -> URL {
        try XCTUnwrap(FileManager.default.contentsOfDirectory(at: library.appending(path: "SaveStates"), includingPropertiesForKeys: nil).first { $0.lastPathComponent.hasSuffix("-manual.json") })
    }

    func testStatesRestoreExactMachineAndAutoResumeAfterRelaunch() async throws {
        let library = directory.appending(path: "Library")
        let source = directory.appending(path: "Saved.a26")
        try diagnosticData().write(to: source)
        let emulator = AtariEmulator(directory: library)
        await emulator.importROM(from: source)
        let cartridge = try XCTUnwrap(emulator.cartridges.first)
        XCTAssertTrue(emulator.saveState())
        let manual = try coreState()
        let manualFrame = emulator.frameCount
        let savedPreview = emulator.image?.pngData().flatMap { UIImage(data: $0)?.pngData() }
        emulator.isRunning = true
        emulator.fire(true, source: "test")
        emulator.advance(1)
        emulator.advance(1.1)
        emulator.isRunning = false // Writes a distinct automatic checkpoint.
        XCTAssertGreaterThan(emulator.frameCount, manualFrame)
        let automatic = try coreState()
        let automaticFrame = emulator.frameCount
        XCTAssertNotEqual(automatic, manual)
        XCTAssertTrue(emulator.loadState())
        XCTAssertEqual(try coreState(), manual)
        XCTAssertEqual(emulator.frameCount, manualFrame)
        XCTAssertEqual(emulator.image?.pngData(), savedPreview)
        XCTAssertFalse(emulator.isRunning)
        DA2600Shutdown()
        let reopened = AtariEmulator(directory: library)
        reopened.open(cartridge)
        XCTAssertNil(reopened.errorMessage)
        XCTAssertTrue(reopened.hasManualSave)
        XCTAssertEqual(reopened.frameCount, automaticFrame, "Resume uses the newest checkpoint, while manual loading remains independent")
        XCTAssertEqual(try coreState(), automatic)
        XCTAssertTrue(reopened.loadState())
        XCTAssertEqual(try coreState(), manual, "The manual checkpoint survives autosaves and relaunch")
    }

    func testDamagedWrongGameAndWrongVersionStatesPreserveCurrentProgress() async throws {
        let library = directory.appending(path: "Library")
        let source = directory.appending(path: "Valid.a26")
        try diagnosticData().write(to: source)
        let emulator = AtariEmulator(directory: library)
        await emulator.importROM(from: source)
        XCTAssertTrue(emulator.saveState())
        let url = try manualStateFile(in: library)
        let originalFile = try Data(contentsOf: url)
        let original = try XCTUnwrap(JSONSerialization.jsonObject(with: originalFile) as? [String: Any])
        for (key, badValue) in [("romSHA256", "other-game"), ("core", "other-core"), ("payloadSHA256", "damaged"), ("payload", Data([1, 2, 3]).base64EncodedString())] {
            var damaged = original
            damaged[key] = badValue
            try JSONSerialization.data(withJSONObject: damaged).write(to: url, options: .atomic)
            let before = try coreState()
            XCTAssertFalse(emulator.loadState(), key)
            XCTAssertNotNil(emulator.errorMessage)
            XCTAssertEqual(try coreState(), before)
            emulator.errorMessage = nil
        }
        // Also exercise the bridge's rollback after a core-level rejection.
        let before = try coreState()
        var invalid = before
        invalid[4] ^= 0xff // Invalid serialized header; no Swift checksum involved.
        XCTAssertFalse(invalid.withUnsafeBytes { DA2600LoadState($0.bindMemory(to: UInt8.self).baseAddress, invalid.count) })
        XCTAssertEqual(try coreState(), before)
        try originalFile.write(to: url, options: .atomic)
        XCTAssertTrue(emulator.loadState())
    }

    func testStatesAreIsolatedPerROMAndMenuActionsUseCabinetControls() async throws {
        let library = directory.appending(path: "Library")
        let source = directory.appending(path: "First.a26")
        let rom = try diagnosticData()
        try rom.write(to: source)
        let emulator = AtariEmulator(directory: library)
        await emulator.importROM(from: source)
        let model = ArcadeModel(emulator: emulator)
        model.soundEnabled = false
        model.libraryIndex = model.settingsLibraryIndex
        model.jump()
        XCTAssertEqual(model.settingsMenu.selectedID, "game.resume")
        model.move(0, vertical: 1)
        model.move(0)
        XCTAssertEqual(model.settingsMenu.selectedID, "game.save")
        model.jump()
        XCTAssertTrue(emulator.hasManualSave)
        model.move(0, vertical: 1)
        model.move(0)
        XCTAssertEqual(model.settingsMenu.selectedID, "game.load")
        model.jump()
        XCTAssertTrue(model.playing)
        XCTAssertFalse(model.showCoreSettings)
        XCTAssertFalse(model.showGames)
        model.playing = false
        var otherROM = rom
        otherROM[1000] ^= 1
        let otherSource = directory.appending(path: "Other.a26")
        try otherROM.write(to: otherSource)
        await emulator.importROM(from: otherSource)
        XCTAssertFalse(emulator.hasManualSave, "Another ROM must never inherit the first game's manual checkpoint")
        XCTAssertEqual(emulator.frameCount, 3)
        XCTAssertFalse(emulator.loadState())
    }

    func testLicensesMenuOpensAndCabinetButtonsReturnWithoutEditingSettings() {
        let emulator = AtariEmulator(directory: directory.appending(path: "Library"))
        let model = ArcadeModel(emulator: emulator)
        model.soundEnabled = false
        model.libraryIndex = model.settingsLibraryIndex
        model.jump()
        model.settingsMenu.focus("app.licenses")
        model.jump()
        XCTAssertTrue(model.showLicenses)
        let settings = emulator.coreSettings
        model.move(1)
        model.tick()
        model.jump()
        XCTAssertTrue(model.showLicenses)
        XCTAssertEqual(emulator.coreSettings, settings)
        model.secondaryAction()
        XCTAssertFalse(model.showLicenses)
        XCTAssertTrue(model.showCoreSettings)
        model.startPause()
        XCTAssertTrue(model.showGames)
    }

    func testFaceButtonsAreFireAndSelectReachesTheAtariSelectSwitch() throws {
        let emulator = AtariEmulator(directory: directory.appending(path: "Library"))
        let model = ArcadeModel(emulator: emulator)
        model.soundEnabled = false
        model.loadDiagnostic()
        model.playing = false
        XCTAssertTrue(emulator.saveState())
        func expected(_ inputs: [UInt16]) throws -> Data {
            XCTAssertTrue(emulator.loadState())
            for input in inputs { DA2600SetInput(input); XCTAssertTrue(DA2600Run()) }
            return try coreState()
        }
        let fire = try expected([1])
        let released = try expected([1, 0])
        let select = try expected([1 << 2])
        for button in ArcadeFaceButton.allCases {
            XCTAssertTrue(emulator.loadState())
            model.resumeLoadedGame()
            model.faceButtonHeld(button, pressed: true)
            let frameTime = 1 / DA2600FrameRate() + 0.000001
            emulator.advance(0)
            emulator.advance(frameTime)
            XCTAssertEqual(try coreState(), fire, "\(button.rawValue) must send FIRE")
            model.faceButtonHeld(button, pressed: false)
            model.faceButtonAction(button)
            emulator.advance(frameTime * 2)
            XCTAssertEqual(try coreState(), released, "Releasing \(button.rawValue) must not send SELECT or RESET")
            model.playing = false
        }
        XCTAssertTrue(emulator.loadState())
        model.resumeLoadedGame()
        model.consoleSelect()
        emulator.advance(0)
        emulator.advance(1 / DA2600FrameRate() + 0.000001)
        XCTAssertEqual(try coreState(), select, "The SELECT utility button must send the real Atari SELECT input")
        XCTAssertFalse(model.showGames)
        XCTAssertFalse(model.showPauseMenu)
        model.playing = false
    }

    func testStartPausesAndResetOnlyRunsFromOnScreenPauseMenu() throws {
        let emulator = AtariEmulator(directory: directory.appending(path: "Library"))
        let model = ArcadeModel(emulator: emulator)
        model.soundEnabled = false
        model.loadDiagnostic()
        model.playing = false
        XCTAssertTrue(emulator.saveState())
        DA2600SetInput(1 << 3)
        XCTAssertTrue(DA2600Run())
        let reset = try coreState()
        XCTAssertTrue(emulator.loadState())
        model.resumeLoadedGame()
        let baseline = try coreState()
        model.resetCurrentGame()
        XCTAssertEqual(try coreState(), baseline, "Reset is unavailable outside its on-screen menu")
        model.startPause()
        XCTAssertTrue(model.showPauseMenu)
        XCTAssertFalse(model.playing)
        let count = emulator.frameCount
        model.faceButtonHeld(.x, pressed: true)
        emulator.advance(1)
        emulator.advance(2)
        XCTAssertEqual(emulator.frameCount, count)
        model.move(0, vertical: 1)
        model.move(0)
        XCTAssertEqual(model.pauseMenu.selectedID, "pause.reset")
        model.move(1)
        for _ in 0..<30 { model.tick() }
        XCTAssertTrue(model.showPauseMenu, "Holding a direction must not activate Reset")
        model.move(0)
        model.faceButtonAction(.x)
        XCTAssertFalse(model.showPauseMenu)
        XCTAssertTrue(model.playing)
        emulator.advance(0)
        emulator.advance(1 / DA2600FrameRate() + 0.000001)
        XCTAssertEqual(try coreState(), reset)
        model.playing = false
    }

    func testPauseMenuOpensSettingsAndLibraryWithJoystickAndButtons() {
        let emulator = AtariEmulator(directory: directory.appending(path: "Library"))
        let model = ArcadeModel(emulator: emulator)
        model.soundEnabled = false
        model.loadDiagnostic()
        model.startPause()
        model.pauseMenu.focus("pause.settings")
        model.faceButtonAction(.a)
        XCTAssertTrue(model.showCoreSettings)
        XCTAssertFalse(model.showPauseMenu)
        model.faceButtonAction(.y)
        XCTAssertFalse(model.showCoreSettings)
        XCTAssertTrue(model.showPauseMenu, "Y mirrors B and returns to the pause menu")
        XCTAssertFalse(model.playing)
        model.pauseMenu.focus("pause.library")
        model.faceButtonAction(.x)
        XCTAssertTrue(model.showGames)
        XCTAssertFalse(model.showPauseMenu)
        XCTAssertFalse(model.playing)
    }

    func testReleasingHeldFireAfterStartDoesNotActivatePauseMenu() {
        let emulator = AtariEmulator(directory: directory.appending(path: "Library"))
        let model = ArcadeModel(emulator: emulator)
        model.soundEnabled = false
        model.loadDiagnostic()
        model.faceButtonHeld(.a, pressed: true)
        model.startPause()
        model.faceButtonHeld(.a, pressed: false)
        model.faceButtonAction(.a)
        XCTAssertTrue(model.showPauseMenu)
        XCTAssertFalse(model.playing)
        model.faceButtonHeld(.a, pressed: true)
        model.faceButtonHeld(.a, pressed: false)
        model.faceButtonAction(.a)
        XCTAssertFalse(model.showPauseMenu)
        XCTAssertTrue(model.playing, "A new press selects Resume")
        model.playing = false
    }

    func testImportPersistsCartridgeAndCanReopen() async throws {
        let source = directory.appending(path: "My Test.bin")
        try diagnosticData().write(to: source)
        let library = directory.appending(path: "Library")
        let emulator = AtariEmulator(directory: library)
        await emulator.importROM(from: source)
        XCTAssertNil(emulator.errorMessage)
        XCTAssertEqual(emulator.loadedName, "My Test")
        XCTAssertNotNil(emulator.image)
        XCTAssertEqual(emulator.cartridges.count, 1)
        let stored = try XCTUnwrap(emulator.cartridges.first)
        XCTAssertEqual(emulator.loadedCartridgeID, stored.id)
        XCTAssertFalse(emulator.isRunning, "Import adds to the library without starting playback")
        XCTAssertEqual(try Data(contentsOf: library.appending(path: stored.fileName)), try diagnosticData())

        let reopened = AtariEmulator(directory: library)
        XCTAssertEqual(reopened.cartridges.count, 1)
        reopened.open(stored)
        XCTAssertNil(reopened.errorMessage)
        XCTAssertNotNil(reopened.image)
        XCTAssertEqual(reopened.loadedCartridgeID, stored.id)
    }

    private func archiveFixture(_ name: String) throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: nil, subdirectory: "ArchiveFixtures"))
    }

    func testImportCompressedZIPAndRARThroughLibrary() async throws {
        let library = directory.appending(path: "Library")
        let emulator = AtariEmulator(directory: library)
        let model = ArcadeModel(emulator: emulator)
        let expectedData = try diagnosticData()

        // Both fixtures compress the original diagnostic ROM. The ZIP also has
        // cover art, a double extension, macOS metadata and a symbolic link.
        await model.finishROMImport(.success(try archiveFixture("collection.zip")))
        XCTAssertNil(emulator.errorMessage)
        XCTAssertEqual(emulator.cartridges.map(\.name), ["First", "Second"])
        XCTAssertEqual(model.librarySelectionIndex, 2)
        await model.finishROMImport(.success(try archiveFixture("diagnostic.rar")))
        XCTAssertNil(emulator.errorMessage)
        XCTAssertEqual(model.librarySelectionIndex, 3)
        XCTAssertEqual(emulator.loadedName, "ColorTest")
        XCTAssertFalse(emulator.isRunning)

        let reopened = AtariEmulator(directory: library)
        XCTAssertEqual(reopened.cartridges.map(\.name), ["First", "Second", "ColorTest"])
        for cartridge in reopened.cartridges {
            XCTAssertEqual(try Data(contentsOf: library.appending(path: cartridge.fileName)), expectedData)
        }
    }

    func testArchiveRequiresValidInnerExtensionAndUnpackedSize() async throws {
        let library = directory.appending(path: "Library")
        let emulator = AtariEmulator(directory: library)
        await emulator.importROM(from: try archiveFixture("diagnostic.rar"))
        let original = try XCTUnwrap(emulator.cartridges.first)
        let index = library.appending(path: "library.json")
        let before = try Data(contentsOf: index)
        for (fixture, message) in [("unsupported.zip", "no .a26 or .bin"),
                                   ("unsupported.rar", "no .a26 or .bin"),
                                   ("oversized.zip", "512 KB")] {
            await emulator.importROM(from: try archiveFixture(fixture))
            XCTAssertTrue(emulator.errorMessage?.contains(message) == true, "\(fixture): \(emulator.errorMessage ?? "no error")")
            XCTAssertEqual(emulator.cartridges.map(\.id), [original.id])
            XCTAssertEqual(try Data(contentsOf: index), before)
            XCTAssertEqual(emulator.loadedCartridgeID, original.id)
        }
    }

    func testInvalidImportsDoNotEnterLibrary() async throws {
        let emulator = AtariEmulator(directory: directory.appending(path: "Library"))
        for (name, count) in [("tiny.bin", 8), ("large.a26", 524289), ("archive.zip", 4096)] {
            let source = directory.appending(path: name)
            try Data(repeating: 0, count: count).write(to: source)
            await emulator.importROM(from: source)
            XCTAssertNotNil(emulator.errorMessage)
            XCTAssertTrue(emulator.cartridges.isEmpty)
            XCTAssertNil(emulator.loadedName)
        }
    }

    func testClockAdvancesAndPauseFreezesFrames() async throws {
        let source = directory.appending(path: "Clock.a26")
        try diagnosticData().write(to: source)
        let emulator = AtariEmulator(directory: directory.appending(path: "Library"))
        emulator.muted = true
        await emulator.importROM(from: source)
        let initialCount = emulator.frameCount
        emulator.isRunning = true
        // Feed the same clock callback deterministically; vsync delivery is suspended
        // when Simulator's host window is locked or not presenting the test scene.
        emulator.advance(1)
        emulator.advance(1.1)
        XCTAssertGreaterThan(emulator.frameCount, initialCount)
        emulator.fire(true, source: "A")
        emulator.move(x: 1, y: -1)
        emulator.consoleSelect()
        emulator.consoleReset()
        emulator.isRunning = false
        let pausedCount = emulator.frameCount
        emulator.advance(1.2)
        XCTAssertEqual(emulator.frameCount, pausedCount)
        XCTAssertFalse(emulator.isRunning)
        emulator.isRunning = true
        emulator.advance(2)
        emulator.advance(2.1)
        XCTAssertGreaterThan(emulator.frameCount, pausedCount)
        emulator.isRunning = false
    }

    func testJoystickCarouselWrapsRepeatsAndStopsAtNeutral() async throws {
        let emulator = AtariEmulator(directory: directory.appending(path: "Library"))
        for name in ["First", "Second"] {
            let source = directory.appending(path: name + ".a26")
            try diagnosticData().write(to: source)
            await emulator.importROM(from: source)
        }
        let model = ArcadeModel(emulator: emulator)
        model.soundEnabled = false
        model.move(1)
        XCTAssertEqual(model.librarySelectionIndex, 1)
        let renderer = ImageRenderer(content: AtariScreen(model: model, emulator: emulator).frame(width: 500, height: 430))
        renderer.scale = 2
        let snapshot = XCTAttachment(image: try XCTUnwrap(renderer.uiImage))
        snapshot.name = "Centered carousel with cropped neighbors"
        snapshot.lifetime = .keepAlways
        add(snapshot)
        model.move(1)
        XCTAssertEqual(model.librarySelectionIndex, 1, "Repeated drag events must not skip games")
        for _ in 0..<12 { model.tick() }
        XCTAssertEqual(model.librarySelectionIndex, 2, "Holding right repeats after an initial delay")
        model.move(0)
        for _ in 0..<30 { model.tick() }
        XCTAssertEqual(model.librarySelectionIndex, 2, "Releasing the stick stops cycling")
        model.move(1)
        XCTAssertEqual(model.librarySelectionIndex, model.settingsLibraryIndex)
        model.move(0)
        model.move(1)
        XCTAssertEqual(model.librarySelectionIndex, 0, "Last game wraps to Import")
        model.move(0)
        model.move(-1)
        XCTAssertEqual(model.librarySelectionIndex, model.settingsLibraryIndex, "Import wraps left to Settings")
        model.move(0)
        model.move(-1)
        XCTAssertEqual(model.librarySelectionIndex, 2, "Import wraps left to the last game")
        model.move(0)
        model.faceButtonAction(.y)
        XCTAssertEqual(emulator.loadedCartridgeID, emulator.cartridges[1].id)
        XCTAssertFalse(model.showGames)
        XCTAssertTrue(model.playing)
        model.playing = false
    }

    func testEveryCabinetButtonSelectsImportInLibrary() {
        let actions: [(ArcadeModel) -> Void] = [
            { $0.faceButtonAction(.a) }, { $0.faceButtonAction(.b) },
            { $0.faceButtonAction(.x) }, { $0.faceButtonAction(.y) },
            { $0.consoleSelect() }, { $0.startPause() }
        ]
        for action in actions {
            let emulator = AtariEmulator(directory: directory.appending(path: UUID().uuidString))
            let model = ArcadeModel(emulator: emulator)
            model.soundEnabled = false
            action(model)
            XCTAssertTrue(model.importingROM)
            XCTAssertTrue(model.showGames)
            XCTAssertFalse(model.playing)
            model.move(1)
            XCTAssertEqual(model.librarySelectionIndex, 0, "Do not navigate behind the file picker")
        }
    }

    func testCartridgeStartResumesLatestAndPickerLoadsTheHighlightedROMsChosenState() async throws {
        let library = directory.appending(path: "Library")
        let emulator = AtariEmulator(directory: library)
        let source = directory.appending(path: "Checkpoint.a26")
        let rom = try diagnosticData()
        try rom.write(to: source)
        await emulator.importROM(from: source)
        let selected = try XCTUnwrap(emulator.cartridges.first)
        XCTAssertTrue(emulator.saveState())
        let manualFrame = emulator.frameCount
        emulator.isRunning = true
        emulator.advance(1)
        emulator.advance(1.1)
        emulator.isRunning = false
        let autoFrame = emulator.frameCount
        XCTAssertGreaterThan(autoFrame, manualFrame)
        let other = directory.appending(path: "Other.bin")
        var otherROM = rom
        otherROM[1000] ^= 1
        try otherROM.write(to: other)
        await emulator.importROM(from: other)

        let model = ArcadeModel(emulator: emulator)
        model.soundEnabled = false
        model.libraryIndex = 1
        model.faceButtonHeld(.a, pressed: true)
        model.startPause()
        model.faceButtonHeld(.a, pressed: false)
        model.faceButtonAction(.a)
        XCTAssertFalse(model.playing)
        XCTAssertEqual(model.cartridgeMenuControls.selectedID, "start")
        XCTAssertNotEqual(emulator.loadedCartridgeID, selected.id)
        model.faceButtonAction(.x)
        XCTAssertTrue(model.playing)
        XCTAssertEqual(emulator.loadedCartridgeID, selected.id)
        XCTAssertEqual(emulator.frameCount, autoFrame)
        model.openGameLibrary()

        emulator.open(try XCTUnwrap(emulator.cartridges.last))
        model.startPause()
        model.move(0, vertical: 1)
        model.faceButtonAction(.a)
        let saves = try XCTUnwrap(model.cartridgeMenu?.saves)
        XCTAssertEqual(saves.map(\.slot), [.automatic, .manual])
        XCTAssertEqual(model.cartridgeMenuControls.selectedID, "automatic")
        XCTAssertNotEqual(emulator.loadedCartridgeID, selected.id, "Browsing saves must not switch cartridges")
        XCTAssertEqual(model.librarySelectionIndex, 1)
        model.move(0, vertical: 1)
        model.faceButtonAction(.x)
        XCTAssertTrue(model.playing)
        XCTAssertNil(model.cartridgeMenu)
        XCTAssertEqual(emulator.loadedCartridgeID, selected.id)
        XCTAssertEqual(emulator.frameCount, manualFrame)
        model.playing = false
    }

    func testCartridgeMenuWithoutSavesAndConfirmedDeletionOfOnlyLibraryCopy() async throws {
        let library = directory.appending(path: "Library")
        let source = directory.appending(path: "Original.bin")
        try diagnosticData().write(to: source)
        let emulator = AtariEmulator(directory: library)
        await emulator.importROM(from: source)
        let cartridge = try XCTUnwrap(emulator.cartridges.first)
        let model = ArcadeModel(emulator: emulator)
        model.soundEnabled = false
        model.libraryIndex = 1
        model.startPause()
        model.move(0, vertical: 1)
        model.jump()
        XCTAssertEqual(model.cartridgeMenu?.page, .saves)
        XCTAssertTrue(try XCTUnwrap(model.cartridgeMenu?.saves).isEmpty)
        XCTAssertEqual(model.cartridgeMenuControls.selectedID, "back")
        model.faceButtonAction(.y)
        XCTAssertEqual(model.cartridgeMenuControls.selectedID, "saves")
        model.startPause() // Back to the same ROM.
        XCTAssertEqual(model.librarySelectionIndex, 1)
        model.startPause()
        model.jump()
        XCTAssertTrue(model.playing, "Start must also work for a game without any state")
        XCTAssertTrue(emulator.saveState())
        model.openGameLibrary()
        model.startPause()
        model.cartridgeMenuControls.focus("delete")
        model.jump()
        XCTAssertEqual(model.cartridgeMenuControls.selectedID, "back")
        model.jump() // The default action cancels deletion.
        XCTAssertEqual(emulator.cartridges.count, 1)
        XCTAssertEqual(model.cartridgeMenuControls.selectedID, "delete")
        model.jump()
        model.move(0, vertical: 1)
        model.jump()
        XCTAssertNil(model.cartridgeMenu)
        XCTAssertTrue(model.showGames)
        XCTAssertEqual(model.librarySelectionIndex, 0)
        XCTAssertNil(emulator.loadedName)
        XCTAssertNil(emulator.loadedCartridgeID)
        XCTAssertFalse(FileManager.default.fileExists(atPath: library.appending(path: cartridge.fileName).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        let reopened = AtariEmulator(directory: library)
        XCTAssertTrue(reopened.cartridges.isEmpty)
        await reopened.importROM(from: source)
        let imported = try XCTUnwrap(reopened.cartridges.first)
        XCTAssertEqual(Set(try reopened.availableSaves(for: imported).map(\.slot)), [.manual, .automatic])
    }

    func testSettingsOpensInsideDisplayAndBlocksCarouselInput() {
        let emulator = AtariEmulator(directory: directory.appending(path: "Library"))
        let model = ArcadeModel(emulator: emulator)
        model.soundEnabled = false
        model.libraryIndex = model.settingsLibraryIndex
        model.jump()
        XCTAssertTrue(model.showCoreSettings)
        XCTAssertFalse(model.playing)
        XCTAssertFalse(model.importingROM)
        model.move(1)
        for _ in 0..<30 { model.tick() }
        XCTAssertEqual(model.librarySelectionIndex, model.settingsLibraryIndex)
        model.faceButtonAction(.x)
        XCTAssertFalse(model.playing)
        model.startPause()
        XCTAssertFalse(model.showCoreSettings)
        XCTAssertTrue(model.showGames)
    }

    func testCoreSettingsPersistValidateAndApplyPaletteWithoutReload() async throws {
        let library = directory.appending(path: "Library")
        let emulator = AtariEmulator(directory: library)
        XCTAssertEqual(emulator.coreOptions.count, 6)
        let source = directory.appending(path: "Settings.a26")
        try diagnosticData().write(to: source)
        await emulator.importROM(from: source)
        let cartridge = try XCTUnwrap(emulator.cartridges.first)
        for _ in 0..<120 { XCTAssertTrue(DA2600Run()) }
        func video() throws -> Data {
            Data(bytes: try XCTUnwrap(DA2600Pixels()), count: Int(DA2600Width() * DA2600Height()) * 4)
        }
        let standardFrame = try video()
        XCTAssertTrue(emulator.setCoreOption("stella2014_palette", value: "z26"))
        XCTAssertTrue(DA2600Run())
        XCTAssertNotEqual(try video(), standardFrame, "The core must consume live option updates")
        XCTAssertEqual(emulator.loadedCartridgeID, cartridge.id)
        XCTAssertFalse(emulator.coreReloadNeeded)
        XCTAssertFalse(emulator.setCoreOption("stella2014_palette", value: "invalid"))
        XCTAssertFalse(emulator.setCoreOption("not_an_option", value: "enabled"))
        XCTAssertEqual(emulator.coreSettings["stella2014_palette"], "z26")
        XCTAssertTrue(emulator.setCoreOption("stella2014_color_depth", value: "16bit"))
        XCTAssertTrue(emulator.coreReloadNeeded)
        emulator.open(cartridge)
        XCTAssertFalse(emulator.coreReloadNeeded)
        let reopened = AtariEmulator(directory: library)
        XCTAssertEqual(reopened.coreSettings["stella2014_palette"], "z26")
        XCTAssertEqual(reopened.coreSettings["stella2014_color_depth"], "16bit")
        reopened.restoreCoreDefaults()
        XCTAssertEqual(reopened.coreSettings["stella2014_palette"], "standard")
        XCTAssertEqual(reopened.coreSettings["stella2014_color_depth"], "24bit")
        let defaults = AtariEmulator(directory: library)
        XCTAssertEqual(defaults.coreSettings["stella2014_palette"], "standard")
    }

    func testReusableMenuNavigationSkipsDisabledRowsAndRepeats() {
        let controller = RetroMenuController()
        controller.configure([
            RetroMenuRow(id: "value", title: "Value", value: "10"),
            RetroMenuRow(id: "disabled", title: "Disabled", value: "20", enabled: false),
            RetroMenuRow(id: "action", title: "Action")
        ])
        var changes: [Int] = []
        var activated: String?
        controller.onAdjust = { _, step in changes.append(step) }
        controller.onActivate = { activated = $0 }
        XCTAssertEqual(controller.selectedID, "value")
        controller.move(x: 1, y: 0)
        controller.move(x: 1, y: 0)
        XCTAssertEqual(changes, [1])
        for _ in 0..<12 { controller.tick() }
        XCTAssertEqual(changes, [1, 1])
        controller.move(x: 0, y: 0)
        for _ in 0..<30 { controller.tick() }
        XCTAssertEqual(changes.count, 2)
        controller.move(x: 0, y: 1)
        XCTAssertEqual(controller.selectedID, "action")
        controller.move(x: 1, y: 0)
        XCTAssertEqual(changes.count, 2, "Left/right must not activate an action row")
        controller.activate()
        XCTAssertEqual(activated, "action")
        controller.focus("disabled")
        XCTAssertEqual(controller.selectedID, "action")
        controller.move(x: 0, y: 1)
        XCTAssertEqual(controller.selectedID, "value")
        controller.resetInput()
    }

    func testBackExitRowCanBeSelectedWithJoystickAndActivatedWithA() {
        let emulator = AtariEmulator(directory: directory.appending(path: "Library"))
        let model = ArcadeModel(emulator: emulator)
        model.soundEnabled = false
        model.libraryIndex = model.settingsLibraryIndex
        model.jump()
        model.move(0, vertical: -1)
        XCTAssertEqual(model.settingsMenu.selectedID, "menu.back", "Up from the first setting wraps to Back / Exit")
        model.move(0)
        model.move(1)
        XCTAssertTrue(model.showCoreSettings, "Changing a value must not activate the exit action")
        model.move(0)
        model.jump()
        XCTAssertFalse(model.showCoreSettings)
        XCTAssertTrue(model.showGames)
        XCTAssertFalse(model.playing)
    }

    func testCabinetControlsEditSettingsPersistAndReturn() throws {
        let library = directory.appending(path: "Library")
        let emulator = AtariEmulator(directory: library)
        let model = ArcadeModel(emulator: emulator)
        model.soundEnabled = false
        model.libraryIndex = model.settingsLibraryIndex
        model.jump()
        XCTAssertEqual(model.settingsMenu.selectedID, "stella2014_color_depth")
        model.move(-1)
        for _ in 0..<20 { model.tick() }
        XCTAssertEqual(emulator.coreSettings["stella2014_color_depth"], "16bit")
        model.move(0)
        model.move(0, vertical: 1)
        XCTAssertEqual(model.settingsMenu.selectedID, "stella2014_palette")
        model.move(0)
        model.move(1)
        XCTAssertEqual(emulator.coreSettings["stella2014_palette"], "z26")
        model.jump()
        XCTAssertEqual(emulator.coreSettings["stella2014_palette"], "standard", "A cycles the value")
        model.faceButtonAction(.x)
        XCTAssertEqual(emulator.coreSettings["stella2014_palette"], "z26", "X acts as another A")
        model.move(-1)
        XCTAssertEqual(emulator.coreSettings["stella2014_palette"], "standard", "The stick selects the previous value")
        model.move(0)
        model.settingsMenu.focus("stella2014_low_pass_filter")
        model.move(0, vertical: 1)
        XCTAssertEqual(model.settingsMenu.selectedID, "stella2014_paddle_digital_sensitivity", "Skip filter strength while smoothing is off")
        model.move(0)
        model.settingsMenu.focus("stella2014_low_pass_filter")
        model.jump()
        XCTAssertEqual(emulator.coreSettings["stella2014_low_pass_filter"], "enabled")
        model.move(0, vertical: 1)
        XCTAssertEqual(model.settingsMenu.selectedID, "stella2014_low_pass_range")
        model.move(1)
        XCTAssertEqual(emulator.coreSettings["stella2014_low_pass_range"], "65")
        model.move(0)
        model.secondaryAction()
        XCTAssertFalse(model.showCoreSettings, "B returns to the carousel")
        XCTAssertFalse(model.playing)
        let reopened = AtariEmulator(directory: library)
        XCTAssertEqual(reopened.coreSettings["stella2014_low_pass_filter"], "enabled")
        XCTAssertEqual(reopened.coreSettings["stella2014_low_pass_range"], "65")
        model.libraryIndex = model.settingsLibraryIndex
        model.jump()
        model.settingsMenu.focus("core.defaults")
        model.jump()
        XCTAssertEqual(emulator.coreSettings["stella2014_color_depth"], "24bit")
        XCTAssertEqual(emulator.coreSettings["stella2014_low_pass_filter"], "disabled")
        model.startPause()
        XCTAssertFalse(model.showCoreSettings)
    }
}
