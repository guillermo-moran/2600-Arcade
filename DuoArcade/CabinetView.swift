import SwiftUI

enum CabinetInk {
    static let cream = Color(red: 1, green: 0.87, blue: 0.53)
    static let yellow = Color(red: 1, green: 0.76, blue: 0.06)
    static let red = Color(red: 0.94, green: 0.12, blue: 0.17)
    static let blue = Color(red: 0.02, green: 0.51, blue: 0.86)
    static let green = Color(red: 0, green: 0.7, blue: 0.29)
    static let black = Color(red: 0.035, green: 0.045, blue: 0.055)
    static let joystickHighlight = Color(red: 1, green: 0.18, blue: 0.23)
    static let joystickShadow = Color(red: 0.43, green: 0, blue: 0.04)
}

// Applied only to cabinet decoration and printed lettering, not controls or emulation UI.
enum CabinetTrim {
    static let cream = Color(red: 231 / 255.0, green: 220 / 255.0, blue: 197 / 255.0)
    static let ochre = Color(red: 194 / 255.0, green: 166 / 255.0, blue: 106 / 255.0)
    static let rust = Color(red: 185 / 255.0, green: 111 / 255.0, blue: 80 / 255.0)
    static let teal = Color(red: 99 / 255.0, green: 138 / 255.0, blue: 137 / 255.0)
}

struct CabinetView: View {
    @ObservedObject var model: ArcadeModel
    var alignsToFold = false
    @State private var isPartiallyFolded = false
    @State private var isClosed = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { geometry in
            let duo = alignsToFold || geometry.size.width >= 600
            let cabinetWidth = min(geometry.size.width - (duo ? 44 : 16), 900)
            let cabinetHeight = min(duo ? 1050 : 770, geometry.size.height - (duo ? 32 : 18))
            let hingeHeight: CGFloat = duo ? 24 : 16
            // Reserve enough room for the physical-style controls on shorter iPhones.
            let phoneScreenFraction: CGFloat = geometry.size.height < 700 ? 0.50 : 0.56
            let screenHeight = if alignsToFold {
                upperPanelHeight(in: geometry, cabinetHeight: cabinetHeight, hingeHeight: hingeHeight)
            } else {
                duo ? cabinetHeight * 0.54 : min(cabinetWidth * 1.05, cabinetHeight * phoneScreenFraction)
            }
            ZStack {
                CabinetInk.black.ignoresSafeArea()
                RadialGradient(colors: [Color.white.opacity(0.045), .clear], center: .top, startRadius: 10, endRadius: 700)
                    .ignoresSafeArea()
                if isClosed {
                    ClosedConsoleView()
                } else {
                    VStack(spacing: 0) {
                        screen(duo: duo)
                            .frame(height: screenHeight)
                        hinge.frame(height: hingeHeight)
                        ControlDeck(model: model, duo: duo, isPartiallyFolded: isPartiallyFolded)
                            .frame(height: cabinetHeight - screenHeight - hingeHeight)
                    }
                    .frame(width: cabinetWidth, height: cabinetHeight)
                    .padding(.top, alignsToFold ? 0 : (duo ? 12 : 4))
                    .padding(.bottom, alignsToFold ? 0 : (duo ? 20 : 14))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea(.container, edges: isClosed ? .all : [])
        .background(HingeObserver(onPartiallyOpenChange: { isPartiallyFolded = $0 }, onClosedChange: { closed in
            isClosed = closed
            if closed {
                model.playing = false
                model.move(0)
                model.showHelp = false
                model.showLibrary = false
            }
        }))
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.playing = false; model.move(0) }
        }
        .onChange(of: model.showHelp) { _, showing in
            if showing { model.playing = false; model.move(0) }
        }

    }

