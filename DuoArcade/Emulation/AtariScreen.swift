import SwiftUI

struct AtariScreen: View {
    @ObservedObject var model: ArcadeModel
    @ObservedObject var emulator: AtariEmulator

    private var showingGames: Bool { model.showGames || emulator.image == nil }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black
                if emulator.processingImport {
                    ProgressView("Importing…").tint(CabinetInk.cream).foregroundStyle(CabinetInk.cream)
                } else if model.showCameraLidConsent {
                    CameraLidConsentPane(model: model)
                } else if let menu = model.cartridgeMenu {
                    RetroMenuPanel(title: menu.title, sections: menu.sections,
                                   controller: model.cartridgeMenuControls, onBack: model.backFromCartridgeMenu,
                                   controlHint: "STICK: CHOOSE", message: menu.message)
                        .accessibilityIdentifier("cartridgeMenu")
                } else if model.showPauseMenu {
                    AtariPausePane(model: model, emulator: emulator)
                } else if model.showCoreSettings {
                    CoreSettingsPane(model: model, emulator: emulator)
                } else if showingGames {
                    gameLibrary(in: geometry.size)
                } else if let image = emulator.image {
                    Image(uiImage: image)
                        .resizable().interpolation(.none)
                        .aspectRatio(4 / 3, contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)

        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Atari 2600 emulator")
    }

    private func gameLibrary(in size: CGSize) -> some View {
        let cardHeight = min(size.height * 0.57, size.width * 0.48)
        let cardWidth = cardHeight * 0.76
        return ZStack {
            ForEach(Array((model.libraryIndex - 2)...(model.libraryIndex + 2)), id: \.self) { position in
                let offset = position - model.libraryIndex
                if offset == 0 || model.libraryItemCount > 1 {
                    let index = (position % model.libraryItemCount + model.libraryItemCount) % model.libraryItemCount
                    let title = index == 0 ? "Import" : index == model.settingsLibraryIndex ? "Settings" : emulator.cartridges[index - 1].name
                    let symbol = index == 0 ? "square.and.arrow.down" : index == model.settingsLibraryIndex ? "gearshape.fill" : "gamecontroller.fill"
                    VStack(spacing: 18) {
                        cartridgeIcon(symbol: symbol, width: cardWidth, height: cardHeight)
                        Text(title)
                            .font(.system(size: size.width > 400 ? 20 : 16, weight: .bold, design: .rounded))
                            .foregroundStyle(CabinetInk.cream)
                            .lineLimit(2).multilineTextAlignment(.center)
                            .frame(width: cardWidth + 30, height: 48, alignment: .top)
                    }
                    .scaleEffect(offset == 0 ? 1 : 0.82)
                    .opacity(offset == 0 ? 1 : 0.22)
                    .position(x: size.width / 2 + CGFloat(offset) * size.width / 2, y: size.height / 2)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if offset == 0 { model.activateLibrarySelection() }
                        else { model.cycleLibrary(offset) }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(title)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityValue(offset == 0 ? "Selected" : offset < 0 ? "Previous" : "Next")
                    .accessibilityAction {
                        if offset == 0 { model.activateLibrarySelection() }
                        else { model.cycleLibrary(offset) }
                    }
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .animation(.easeOut(duration: 0.18), value: model.libraryIndex)
        .accessibilityIdentifier("gameLibrary")
        .accessibilityAdjustableAction { direction in
            model.cycleLibrary(direction == .increment ? 1 : -1)
        }
    }

    private func cartridgeIcon(symbol: String, width: CGFloat, height: CGFloat) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("2600").font(.system(size: width * 0.1, weight: .black, design: .monospaced))
                Spacer()
            }.padding(width * 0.1)
            HStack(spacing: 2) {
                CabinetInk.red; CabinetInk.yellow; CabinetInk.blue
            }.frame(height: 4)
            Spacer(minLength: 0)
            Image(systemName: symbol)
                .font(.system(size: width * 0.4, weight: .regular))
            Spacer(minLength: 0)
        }
        .foregroundStyle(CabinetInk.cream)
        .frame(width: width, height: height)
        .background(LinearGradient(colors: [Color(white: 0.16), Color(white: 0.055)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(CabinetInk.cream.opacity(0.35), lineWidth: 1.5))
        .shadow(color: CabinetInk.yellow.opacity(0.08), radius: 18)
    }

}

struct CabinetSettingsView: View {
    @ObservedObject var model: ArcadeModel
    @ObservedObject var emulator: AtariEmulator

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("Return to Game Library", systemImage: "square.grid.2x2") {
                        model.openGameLibrary(); model.showLibrary = false
                    }
                }
                Section("Cabinet") {
                    Toggle("Sound and haptics", isOn: $model.soundEnabled).tint(CabinetInk.yellow)
                    if let message = emulator.audioMessage {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(ArcadeGame.allCases) { game in
                        Button { model.select(game) } label: {
                            HStack(spacing: 12) {
                                PixelInvader().fill(game.platformColor).frame(width: 25, height: 20)
                                Text(game.rawValue).font(.system(.subheadline, design: .monospaced, weight: .bold))
                                Spacer()
                                Text("MOCKUP").font(.caption2).foregroundStyle(.secondary)
                            }
                        }.foregroundStyle(.white)
                    }
                }
                Section {
                    NavigationLink("Licenses + corresponding source") { ArcadeLicensesView() }
                } footer: {
                    Text("Atari 2600 emulation powered by Stella 2014. No commercial game ROMs are included.")
                }
            }
            .scrollContentBackground(.hidden).background(CabinetInk.black)
            .navigationTitle("Cabinet Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) {
                Button("Done") { model.showLibrary = false }.tint(CabinetInk.yellow)
            } }
            .onAppear { model.playing = false; model.move(0) }
        }.presentationDetents([.large])
    }

}

