import AVFoundation
import CryptoKit
import QuartzCore
import UIKit

struct AtariCartridge: Codable, Identifiable {
    let id: UUID
    let name: String
    var fileName: String { id.uuidString + ".a26" }
}

struct StellaCoreOption: Identifiable {
    struct Choice: Identifiable {
        let value: String
        let label: String
        var id: String { value }
    }
    let key: String
    let title: String
    let help: String
    let defaultValue: String
    let choices: [Choice]
    var id: String { key }
    var section: String {
        if key.contains("low_pass") { return "Audio" }
        if key.contains("paddle") { return "Controls" }
        return "Display"
    }
}

enum AtariSaveSlot: String, CaseIterable { case automatic, manual }

struct AtariSaveEntry {
    let slot: AtariSaveSlot
    let savedAt: Date
}

private struct AtariSaveState: Codable {
    static let coreVersion = "stella2014-7d1361e-state1"
    let version: Int
    let core: String
    let romSHA256: String
    let payloadSHA256: String
    let savedAt: Date
    let frameCount: UInt64
    let payload: Data
    let preview: Data?
}

@MainActor
final class AtariEmulator: NSObject, ObservableObject {
    @Published private(set) var image: UIImage?
    @Published private(set) var loadedName: String?
    @Published private(set) var loadedCartridgeID: UUID?
    @Published private(set) var cartridges: [AtariCartridge] = []
    @Published var errorMessage: String?
    @Published private(set) var audioMessage: String?
    @Published private(set) var frameCount: UInt64 = 0
    @Published private(set) var coreOptions: [StellaCoreOption] = []
    @Published private(set) var coreSettings: [String: String] = [:]
    private var allCoreOptions: [StellaCoreOption] = []
    private var activeColorDepth: String?
    private var loadedROMHash: String?
    @Published private(set) var stateMessage: String?
    @Published private(set) var hasManualSave = false
    var coreReloadNeeded: Bool {
        loadedName != nil && coreSettings["stella2014_color_depth"] != activeColorDepth
    }
    var onFailure: (() -> Void)?
    var muted = false { didSet { audio.player.volume = muted ? 0 : 0.65 } }
    var isRunning = false {
        didSet {
            guard isRunning != oldValue else { return }
            if isRunning && loadedName != nil {
                let sampleRate = DA2600SampleRate()
                Task { @MainActor [weak self] in
                    guard let self, self.isRunning else { return }
                    do { try await self.audio.start(sampleRate: sampleRate) }
                    catch { if self.isRunning { self.audioMessage = "Audio unavailable: \(error.localizedDescription)" } }
                }
                let proxy = DisplayLinkProxy(owner: self)
                let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.tick(_:)))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 60)
                link.add(to: .main, forMode: .common)
                displayLink = link
            } else {
                displayLink?.invalidate(); displayLink = nil
                audio.stop(); lastTimestamp = nil; accumulator = 0
                inputMask = 0; fireSources.removeAll(); pulseFrames.removeAll()
                DA2600SetInput(0)
                if oldValue { _ = saveState(slot: .automatic, reportFailure: false) }
            }
        }
    }
    private let audio = AtariAudio()
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval?
    private var accumulator: Double = 0
    private var inputMask: UInt16 = 0
    private var fireSources: Set<String> = []
    private var pulseFrames: [UInt16: Int] = [:]
    private let directory: URL

    init(directory: URL = URL.documentsDirectory.appending(path: "Cartridges", directoryHint: .isDirectory)) {
        self.directory = directory
        super.init()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let index = directory.appending(path: "library.json")
            if FileManager.default.fileExists(atPath: index.path) {
                cartridges = try JSONDecoder().decode([AtariCartridge].self, from: Data(contentsOf: index))
                    .filter { FileManager.default.fileExists(atPath: directory.appending(path: $0.fileName).path) }
            }
        } catch { errorMessage = "Could not open the cartridge library: \(error.localizedDescription)" }
        loadCoreSettings()
    }

    deinit { displayLink?.invalidate() }

    private func loadCoreSettings() {
        directory.path.withCString { DA2600SetDirectory($0) }
        for index in 0..<DA2600OptionCount() {
            guard let key = DA2600OptionKey(index), let title = DA2600OptionTitle(index),
                  let help = DA2600OptionHelp(index), let defaultValue = DA2600OptionDefault(index) else { continue }
            let choices: [StellaCoreOption.Choice] = (0..<DA2600OptionChoiceCount(index)).compactMap { choice in
                guard let value = DA2600OptionChoiceValue(index, choice), let label = DA2600OptionChoiceLabel(index, choice) else { return nil }
                return .init(value: String(cString: value), label: String(cString: label).capitalized)
            }
            allCoreOptions.append(.init(key: String(cString: key), title: String(cString: title), help: String(cString: help), defaultValue: String(cString: defaultValue), choices: choices))
        }
        // Only expose controls that the cabinet can actually feed to this core.
        let visible: Set<String> = ["stella2014_color_depth", "stella2014_palette", "stella2014_mix_frames", "stella2014_low_pass_filter", "stella2014_low_pass_range", "stella2014_paddle_digital_sensitivity"]
        coreOptions = allCoreOptions.filter { visible.contains($0.key) }
        let settingsURL = directory.appending(path: "core-settings.json")
        var stored: [String: String] = [:]
        if FileManager.default.fileExists(atPath: settingsURL.path) {
            do { stored = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: settingsURL)) }
            catch { errorMessage = "Could not read core settings: \(error.localizedDescription)" }
        }
        for option in allCoreOptions {
            let candidate = stored[option.key] ?? option.defaultValue
            coreSettings[option.key] = option.choices.contains(where: { $0.value == candidate }) ? candidate : option.defaultValue
        }
        applyCoreSettings()
    }

    private func applyCoreSettings() {
        for (key, value) in coreSettings {
            key.withCString { key in value.withCString { _ = DA2600SetOption(key, $0) } }
        }
    }

    @discardableResult
    func setCoreOption(_ key: String, value: String) -> Bool {
        guard let option = allCoreOptions.first(where: { $0.key == key }),
              option.choices.contains(where: { $0.value == value }) else { return false }
        var updated = coreSettings
        updated[key] = value
        return saveCoreSettings(updated)
    }

    func restoreCoreDefaults() {
        _ = saveCoreSettings(Dictionary(uniqueKeysWithValues: allCoreOptions.map { ($0.key, $0.defaultValue) }))
    }

    private func saveCoreSettings(_ updated: [String: String]) -> Bool {
        do {
            try JSONEncoder().encode(updated).write(to: directory.appending(path: "core-settings.json"), options: .atomic)
            coreSettings = updated
            applyCoreSettings()
            return true
        } catch {
            errorMessage = "Could not save core settings: \(error.localizedDescription)"
            return false
        }
    }

    @Published private(set) var processingImport = false

    func importROM(from url: URL) async {
        guard !processingImport else { return }
        processingImport = true
        defer { processingImport = false }
        var added: [AtariCartridge] = []
        var changedCore = false
        do {
            let roms = try await Task.detached(priority: .userInitiated) {
                try CartridgeImport.read(from: url)
            }.value
            for rom in roms {
                let cartridge = AtariCartridge(id: UUID(), name: rom.name)
                changedCore = true
                try load(rom.data, name: rom.name)
                try rom.data.write(to: directory.appending(path: cartridge.fileName), options: .atomic)
                added.append(cartridge)
                if roms.count > 1 { await Task.yield() }
            }
            let updated = cartridges + added
            try JSONEncoder().encode(updated).write(to: directory.appending(path: "library.json"), options: .atomic)
            cartridges = updated
            loadedCartridgeID = added.last?.id
        } catch {
            for cartridge in added {
                try? FileManager.default.removeItem(at: directory.appending(path: cartridge.fileName))
            }
            if changedCore { unloadCartridge() }
            errorMessage = error.localizedDescription
        }
    }

    func open(_ cartridge: AtariCartridge, restoring slot: AtariSaveSlot? = nil) {
        do {
            try load(Data(contentsOf: directory.appending(path: cartridge.fileName)), name: cartridge.name)
            loadedCartridgeID = cartridge.id
            guard let hash = loadedROMHash else { return }
            if let slot {
                try restore(readState(slot, romHash: hash))
            } else if let latest = try savedStates(for: hash).first {
                try restore(latest.state)
            }
        }
        catch { errorMessage = error.localizedDescription }
    }

    func availableSaves(for cartridge: AtariCartridge) throws -> [AtariSaveEntry] {
        let data = try Data(contentsOf: directory.appending(path: cartridge.fileName))
        return try savedStates(for: Self.digest(data)).map { AtariSaveEntry(slot: $0.slot, savedAt: $0.state.savedAt) }
    }

    func deleteCartridge(_ cartridge: AtariCartridge) -> Bool {
        guard let index = cartridges.firstIndex(where: { $0.id == cartridge.id }) else { return false }
        let url = directory.appending(path: cartridge.fileName)
        do {
            try FileManager.default.removeItem(at: url)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // A missing copy can still have a library entry to remove.
        } catch {
            errorMessage = "Could not delete ROM: \(error.localizedDescription)"
            return false
        }
        if loadedCartridgeID == cartridge.id { unloadCartridge() }
        cartridges.remove(at: index)
        do {
            try JSONEncoder().encode(cartridges).write(to: directory.appending(path: "library.json"), options: .atomic)
        } catch {
            // Startup also filters missing ROMs, including after an interrupted deletion.
            errorMessage = "ROM deleted. Could not update the library index: \(error.localizedDescription)"
        }
        return true
    }

    private func unloadCartridge() {
        isRunning = false
        DA2600Unload()
        loadedCartridgeID = nil
        loadedName = nil
        loadedROMHash = nil
        image = nil
        frameCount = 0
        hasManualSave = false
        stateMessage = nil
    }

    func loadDiagnostic() {
        do {
            guard let url = Bundle.main.url(forResource: "DuoColorTest", withExtension: "a26") else {
                throw CartridgeError.message("The diagnostic cartridge is missing from the app bundle.")
            }
            try load(Data(contentsOf: url), name: "Duo Color Test")
        } catch { errorMessage = error.localizedDescription }
    }

    private func load(_ data: Data, name: String) throws {
        isRunning = false
        loadedCartridgeID = nil
        loadedROMHash = nil
        hasManualSave = false
        stateMessage = nil
        applyCoreSettings()
        directory.path.withCString { DA2600SetDirectory($0) }
        guard data.withUnsafeBytes({ DA2600Load($0.bindMemory(to: UInt8.self).baseAddress, data.count) }) else {
            loadedName = nil; image = nil
            throw CartridgeError.message(String(cString: DA2600Error()))
        }
        let hash = Self.digest(data)
        loadedROMHash = hash
        hasManualSave = FileManager.default.fileExists(atPath: stateURL(.manual, romHash: hash).path)
        loadedName = name; image = nil; frameCount = 0; errorMessage = nil; audioMessage = nil
        activeColorDepth = coreSettings["stella2014_color_depth"]
        // Warm up TIA detection before presenting the first video frame.
        for _ in 0..<3 {
            guard DA2600Run() else { throw CartridgeError.message(String(cString: DA2600Error())) }
            frameCount += 1
        }
        publishFrame()
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func stateURL(_ slot: AtariSaveSlot, romHash: String) -> URL {
        directory.appending(path: "SaveStates", directoryHint: .isDirectory)
            .appending(path: romHash + "-" + slot.rawValue + ".json")
    }

    @discardableResult
    func saveState(slot: AtariSaveSlot = .manual, reportFailure: Bool = true) -> Bool {
        guard let romHash = loadedROMHash, loadedName != nil else { return false }
        do {
            let count = DA2600StateSize()
            guard count > 0 else { throw CartridgeError.message("This cartridge does not support save states.") }
            var payload = Data(count: count)
            guard payload.withUnsafeMutableBytes({ DA2600SaveState($0.bindMemory(to: UInt8.self).baseAddress, count) }) else {
                throw CartridgeError.message(String(cString: DA2600Error()))
            }
            let state = AtariSaveState(version: 1, core: AtariSaveState.coreVersion, romSHA256: romHash,
                                       payloadSHA256: Self.digest(payload), savedAt: Date(), frameCount: frameCount,
                                       payload: payload, preview: image?.pngData())
            let url = stateURL(slot, romHash: romHash)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(state).write(to: url, options: .atomic)
            if slot == .manual { hasManualSave = true; stateMessage = "State saved." }
            return true
        } catch {
            stateMessage = "Could not save progress: \(error.localizedDescription)"
            if reportFailure { errorMessage = stateMessage }
            return false
        }
    }

    private func readState(_ slot: AtariSaveSlot, romHash: String) throws -> AtariSaveState {
        let url = stateURL(slot, romHash: romHash)
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        guard let size = values.fileSize, size > 0, size <= 12 * 1024 * 1024 else {
            throw CartridgeError.message("The save file is invalid.")
        }
        let state = try JSONDecoder().decode(AtariSaveState.self, from: Data(contentsOf: url))
        guard state.version == 1, state.core == AtariSaveState.coreVersion,
              state.romSHA256 == romHash, !state.payload.isEmpty, state.payload.count <= 4 * 1024 * 1024,
              Self.digest(state.payload) == state.payloadSHA256 else {
            throw CartridgeError.message("This save is damaged or belongs to a different game or core version.")
        }
        return state
    }

    private func restore(_ state: AtariSaveState) throws {
        guard state.payload.withUnsafeBytes({ DA2600LoadState($0.bindMemory(to: UInt8.self).baseAddress, state.payload.count) }) else {
            throw CartridgeError.message(String(cString: DA2600Error()))
        }
        // Discard live input, queued audio, and clock debt from the old timeline.
        audio.stop()
        lastTimestamp = nil; accumulator = 0
        inputMask = 0; fireSources.removeAll(); pulseFrames.removeAll()
        DA2600SetInput(0)
        frameCount = state.frameCount
        if let preview = state.preview, let savedImage = UIImage(data: preview) { image = savedImage }
        else { publishFrame() }
        stateMessage = "State loaded."
    }

    @discardableResult
    func loadState() -> Bool {
        guard let loadedROMHash else { return false }
        // Loading from the menu is paused; don't autosave the timeline being
        // replaced until after validating the requested save.
        do {
            let state = try readState(.manual, romHash: loadedROMHash)
            isRunning = false
            try restore(state)
            return true
        } catch {
            errorMessage = "Could not load state: \(error.localizedDescription)"
            return false
        }
    }

    private func savedStates(for hash: String) throws -> [(slot: AtariSaveSlot, state: AtariSaveState)] {
        var candidates: [(slot: AtariSaveSlot, state: AtariSaveState)] = []
        var lastError: Error?
        for slot in AtariSaveSlot.allCases where FileManager.default.fileExists(atPath: stateURL(slot, romHash: hash).path) {
            do { candidates.append((slot, try readState(slot, romHash: hash))) } catch { lastError = error }
        }
        if candidates.isEmpty, let lastError { throw lastError }
        return candidates.sorted { $0.state.savedAt > $1.state.savedAt }
    }

    func move(x: CGFloat, y: CGFloat) {
        inputMask &= ~UInt16(0xf0)
        if x < -0.25 { inputMask |= 1 << 6 }
        if x > 0.25 { inputMask |= 1 << 7 }
        if y < -0.25 { inputMask |= 1 << 4 }
        if y > 0.25 { inputMask |= 1 << 5 }
    }

    func fire(_ pressed: Bool, source: String) {
        if pressed { fireSources.insert(source) } else { fireSources.remove(source) }
        if fireSources.isEmpty { inputMask &= ~1 } else { inputMask |= 1 }
    }

    func consoleSelect() { pulseFrames[1 << 2] = 8 }
    func consoleReset() { pulseFrames[1 << 3] = 8 }

    // Internal so clock behavior can be tested without relying on simulator vsync delivery.
    func advance(_ timestamp: CFTimeInterval) {
        guard isRunning, loadedName != nil else { return }
        defer { lastTimestamp = timestamp }
        guard let lastTimestamp else { return }
        // A long UI stall must not cause an unbounded catch-up loop.
        accumulator = min(accumulator + max(0, timestamp - lastTimestamp), 0.1)
        var count = 0
        while accumulator >= 1 / DA2600FrameRate(), count < 6 {
            var buttons = inputMask
            for (bit, remaining) in pulseFrames where remaining > 0 { buttons |= bit }
            DA2600SetInput(buttons)
            guard DA2600Run() else {
                errorMessage = String(cString: DA2600Error()); isRunning = false; onFailure?(); return
            }
            for bit in Array(pulseFrames.keys) {
                if let remaining = pulseFrames[bit], remaining > 1 { pulseFrames[bit] = remaining - 1 }
                else { pulseFrames.removeValue(forKey: bit) }
            }
            let frames = DA2600AudioFrames()
            if let samples = DA2600Audio(), frames > 0 { audio.enqueue(samples, frames: frames) }
            accumulator -= 1 / DA2600FrameRate()
            frameCount += 1; count += 1
        }
        if count > 0 { publishFrame() }
    }

    private func publishFrame() {
        let width = Int(DA2600Width()), height = Int(DA2600Height())
        guard width > 0, height > 0, let pixels = DA2600Pixels() else { return }
        // Copy core memory: the next emulated frame is free to reuse its buffer.
        let bytes = Data(bytes: pixels, count: width * height * 4)
        guard let provider = CGDataProvider(data: bytes as CFData),
              let frame = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue).union(.byteOrder32Little),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return }
        image = UIImage(cgImage: frame)
    }
}