    private func upperPanelHeight(in geometry: GeometryProxy, cabinetHeight: CGFloat, hingeHeight: CGFloat) -> CGFloat {
        let midpoint = geometry.size.height / 2
        var foldY = midpoint
        if #available(iOS 27.1, *),
           let fold = geometry.reservedRegions(kind: .division, options: .includeInactive)
               .first(where: { $0.frame.width > $0.frame.height }) {
            foldY = fold.frame.midY
        }
        // The cabinet is centered in the display. Align the middle of its hinge band to the fold.
        let cabinetTop = midpoint - cabinetHeight / 2
        return min(max(0, foldY - cabinetTop - hingeHeight / 2), cabinetHeight - hingeHeight)
    }

    private func screen(duo: Bool) -> some View {
        HStack(spacing: 6) {
            bezelSide(left: true)
            ZStack {
                if model.atariMode {
                    AtariScreen(model: model, emulator: model.emulator)
                } else {
                    GameScreen(model: model)
                }
                VStack {
                    Spacer()
                    if !model.playing && !model.showPauseMenu && !model.showCoreSettings && (!model.atariMode || (!model.showGames && model.emulator.loadedName != nil)) {
                        Button { if model.atariMode { model.resumeLoadedGame() } else { model.startPause() } } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "play.fill").font(.system(size: 10))
                                Text(model.atariMode ? "PAUSED · RESUME" : model.elapsed == 0 ? "PRESS START" : "PAUSED · RESUME")
                                    .font(.system(size: duo ? 16 : 11, weight: .black, design: .monospaced)).tracking(2)
                            }
                            .foregroundStyle(CabinetInk.cream)
                            .padding(.horizontal, 18).padding(.vertical, 11)
                            .background(.black.opacity(0.9), in: Capsule())
                            .overlay(Capsule().stroke(CabinetInk.cream.opacity(0.35)))
                        }.padding(.bottom, duo ? 16 : 10)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(.white.opacity(0.08), lineWidth: 2))
            bezelSide(left: false)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 13)
        .background {
            RoundedRectangle(cornerRadius: duo ? 35 : 28)
                .fill(LinearGradient(colors: [Color(white: 0.13), Color(white: 0.035), Color(white: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: duo ? 35 : 28).strokeBorder(Color(white: 0.3), lineWidth: 2))
                .overlay(RoundedRectangle(cornerRadius: duo ? 30 : 24).inset(by: 5).stroke(CabinetTrim.teal.opacity(0.35), lineWidth: 2))
                .shadow(color: .black.opacity(0.8), radius: 12, y: 10)
        }
    }

    private func bezelSide(left: Bool) -> some View {
        VStack(spacing: 10) {
            RacingStripes().frame(height: 48)
            PixelInvader().fill(left ? CabinetTrim.rust : CabinetTrim.ochre)
                .frame(width: 15, height: 13)
            Spacer(minLength: 0)
            PixelInvader().fill(CabinetTrim.teal).frame(width: 15, height: 13)
            RacingStripes().frame(height: 44)
        }
        .frame(width: 17)
        .padding(.vertical, 2)
        .accessibilityHidden(true)
    }

    private var hinge: some View {
        ZStack {
            LinearGradient(colors: [.black, Color(white: 0.26), Color(white: 0.06), .black], startPoint: .top, endPoint: .bottom)
            HStack {
                Capsule().fill(.black.opacity(0.55)).frame(width: 38)
                Spacer()
                Capsule().fill(.black.opacity(0.55)).frame(width: 38)
            }.padding(.horizontal, 30)
        }.padding(.horizontal, 18)
    }

}

struct CabinetHelpView: View {
    @ObservedObject var model: ArcadeModel
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 25) {
                Text("SMALL SCREEN.\nBIG ARCADE ENERGY.")
                    .font(.system(size: 30, weight: .black, design: .rounded)).foregroundStyle(CabinetInk.cream)
                Text(model.atariMode ? "In the library, move the joystick left or right. Press a face button to play a highlighted ROM, or press START for its cartridge menu. Choose Import to add .a26 or .bin cartridges, individually or from a ZIP or RAR archive. The system test is an original cartridge: hold FIRE for a white screen and a tone; move the stick to change the playfield colors." : "Barrel Run is an interactive cabinet mockup. Move the runner, jump, and watch the barrels roll.")
                    .foregroundStyle(.white.opacity(0.7))
                ForEach(model.atariMode ? [("arcade.stick", "JOYSTICK", "Drag in any direction. Supports diagonals."), ("a.circle.fill", "A / B / X / Y", "Hold any face button to fire."), ("line.3.horizontal", "SELECT", "Press the Atari SELECT switch."), ("pause.circle.fill", "START", "Pause for Resume, Reset, saves, Settings, and Game Library.")] : [("arcade.stick", "JOYSTICK", "Drag left or right to move."), ("a.circle.fill", "A / B / X / Y", "Jump. Each jump adds 100 points."), ("line.3.horizontal", "SELECT", "Open cabinet settings."), ("pause.circle.fill", "START", "Pause or resume the cabinet.")], id: \.0) { row in
                    HStack(spacing: 18) {
                        Image(systemName: row.0).font(.title2).foregroundStyle(CabinetInk.yellow).frame(width: 32)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(row.1).font(.system(.subheadline, design: .monospaced, weight: .bold))
                            Text(row.2).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                Text("Designed for Duo. Pocket-ready on iPhone.").font(.footnote).foregroundStyle(.secondary)
            }.padding(28)
                .background(CabinetInk.black)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { model.showHelp = false }.tint(CabinetInk.yellow) } }
        }.presentationDetents([.large])
    }


}