struct CameraLidConsentPane: View {
    @ObservedObject var model: ArcadeModel

    var body: some View {
        RetroMenuPanel(title: "Camera-powered lid", sections: model.cameraLidConsentSections,
                       controller: model.cameraLidConsentMenu, onBack: { model.cancelCameraLidConsent() },
                       controlHint: "STICK: CHOOSE",
                       message: "Keep a live camera session running to show the lid artwork on the outer screen while Duo is open.\n\nThe camera indicator stays visible and battery use increases. Nothing is recorded or uploaded; the microphone is never used.\n\nThe camera stops when you disable this setting, close Duo, or leave the app. iOS will ask for camera access next.")
            .accessibilityIdentifier("cameraLidConsentPane")
    }
}

struct CoreSettingsPane: View {
    @ObservedObject var model: ArcadeModel
    @ObservedObject var emulator: AtariEmulator
    @ObservedObject var cameraLid: CameraLidDisplay

    init(model: ArcadeModel, emulator: AtariEmulator) {
        self.model = model
        self.emulator = emulator
        self.cameraLid = model.cameraLid
    }

    var body: some View {
        RetroMenuPanel(title: "Settings", sections: model.coreSettingsMenuSections,
                       controller: model.settingsMenu, onBack: { model.closeCoreSettings() })
            .onAppear { model.refreshCoreSettingsMenu() }
            .onChange(of: emulator.coreSettings) { _, _ in model.refreshCoreSettingsMenu() }
            .onChange(of: emulator.hasManualSave) { _, _ in model.refreshCoreSettingsMenu() }
            .onChange(of: cameraLid.enabled) { _, _ in model.refreshCoreSettingsMenu() }
            .onChange(of: cameraLid.status) { _, _ in model.refreshCoreSettingsMenu() }
            .accessibilityIdentifier("coreSettingsPane")
    }
}

enum ArcadeLinks {
    // Set to the application's GitHub repository once its URL is provided.
    static let sourceCodeRepository: URL? = nil
}

struct ArcadeLicensesView: View {
    private func bundledText(_ name: String) -> String {
        guard let url = Bundle.main.url(forResource: name, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return "The \(name).txt resource is missing from this build."
        }
        return text
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("2600 Arcade").font(.title.bold())
                Text("Powered by Stella 2014 / libretro")
                    .font(.headline)
                Text("Free software under GNU GPL version 2. You may redistribute and modify it under the license terms below. Provided without any warranty, including merchantability or fitness for a particular purpose.")
                Text("Stella copyright © 1995–2014 Bradford W. Mott, Stephen Anthony, and the Stella Team; additional contributions by libretro contributors.")
                Group {
                    if let repository = ArcadeLinks.sourceCodeRepository {
                        Link("Source code", destination: repository)
                    } else {
                        Button("Source code") {}.disabled(true)
                    }
                }.buttonStyle(.bordered).tint(CabinetInk.yellow)
                Link("Stella upstream repository", destination: URL(string: "https://github.com/libretro/stella2014-libretro/tree/7d1361e407e63f29e52892655069e5fb4096e691")!)
                Text(bundledText("COPYRIGHT"))
                Text("Third-party notices").font(.title2.bold())
                Text(bundledText("ThirdPartyNotices"))
                    .font(.system(size: 12, design: .monospaced))
                Text("GNU General Public License v2").font(.title2.bold())
                Text(bundledText("License"))
                    .font(.system(size: 12, design: .monospaced))
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
        .background(CabinetInk.black)
        .navigationTitle("Licenses")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AtariPausePane: View {
    @ObservedObject var model: ArcadeModel
    @ObservedObject var emulator: AtariEmulator

    var body: some View {
        RetroMenuPanel(title: "Paused", sections: model.pauseMenuSections,
                       controller: model.pauseMenu, onBack: { model.resumeLoadedGame() },
                       controlHint: "STICK: CHOOSE")
            .onAppear { model.refreshPauseMenu() }
            .onChange(of: emulator.hasManualSave) { _, _ in model.refreshPauseMenu() }
            .accessibilityIdentifier("atariPausePane")
    }
}