enum CartridgeError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { return text }; return nil }
}

@MainActor
private final class DisplayLinkProxy: NSObject {
    weak var owner: AtariEmulator?
    init(owner: AtariEmulator) { self.owner = owner }
    @objc func tick(_ link: CADisplayLink) { owner?.advance(link.timestamp) }
}

@MainActor
private final class AtariAudio {
    let player = AVAudioPlayerNode()
    private let engine = AVAudioEngine()
    private var format: AVAudioFormat?
    private var queuedBuffers = 0
    private var generation = 0
    private var starting = false
    private let sessionQueue = DispatchQueue(label: "com.gmoran.DuoArcade.audio-session", qos: .userInitiated)

    init() { engine.attach(player); player.volume = 0.65 }

    func start(sampleRate: Double) async throws {
        guard !engine.isRunning, !starting else { return }
        let requestedGeneration = generation
        starting = true
        defer { if generation == requestedGeneration { starting = false } }
        // Session activation may block on hardware. Serialize it away from UI/emulation.
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            sessionQueue.async {
                do {
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
                    try session.setActive(true)
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
        guard generation == requestedGeneration else { return }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { return }
        self.format = format
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.prepare()
        try engine.start()
        player.play()
    }

    func stop() {
        generation += 1
        starting = false
        player.stop(); engine.stop(); queuedBuffers = 0
        sessionQueue.async {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        }
    }

    func enqueue(_ samples: UnsafePointer<Int16>, frames: Int) {
        guard engine.isRunning, queuedBuffers < 6, let format,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let channels = buffer.floatChannelData else { return }
        buffer.frameLength = AVAudioFrameCount(frames)
        for i in 0..<frames {
            channels[0][i] = Float(samples[i * 2]) / 32768
            channels[1][i] = Float(samples[i * 2 + 1]) / 32768
        }
        queuedBuffers += 1
        let currentGeneration = generation
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, currentGeneration == self.generation else { return }
                self.queuedBuffers = max(0, self.queuedBuffers - 1)
            }
        }
    }
}