/// The exterior lid shown on Duo's front display when its hinge is closed.
struct ClosedConsoleView: View {
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let unit = min(width / 650, geometry.size.height / 420)
            ZStack {
                RoundedRectangle(cornerRadius: 42)
                    .fill(LinearGradient(colors: [Color(white: 0.24), Color(white: 0.045), Color(white: 0.13)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(RoundedRectangle(cornerRadius: 42).strokeBorder(Color(white: 0.4), lineWidth: 2))
                RoundedRectangle(cornerRadius: 34).inset(by: 7)
                    .fill(LinearGradient(colors: [Color(white: 0.12), Color(white: 0.055)], startPoint: .topLeading, endPoint: .bottomTrailing))
                lidGrain.clipShape(RoundedRectangle(cornerRadius: 34))
                RoundedRectangle(cornerRadius: 29).inset(by: 14)
                    .stroke(CabinetTrim.ochre, lineWidth: 3)
                RoundedRectangle(cornerRadius: 24).inset(by: 21)
                    .stroke(CabinetTrim.rust, lineWidth: 2)
                RoundedRectangle(cornerRadius: 20).inset(by: 27)
                    .stroke(CabinetTrim.teal.opacity(0.5), lineWidth: 1)

                VStack(spacing: 0) {
                    HStack(spacing: 11) {
                        Text("2600 Arcade")
                            .font(.system(size: 26 * unit, weight: .heavy, design: .rounded)).italic()
                            .foregroundStyle(CabinetTrim.cream)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        VStack(spacing: 3) {
                            CabinetTrim.rust.frame(height: 3)
                            CabinetTrim.ochre.frame(height: 3)
                            CabinetTrim.teal.frame(height: 3)
                        }.frame(maxWidth: .infinity)
                    }
                    .padding(.leading, 45 * unit)
                    Spacer(minLength: 10)
                    ZStack {
                        PixelInvader().fill(.black.opacity(0.9))
                            .offset(x: 1.8 * unit, y: 2.4 * unit)
                            .blur(radius: 0.6 * unit)
                        PixelInvader().fill(.white.opacity(0.19))
                            .offset(x: -1.1 * unit, y: -1.3 * unit)
                        PixelInvader()
                            .fill(LinearGradient(colors: [Color(white: 0.155), Color(white: 0.075)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .overlay(lidGrain.clipShape(PixelInvader()))
                    }
                    .frame(width: 180 * unit, height: 131 * unit)
                    .frame(height: 162 * unit)
                    .accessibilityHidden(true)
                    Spacer(minLength: 10)
                    HStack(alignment: .bottom) {
                        HStack(spacing: 6) {
                            Circle().fill(CabinetTrim.ochre).frame(width: 5, height: 5)
                                .shadow(color: CabinetTrim.ochre.opacity(0.4), radius: 4)
                            Text("OPEN TO PLAY")
                                .font(.system(size: 9, weight: .bold, design: .monospaced)).tracking(1.5)
                                .foregroundStyle(CabinetTrim.cream.opacity(0.7))
                        }
                        Spacer()
                        VStack(spacing: 4) {
                            ForEach(0..<4) { _ in
                                Capsule().fill(.black).frame(width: width * 0.17, height: 3)
                                    .shadow(color: .white.opacity(0.1), radius: 0, y: 1)
                            }
                        }
                    }
                    RoundedRectangle(cornerRadius: 3)
                        .fill(LinearGradient(colors: [.black, Color(white: 0.22), .black], startPoint: .top, endPoint: .bottom))
                        .frame(width: width * 0.24, height: 11)
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.white.opacity(0.1)))
                        .padding(.top, 12 * unit)
                }.padding(.horizontal, 43 * unit).padding(.top, 42 * unit).padding(.bottom, 30 * unit)

                VStack {
                    HStack { lidScrew; Spacer(); lidScrew }
                    Spacer()
                    HStack { lidScrew; Spacer(); lidScrew }
                }.padding(31)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("2600 Arcade. Console closed. Open to play.")
    }

    // The molded character carries the same grain as the surrounding lid.
    private var lidGrain: some View {
        Canvas { context, size in
            for x in stride(from: 16.0, to: size.width - 16, by: 4) {
                for y in stride(from: 16.0, to: size.height - 16, by: 4) {
                    let alpha = Int(x + y) % 3 == 0 ? 0.045 : 0.015
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1, height: 1)), with: .color(.white.opacity(alpha)))
                }
            }
        }.allowsHitTesting(false)
    }

    private var lidScrew: some View {
        Circle().fill(LinearGradient(colors: [Color(white: 0.5), Color(white: 0.12), Color(white: 0.3)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 9, height: 9)
            .overlay(Capsule().fill(.black).frame(width: 6, height: 1).rotationEffect(.degrees(-30)))
            .shadow(color: .black, radius: 1, y: 1)
    }
}

struct RacingStripes: View {
    var body: some View {
        HStack(spacing: 3) {
            CabinetTrim.teal
            CabinetTrim.ochre
            CabinetTrim.rust
        }.clipShape(UnevenRoundedRectangle(topLeadingRadius: 9, bottomLeadingRadius: 2, bottomTrailingRadius: 2, topTrailingRadius: 2))
    }
}

struct PixelInvader: Shape {
    func path(in rect: CGRect) -> Path {
        let rows = ["00100000100", "00010001000", "00111111100", "01101110110", "11111111111", "10111111101", "10100000101", "00011011000"]
        var path = Path()
        for (y, row) in rows.enumerated() {
            for (x, cell) in row.enumerated() where cell == "1" {
                path.addRect(CGRect(x: CGFloat(x) * rect.width / 11, y: CGFloat(y) * rect.height / 8, width: rect.width / 11 + 0.2, height: rect.height / 8 + 0.2))
            }
        }
        return path
    }
}

#Preview("iPhone · portrait", traits: .fixedLayout(width: 393, height: 852)) { CabinetView(model: ArcadeModel()) }
#Preview("iPhone SE · portrait", traits: .fixedLayout(width: 375, height: 667)) { CabinetView(model: ArcadeModel()) }
#Preview("iPhone Duo · unfolded", traits: .fixedLayout(width: 780, height: 1000)) { CabinetView(model: ArcadeModel(), alignsToFold: true) }
#Preview("iPhone Duo · closed", traits: .fixedLayout(width: 678, height: 466)) { ClosedConsoleView().background(CabinetInk.black) }
