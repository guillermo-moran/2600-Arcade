import XCTest
import SwiftUI
@testable import DuoArcade

@MainActor
final class AtariEmulatorTests: XCTestCase {
    private var directory: URL!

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
        let available = scene.effectiveGeometry.coordinateSpace.bounds.size
        let state = ArcadeOrientationState.shared
        XCTAssertEqual(controller.view.bounds.size, available, "No narrow compatibility viewport")
        let cabinet = state.cabinetSize(in: available)
        XCTAssertLessThan(cabinet.width, cabinet.height, "The cabinet must retain the tall hinge axis")
        let rotated = CGRect(origin: .zero, size: cabinet).applying(CGAffineTransform(rotationAngle: state.rotationDegrees * .pi / 180)).size
        XCTAssertEqual(rotated.width, available.width, accuracy: 0.01)
        XCTAssertEqual(rotated.height, available.height, accuracy: 0.01)
        let expectedQuarterTurn: Double = available.width > available.height ? 90 : 0
        XCTAssertEqual(abs(state.rotationDegrees).truncatingRemainder(dividingBy: 180), expectedQuarterTurn, "The cabinet must retain its physical hinge axis")
    }

    func testDuoAxisLockIgnoresQuarterTurnsAndAllowsHalfTurns() {
        let state = ArcadeOrientationState()
        state.isDuo = true
        for orientation in [UIInterfaceOrientation.portrait, .landscapeLeft, .landscapeRight, .portraitUpsideDown] {
            state.interfaceOrientation = orientation
            let available = orientation.isLandscape ? CGSize(width: 951, height: 669) : CGSize(width: 669, height: 951)
            XCTAssertEqual(state.cabinetSize(in: available), CGSize(width: 669, height: 951))
            state.deviceDidRotate(.portrait)
            XCTAssertFalse(state.contentIsFlipped)
            let degrees = state.rotationDegrees
            state.deviceDidRotate(.landscapeLeft)
            state.deviceDidRotate(.landscapeRight)
            XCTAssertEqual(state.rotationDegrees, degrees)
            state.deviceDidRotate(.portraitUpsideDown)
            XCTAssertTrue(state.contentIsFlipped)
            if orientation != .portraitUpsideDown {
                XCTAssertEqual(state.rotationDegrees, degrees + 180)
            }
        }
        state.isClosed = true
        XCTAssertEqual(state.rotationDegrees, 0)
        XCTAssertEqual(state.cabinetSize(in: CGSize(width: 678, height: 466)), CGSize(width: 678, height: 466))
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

    func testStatesRestoreExactMachineAndAutoResumeAfterRelaunch() throws {
        let library = directory.appending(path: "Library")
        let source = directory.appending(path: "Saved.a26")
        try diagnosticData().write(to: source)
        let emulator = AtariEmulator(directory: library)
        emulator.importROM(from: source)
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

    func testDamagedWrongGameAndWrongVersionStatesPreserveCurrentProgress() throws {
        let library = directory.appending(path: "Library")
        let source = directory.appending(path: "Valid.a26")
        try diagnosticData().write(to: source)
        let emulator = AtariEmulator(directory: library)
        emulator.importROM(from: source)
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

    func testStatesAreIsolatedPerROMAndMenuActionsUseCabinetControls() throws {
        let library = directory.appending(path: "Library")
        let source = directory.appending(path: "First.a26")
        let rom = try diagnosticData()
        try rom.write(to: source)
        let emulator = AtariEmulator(directory: library)
        emulator.importROM(from: source)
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
        emulator.importROM(from: otherSource)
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

    func testImportPersistsCartridgeAndCanReopen() throws {
        let source = directory.appending(path: "My Test.bin")
        try diagnosticData().write(to: source)
        let library = directory.appending(path: "Library")
        let emulator = AtariEmulator(directory: library)
        emulator.importROM(from: source)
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

    func testInvalidImportsDoNotEnterLibrary() throws {
        let emulator = AtariEmulator(directory: directory.appending(path: "Library"))
        for (name, count) in [("tiny.bin", 8), ("large.a26", 524289), ("archive.zip", 4096)] {
            let source = directory.appending(path: name)
            try Data(repeating: 0, count: count).write(to: source)
            emulator.importROM(from: source)
            XCTAssertNotNil(emulator.errorMessage)
            XCTAssertTrue(emulator.cartridges.isEmpty)
            XCTAssertNil(emulator.loadedName)
        }
    }

    func testClockAdvancesAndPauseFreezesFrames() throws {
        let source = directory.appending(path: "Clock.a26")
        try diagnosticData().write(to: source)
        let emulator = AtariEmulator(directory: directory.appending(path: "Library"))
        emulator.muted = true
        emulator.importROM(from: source)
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

    func testJoystickCarouselWrapsRepeatsAndStopsAtNeutral() throws {
        let emulator = AtariEmulator(directory: directory.appending(path: "Library"))
        for name in ["First", "Second"] {
            let source = directory.appending(path: name + ".a26")
            try diagnosticData().write(to: source)
            emulator.importROM(from: source)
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

    func testCoreSettingsPersistValidateAndApplyPaletteWithoutReload() throws {
        let library = directory.appending(path: "Library")
        let emulator = AtariEmulator(directory: library)
        XCTAssertEqual(emulator.coreOptions.count, 6)
        let source = directory.appending(path: "Settings.a26")
        try diagnosticData().write(to: source)
        emulator.importROM(from: source)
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
