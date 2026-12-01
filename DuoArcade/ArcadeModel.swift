import SwiftUI
import UIKit

enum ArcadeFaceButton: String, CaseIterable {
    case a = "A", b = "B", x = "X", y = "Y"
}

@MainActor
final class ArcadeModel: ObservableObject {
    let emulator: AtariEmulator
    let cameraLid: CameraLidDisplay
    let settingsMenu = RetroMenuController()
    let pauseMenu = RetroMenuController()
    let cameraLidConsentMenu = RetroMenuController()
    @Published var showPauseMenu = false
    private var settingsReturnToPause = false
    @Published var atariMode = true
    @Published var playing = false {
        didSet { emulator.isRunning = atariMode && playing }
    }
    @Published var score = 12300
    @Published var playerX: CGFloat = 0.28
    @Published var jumpHeight: CGFloat = 0
    @Published var elapsed: Double = 0
    @Published var soundEnabled = true {
        didSet { emulator.muted = !soundEnabled }
    }
    @Published var showHelp = false
    @Published var showLibrary = false
    @Published var showGames = true
    @Published var libraryIndex = 0
    @Published var importingROM = false
    @Published var showCoreSettings = false
    @Published var showLicenses = false
    @Published var showCameraLidConsent = false
    @Published var selectedGame = ArcadeGame.barrelRun
    private var direction: CGFloat = 0
    private var jumpTime: Double = 0
    private var timer: Timer?
    private var libraryDirection = 0
    private var libraryRepeatRemaining: Double = 0
    private var faceButtonOrigins: [ArcadeFaceButton: String] = [:]
    private var inputContext: String {
        if showCameraLidConsent { return "camera-consent" }
        if showLicenses { return "licenses" }
        if showPauseMenu { return "pause" }
        if showCoreSettings { return "settings" }
        return atariMode ? (showGames ? "library" : "game") : "mockup"
    }

    init(emulator: AtariEmulator? = nil, cameraLid: CameraLidDisplay? = nil) {
        self.emulator = emulator ?? AtariEmulator()
        self.cameraLid = cameraLid ?? .shared
        self.emulator.onFailure = { [weak self] in self?.playing = false }
        settingsMenu.onAdjust = { [weak self] id, step in self?.changeCoreMenuValue(id, by: step) }
        settingsMenu.onActivate = { [weak self] id in self?.activateCoreMenuRow(id) }
        settingsMenu.onFocus = { [weak self] in self?.haptic() }
        pauseMenu.onActivate = { [weak self] id in self?.activatePauseRow(id) }
        pauseMenu.onFocus = { [weak self] in self?.haptic() }
        cameraLidConsentMenu.onActivate = { [weak self] id in
            if id == "lid.enable" { self?.confirmCameraLid() }
            else { self?.cancelCameraLidConsent() }
        }
        cameraLidConsentMenu.onFocus = { [weak self] in self?.haptic() }
        refreshCoreSettingsMenu()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
        if ProcessInfo.processInfo.arguments.contains("--atari-diagnostic") {
            Task { @MainActor [weak self] in self?.loadDiagnostic() }
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--import-preview") { importingROM = true }
        if ProcessInfo.processInfo.arguments.contains("--pause-menu") {
            Task { @MainActor [weak self] in self?.loadDiagnostic(); self?.openPauseMenu() }
        }
        if ProcessInfo.processInfo.arguments.contains("--licenses") { showLicenses = true }
        if ProcessInfo.processInfo.arguments.contains("--core-settings") {
            libraryIndex = settingsLibraryIndex
            showCoreSettings = true
        }
        if ProcessInfo.processInfo.arguments.contains("--camera-lid-consent-preview") {
            showCoreSettings = true
            presentCameraLidConsent()
        }
        #endif
    }

    deinit { timer?.invalidate() }

    func tick() {
        if showCameraLidConsent {
            guard !showHelp, !showLibrary, !showLicenses, !importingROM, emulator.errorMessage == nil else { cameraLidConsentMenu.resetInput(); return }
            cameraLidConsentMenu.tick()
            return
        }
        if showPauseMenu {
            guard !showLicenses, !showHelp, !showLibrary, emulator.errorMessage == nil else { pauseMenu.resetInput(); return }
            pauseMenu.tick()
            return
        }
        if showLicenses { settingsMenu.resetInput(); pauseMenu.resetInput(); return }
        if showCoreSettings {
            guard !showHelp, !showLibrary, !importingROM, emulator.errorMessage == nil else { settingsMenu.resetInput(); return }
            settingsMenu.tick()
            return
        }
        if atariMode && showGames {
            guard !importingROM, !showHelp, !showLibrary, !showCoreSettings, libraryDirection != 0 else { return }
            libraryRepeatRemaining -= 1.0 / 30
            if libraryRepeatRemaining <= 0 {
                cycleLibrary(libraryDirection)
                libraryRepeatRemaining = 0.17
            }
            return
        }
        guard playing, !atariMode else { return }
        elapsed += 1.0 / 30
        playerX = min(0.88, max(0.13, playerX + direction * 0.005))
        if jumpTime > 0 {
            jumpTime = max(0, jumpTime - 1.0 / 30)
            jumpHeight = sin(jumpTime / 0.65 * .pi) * 0.15
            if jumpTime == 0 { jumpHeight = 0 }
        }
    }

    func move(_ direction: CGFloat, vertical: CGFloat = 0) {
        self.direction = direction
        if showCameraLidConsent {
            guard !showHelp, !showLibrary, !showLicenses, !importingROM, emulator.errorMessage == nil else { cameraLidConsentMenu.resetInput(); return }
            cameraLidConsentMenu.move(x: direction, y: vertical)
            return
        }
        if showPauseMenu {
            guard !showLicenses, !showHelp, !showLibrary, emulator.errorMessage == nil else { pauseMenu.resetInput(); return }
            pauseMenu.move(x: direction, y: vertical)
            return
        }
        if showLicenses { settingsMenu.resetInput(); pauseMenu.resetInput(); return }
        if showCoreSettings {
            libraryDirection = 0
            guard !showHelp, !showLibrary, !importingROM, emulator.errorMessage == nil else { settingsMenu.resetInput(); return }
            settingsMenu.move(x: direction, y: vertical)
            return
        }
        if atariMode && showGames {
            guard !importingROM, !showHelp, !showLibrary else { libraryDirection = 0; return }
            let next = abs(direction) > 0.55 ? (direction > 0 ? 1 : -1) : 0
            if next != libraryDirection {
                libraryDirection = next
                if next != 0 { cycleLibrary(next); libraryRepeatRemaining = 0.38 }
            }
            return
        }
        if atariMode && !showGames { emulator.move(x: direction, y: vertical) }
    }

    func jump() {
        if showCameraLidConsent { cameraLidConsentMenu.activate(); return }
        if showLicenses { return }
        if showPauseMenu { pauseMenu.activate(); return }
        if showCoreSettings { settingsMenu.activate(); return }
        if atariMode {
            if showGames { activateLibrarySelection() }
            return
        }
        if !playing { playing = true }
        guard jumpTime == 0 else { return }
        jumpTime = 0.65
        score += 100
        haptic()
    }

    func startPause() {
        if showCameraLidConsent { cancelCameraLidConsent(); return }
        if showLicenses { showLicenses = false; return }
        if showCoreSettings { closeCoreSettings(); return }
        if atariMode {
            if showGames { activateLibrarySelection(); return }
            guard emulator.loadedName != nil else { openGameLibrary(); return }
            if showPauseMenu { resumeLoadedGame() } else { openPauseMenu() }
        } else {
            playing.toggle()
            haptic()
        }
    }

    func faceButtonHeld(_ button: ArcadeFaceButton, pressed: Bool) {
        if pressed { faceButtonOrigins[button] = inputContext }
        fire(pressed, source: button.rawValue)
    }

    func faceButtonAction(_ button: ArcadeFaceButton) {
        // Releasing a fire button that was already held when START was pressed
        // must not immediately activate Resume or Reset in the new menu.
        if let origin = faceButtonOrigins.removeValue(forKey: button), origin != inputContext { return }
        switch button {
        case .a, .x: jump()
        case .b, .y: secondaryAction()
        }
    }

    func select(_ game: ArcadeGame) {
        playing = false
        atariMode = false
        showPauseMenu = false
        selectedGame = game
        score = 0
        playerX = 0.28
        elapsed = 0
        playing = false
        showLibrary = false
    }

    func secondaryAction() {
        if showCameraLidConsent { cancelCameraLidConsent(); return }
        if showLicenses { showLicenses = false; return }
        if showPauseMenu { resumeLoadedGame() }
        else if showCoreSettings { closeCoreSettings() }
        else { jump() }
    }

    func fire(_ pressed: Bool, source: String) {
        guard atariMode, !showGames, !showCoreSettings, !showPauseMenu, !showLicenses, !showCameraLidConsent else { return }
        if pressed, emulator.loadedName != nil, !playing { playing = true }
        emulator.fire(pressed, source: source)
        if pressed { haptic() }
    }

    func consoleSelect() {
        if showCameraLidConsent { cancelCameraLidConsent(); return }
        if showLicenses { showLicenses = false; return }
        if showCoreSettings { closeCoreSettings(); return }
        if showPauseMenu { return }
        if atariMode {
            if showGames { activateLibrarySelection(); return }
            guard emulator.loadedName != nil else { return }
            emulator.consoleSelect()
            haptic()
        } else { showLibrary = true }
    }

    func resetCurrentGame() {
        guard atariMode, showPauseMenu, emulator.loadedName != nil else { return }
        resumeLoadedGame()
        emulator.consoleReset()
    }

    func openPauseMenu() {
        guard atariMode, emulator.loadedName != nil else { return }
        playing = false
        showGames = false
        showCoreSettings = false
        showPauseMenu = true
        settingsReturnToPause = false
        libraryDirection = 0
        pauseMenu.resetInput()
        emulator.move(x: 0, y: 0)
        refreshPauseMenu()
        pauseMenu.focus("pause.resume")
        haptic()
    }

    var pauseMenuSections: [RetroMenuSection] {
        [RetroMenuSection(id: "Pause", title: emulator.loadedName ?? "Game", rows: [
            RetroMenuRow(id: "pause.resume", title: "Resume game"),
            RetroMenuRow(id: "pause.reset", title: "Reset game", help: "Press A or X to press the Atari RESET switch and resume."),
            RetroMenuRow(id: "pause.save", title: emulator.stateMessage == "State saved." ? "Save state ✓" : "Save state"),
            RetroMenuRow(id: "pause.load", title: "Load state", enabled: emulator.hasManualSave),
            RetroMenuRow(id: "pause.settings", title: "Settings"),
            RetroMenuRow(id: "pause.library", title: "Game library")
        ])]
    }

    func refreshPauseMenu() { pauseMenu.configure(pauseMenuSections.flatMap(\.rows)) }

    private func activatePauseRow(_ id: String) {
        guard showPauseMenu, !showLicenses, emulator.errorMessage == nil else { return }
        switch id {
        case "pause.resume": resumeLoadedGame()
        case "pause.reset": resetCurrentGame()
        case "pause.save": _ = emulator.saveState(); refreshPauseMenu(); haptic()
        case "pause.load": if emulator.loadState() { resumeLoadedGame() }
        case "pause.settings":
            showPauseMenu = false
            settingsReturnToPause = true
            showCoreSettings = true
            refreshCoreSettingsMenu()
            settingsMenu.resetInput()
        case "pause.library": openGameLibrary()
        default: break
        }
    }

    func closeCoreSettings() {
        if settingsReturnToPause { openPauseMenu() }
        else { openGameLibrary() }
    }

    func loadDiagnostic() {
        playing = false; atariMode = true
        showPauseMenu = false
        emulator.loadDiagnostic()
        if emulator.errorMessage == nil {
            showGames = showCoreSettings
            playing = !showCoreSettings
            showLibrary = false
            if showCoreSettings { refreshCoreSettingsMenu(); settingsMenu.focus("game.resume") }
        }
    }

    func openGameLibrary() {
        showPauseMenu = false
        settingsReturnToPause = false
        pauseMenu.resetInput()
        playing = false
        atariMode = true
        showGames = true
        showCoreSettings = false
        settingsMenu.resetInput()
        move(0)
    }

    func finishROMImport(_ result: Result<URL, Error>) {
        importingROM = false
        switch result {
        case .success(let url):
            emulator.importROM(from: url)
            if emulator.errorMessage == nil,
               let index = emulator.cartridges.firstIndex(where: { $0.id == emulator.loadedCartridgeID }) {
                libraryIndex = index + 1
            }
        case .failure(let error):
            if (error as NSError).code != NSUserCancelledError {
                emulator.errorMessage = error.localizedDescription
            }
        }
    }

    var libraryItemCount: Int { emulator.cartridges.count + 2 }
    var settingsLibraryIndex: Int { libraryItemCount - 1 }
    var librarySelectionIndex: Int { ((libraryIndex % libraryItemCount) + libraryItemCount) % libraryItemCount }

    func cycleLibrary(_ step: Int) {
        guard libraryItemCount > 1, !showCoreSettings else { return }
        withAnimation(.easeOut(duration: 0.18)) { libraryIndex += step }
        haptic()
    }

    func activateLibrarySelection() {
        guard atariMode, showGames, !importingROM, !showHelp, !showLibrary, !showCoreSettings else { return }
        libraryDirection = 0
        let selectedIndex = librarySelectionIndex
        haptic()
        if selectedIndex == 0 { importingROM = true }
        else if selectedIndex == settingsLibraryIndex {
            playing = false
            settingsReturnToPause = false
            refreshCoreSettingsMenu()
            if emulator.loadedName != nil { settingsMenu.focus("game.resume") }
            settingsMenu.resetInput()
            showCoreSettings = true
        }
        else { playCartridge(emulator.cartridges[selectedIndex - 1]) }
    }

    func playCartridge(_ cartridge: AtariCartridge) {
        showPauseMenu = false
        playing = false
        atariMode = true
        emulator.open(cartridge)
        if emulator.errorMessage == nil {
            showGames = false
            playing = true
        }
    }

    func haptic() {
        guard soundEnabled else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

extension ArcadeModel {
    var cameraLidConsentSections: [RetroMenuSection] {
        [RetroMenuSection(id: "lid.consent", title: "", rows: [
            RetroMenuRow(id: "lid.enable", title: "Enable camera-powered lid"),
            RetroMenuRow(id: "lid.cancel", title: "Cancel")
        ])]
    }

    private func presentCameraLidConsent() {
        settingsMenu.resetInput()
        pauseMenu.resetInput()
        libraryDirection = 0
        cameraLidConsentMenu.configure(cameraLidConsentSections.flatMap(\.rows))
        cameraLidConsentMenu.focus("lid.cancel")
        cameraLidConsentMenu.resetInput()
        showCameraLidConsent = true
    }

    var supportsCameraLid: Bool {
        if #available(iOS 27.1, *) { return ArcadeAppDelegate.hasHinge }
        return false
    }

    func confirmCameraLid() {
        guard showCameraLidConsent, supportsCameraLid else { return }
        showCameraLidConsent = false
        cameraLidConsentMenu.resetInput()
        settingsMenu.resetInput()
        Task { await cameraLid.setEnabled(true); refreshCoreSettingsMenu() }
    }

    func cancelCameraLidConsent() {
        showCameraLidConsent = false
        cameraLidConsentMenu.resetInput()
        settingsMenu.resetInput()
    }

    private func changeCameraLid(to enabled: Bool) {
        guard supportsCameraLid else { return }
        settingsMenu.resetInput()
        if enabled { presentCameraLidConsent() }
        else { Task { await cameraLid.setEnabled(false); refreshCoreSettingsMenu() } }
    }

    var coreSettingsMenuSections: [RetroMenuSection] {
        var sections = ["Display", "Audio", "Controls"].map { section in
            RetroMenuSection(id: section, title: section, rows: emulator.coreOptions.filter { $0.section == section }.map { option in
                let current = emulator.coreSettings[option.key] ?? option.defaultValue
                let value: String
                switch current {
                case "enabled": value = "ON"
                case "disabled": value = "OFF"
                case "16bit": value = "16-BIT"
                case "24bit": value = "24-BIT"
                default: value = option.choices.first(where: { $0.value == current })?.label ?? current
                }
                let enabled = option.key != "stella2014_low_pass_range" || emulator.coreSettings["stella2014_low_pass_filter"] == "enabled"
                var title = coreMenuTitle(option)
                if option.key == "stella2014_color_depth", emulator.coreReloadNeeded { title += " *" }
                let help = option.key == "stella2014_color_depth" ? "Color depth changes apply when you reopen a cartridge." : option.help
                return RetroMenuRow(id: option.key, title: title, value: value, enabled: enabled, help: help)
            })
        }
        if emulator.loadedName != nil {
            sections.insert(RetroMenuSection(id: "Game", title: emulator.loadedName ?? "Game", rows: [
                RetroMenuRow(id: "game.resume", title: "Resume game", help: "Continue your current game."),
                RetroMenuRow(id: "game.save", title: emulator.stateMessage == "State saved." ? "Save state ✓" : "Save state", help: emulator.stateMessage ?? "Keep a manual checkpoint. Saving again replaces it; autosaves are separate."),
                RetroMenuRow(id: "game.load", title: "Load state", enabled: emulator.hasManualSave, help: emulator.hasManualSave ? "Return to this game's manual checkpoint." : "Save a state first to enable loading.")
            ]), at: 0)
        }
        var cabinetRows = [
            RetroMenuRow(id: "app.sound", title: "Sound + haptics", value: soundEnabled ? "ON" : "OFF"),
            RetroMenuRow(id: "app.licenses", title: "Licenses + source", help: "GPLv2, Stella credits, third-party notices, and the source repository link."),
            RetroMenuRow(id: "core.defaults", title: "Restore defaults", help: "Press A to restore the core's saved default settings.")
        ]
        if supportsCameraLid {
            cabinetRows.insert(RetroMenuRow(id: "app.cameraLid", title: "Camera-powered lid", value: cameraLid.enabled ? "ON" : "OFF",
                help: "\(cameraLid.status) Live camera needed for lid artwork; no recording or uploads."), at: 1)
        }
        sections.append(RetroMenuSection(id: "App", title: "Cabinet", rows: cabinetRows))
        sections.append(RetroMenuSection(id: "Navigation", title: "", rows: [
            RetroMenuRow(id: "menu.back", title: "Back / Exit", help: settingsReturnToPause ? "Return to the pause menu." : "Return to your game library.")
        ]))
        return sections
    }

    func refreshCoreSettingsMenu() {
        settingsMenu.configure(coreSettingsMenuSections.flatMap(\.rows))
    }

    private func changeCoreMenuValue(_ id: String, by step: Int, wrapping: Bool = false) {
        guard showCoreSettings, !showHelp, !showLibrary, !importingROM, !showCameraLidConsent, emulator.errorMessage == nil,
              coreSettingsMenuSections.flatMap(\.rows).contains(where: { $0.id == id && $0.enabled }) else { return }
        if id == "app.sound" {
            let next = wrapping ? !soundEnabled : step > 0
            if next != soundEnabled { soundEnabled = next; haptic() }
        } else if id == "app.cameraLid" {
            let next = wrapping ? !cameraLid.enabled : step > 0
            if next != cameraLid.enabled { changeCameraLid(to: next) }
        } else if let option = emulator.coreOptions.first(where: { $0.key == id }), !option.choices.isEmpty {
            let current = option.choices.firstIndex(where: { $0.value == emulator.coreSettings[id] }) ?? 0
            let next = wrapping ? (current + step + option.choices.count) % option.choices.count : min(option.choices.count - 1, max(0, current + step))
            if current != next, emulator.setCoreOption(id, value: option.choices[next].value) { haptic() }
        }
        refreshCoreSettingsMenu()
    }

    private func activateCoreMenuRow(_ id: String) {
        guard showCoreSettings, !showHelp, !showLibrary, !importingROM, !showCameraLidConsent, emulator.errorMessage == nil else { return }
        if id == "app.licenses" {
            settingsMenu.resetInput()
            showLicenses = true
        } else if id == "game.resume" {
            resumeLoadedGame()
        } else if id == "game.save" {
            _ = emulator.saveState()
            refreshCoreSettingsMenu()
            haptic()
        } else if id == "game.load" {
            if emulator.loadState() { resumeLoadedGame() }
        } else if id == "menu.back" {
            closeCoreSettings()
            haptic()
        } else if id == "core.defaults" {
            emulator.restoreCoreDefaults()
            refreshCoreSettingsMenu()
            haptic()
        } else { changeCoreMenuValue(id, by: 1, wrapping: true) }
    }

    func resumeLoadedGame() {
        guard emulator.loadedName != nil else { return }
        showPauseMenu = false
        settingsReturnToPause = false
        pauseMenu.resetInput()
        showCoreSettings = false
        showGames = false
        settingsMenu.resetInput()
        playing = true
        haptic()
    }

    private func coreMenuTitle(_ option: StellaCoreOption) -> String {
        switch option.key {
        case "stella2014_color_depth": "Color depth"
        case "stella2014_palette": "Palette"
        case "stella2014_mix_frames": "Frame blending"
        case "stella2014_low_pass_filter": "Audio filter"
        case "stella2014_low_pass_range": "Filter strength"
        case "stella2014_paddle_digital_sensitivity": "Paddle speed"
        default: option.title
        }
    }
}

enum ArcadeGame: String, CaseIterable, Identifiable {
    case barrelRun = "BARREL RUN"
    case neonRun = "NEON RUN"
    case midnightRun = "MIDNIGHT RUN"

    var id: String { rawValue }
    var subtitle: String {
        switch self {
        case .barrelRun: "The original cabinet"
        case .neonRun: "An electric color remix"
        case .midnightRun: "After-hours color remix"
        }
    }
    var platformColor: Color {
        switch self {
        case .barrelRun: Color(red: 0.97, green: 0.12, blue: 0.42)
        case .neonRun: Color(red: 0.28, green: 0.95, blue: 0.55)
        case .midnightRun: Color(red: 0.63, green: 0.38, blue: 1)
        }
    }
}
