import SwiftUI

struct ControlDeck: View {
    @ObservedObject var model: ArcadeModel
    let duo: Bool
    var isPartiallyFolded = false
    @State private var stickOffset = CGSize.zero

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let unit = min(width / 700, geometry.size.height / 330)
            ZStack {
                RoundedRectangle(cornerRadius: duo ? 34 : 27)
                    .fill(LinearGradient(colors: [Color(white: 0.18), Color(white: 0.065), Color(white: 0.1)], startPoint: .topLeading, endPoint: .bottomTrailing))
                RoundedRectangle(cornerRadius: duo ? 30 : 24).inset(by: 6)
                    .stroke(CabinetTrim.ochre, lineWidth: duo ? 5 : 3)
                RoundedRectangle(cornerRadius: duo ? 24 : 19).inset(by: duo ? 15 : 12)
                    .stroke(CabinetTrim.rust, lineWidth: duo ? 4 : 2)
                RoundedRectangle(cornerRadius: duo ? 20 : 15).inset(by: duo ? 22 : 17)
                    .stroke(CabinetTrim.teal.opacity(0.55), lineWidth: 1)
                // The fine stipple is drawn rather than loaded from a bitmap texture.
                Canvas { context, size in
                    for x in stride(from: 25.0, to: size.width - 25, by: 5) {
                        for y in stride(from: 25.0, to: size.height - 25, by: 5) {
                            let alpha = (Int(x + y) % 3 == 0) ? 0.035 : 0.012
                            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1, height: 1)), with: .color(.white.opacity(alpha)))
                        }
                    }
                }.allowsHitTesting(false)

                VStack(spacing: 0) {
                    deckHeader.padding(.horizontal, width * 0.075).padding(.top, duo ? 22 : 24)
                    HStack(spacing: 0) {
                        joystick(unit: unit)
                            .frame(width: width * 0.46)
                        Spacer(minLength: 0)
                        actionButtons(unit: unit)
                            .frame(width: width * 0.40)
                    }
                    .padding(.horizontal, width * 0.055)
                    .frame(maxHeight: .infinity)
                    HStack(alignment: .center, spacing: duo ? 32 : 23) {
                        utilityButton("SELECT") { model.consoleSelect() }
                        utilityButton(model.playing ? "PAUSE" : "START") { model.startPause() }
                    }.overlay(alignment: .trailing) {
                        speaker.frame(width: duo ? 72 : 37).offset(x: duo ? 140 : 70)
                    }
                    .padding(.bottom, duo ? 28 : 24)
                }

                VStack {
                    HStack { screw; Spacer(); screw }
                    Spacer()
                    HStack { screw; Spacer(); screw }
                }.padding(duo ? 31 : 24).allowsHitTesting(false)
            }
            .overlay(RoundedRectangle(cornerRadius: duo ? 34 : 27).strokeBorder(Color(white: 0.35), lineWidth: 2))
            .shadow(color: .black.opacity(0.65), radius: 12, y: 12)
        }
    }

    private var deckHeader: some View {
        HStack(alignment: .center, spacing: duo ? 15 : 7) {
            Text("2600 Arcade")
                .font(.system(size: duo ? 31 : 19, weight: .heavy, design: .rounded)).italic()
                .foregroundStyle(CabinetTrim.cream)
                .minimumScaleFactor(0.7).lineLimit(1)
            VStack(spacing: 3) {
                CabinetTrim.rust.frame(height: duo ? 4 : 2)
                CabinetTrim.ochre.frame(height: duo ? 4 : 2)
                CabinetTrim.teal.frame(height: duo ? 4 : 2)
            }.frame(maxWidth: .infinity).rotationEffect(.degrees(-2))
        }
    }

    private func joystick(unit: CGFloat) -> some View {
        let diameter = max(95, 190 * unit)
        let restingTilt: CGFloat = isPartiallyFolded ? 1 : 0
        return ZStack {
            Circle().stroke(CabinetInk.yellow, lineWidth: 2).frame(width: diameter + 17, height: diameter + 17)
            Circle().stroke(CabinetInk.blue.opacity(0.7), lineWidth: 4).frame(width: diameter + 8, height: diameter + 8)
            ForEach(0..<4) { index in
                Image(systemName: "triangle.fill")
                    .font(.system(size: duo ? 19 : 12)).foregroundStyle(CabinetInk.red)
                    .offset(y: -(diameter / 2 + (duo ? 25 : 17)))
                    .rotationEffect(.degrees(Double(index) * 90))
            }
            Circle().fill(LinearGradient(colors: [Color(white: 0.3), .black, Color(white: 0.17)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: diameter, height: diameter)
                .overlay(Circle().stroke(.black, lineWidth: 4))
                .shadow(color: .black, radius: 5, y: 7)
            Circle().fill(Color(white: 0.065)).frame(width: diameter * 0.74, height: diameter * 0.74)
                .overlay(Circle().stroke(Color(white: 0.23), lineWidth: 2))
            Capsule().fill(LinearGradient(colors: [.black, Color(white: 0.5), .black], startPoint: .leading, endPoint: .trailing))
                .frame(width: diameter * 0.15, height: diameter * 0.43)
                .offset(x: stickOffset.width * 0.5, y: -diameter * 0.16 * restingTilt + stickOffset.height * 0.5)
                .animation(.easeInOut(duration: 0.22), value: isPartiallyFolded)
            Circle()
                .fill(RadialGradient(colors: [CabinetInk.joystickHighlight, CabinetInk.red, CabinetInk.joystickShadow], center: .init(x: 0.3, y: 0.19), startRadius: 0, endRadius: diameter * 0.64))
                .overlay(alignment: .topLeading) {
                    Ellipse().fill(.white.opacity(0.88)).frame(width: diameter * 0.23, height: diameter * 0.1)
                        .rotationEffect(.degrees(-38)).offset(x: diameter * 0.11, y: diameter * 0.10).blur(radius: 0.7)
                }
                .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 1))
                .frame(width: diameter * 0.70, height: diameter * 0.70)
                .shadow(color: .black.opacity(0.7), radius: 5, x: 3, y: 10)
                .offset(x: stickOffset.width, y: -diameter * 0.29 * restingTilt + stickOffset.height)
                .animation(.easeInOut(duration: 0.22), value: isPartiallyFolded)
        }
        .frame(height: diameter + (duo ? 50 : 32))
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in
                let limit: CGFloat = duo ? 22 : 15
                stickOffset = CGSize(width: min(limit, max(-limit, value.translation.width)), height: min(limit, max(-limit, value.translation.height)))
                model.move(min(1, max(-1, value.translation.width / limit)), vertical: min(1, max(-1, value.translation.height / limit)))
            }
            .onEnded { _ in
                withAnimation(.spring(response: 0.25, dampingFraction: 0.5)) { stickOffset = .zero }
                model.move(0)
            })
        .accessibilityLabel("Joystick")
        .accessibilityValue(model.cartridgeMenu != nil ? "Up and down choose a cartridge action." : model.showPauseMenu ? "Up and down choose a pause menu action." : model.showCoreSettings ? "Up and down choose a setting. Left and right change its value." : model.atariMode && model.showGames ? "Move left or right to choose a game" : model.atariMode ? "Drag in any direction to move" : "Drag left or right to move")
        .accessibilityAdjustableAction { direction in
            if model.cartridgeMenu != nil || model.showPauseMenu {
                model.move(0, vertical: direction == .increment ? 1 : -1)
                model.move(0)
                return
            }
            if model.showCoreSettings {
                model.settingsMenu.adjust(direction == .increment ? 1 : -1)
                return
            }
            if model.atariMode && model.showGames {
                model.cycleLibrary(direction == .increment ? 1 : -1)
                return
            }
            switch direction {
            case .increment: model.playerX = min(0.88, model.playerX + 0.05)
            case .decrement: model.playerX = max(0.13, model.playerX - 0.05)
            @unknown default: break
            }
        }
    }

    private func actionButtons(unit: CGFloat) -> some View {
        let diameter = max(46, 80 * unit)
        let menu = model.showCoreSettings || model.showPauseMenu || model.showGames
        let primaryHint = menu ? "Select" : model.atariMode ? "Fire" : "Jump"
        let secondaryHint = model.cartridgeMenu != nil || model.showCoreSettings || model.showPauseMenu ? "Back" : primaryHint
        return VStack(spacing: duo ? 5 : 6) {
            HStack(spacing: duo ? 22 : 16) {
                arcadeButton("A", color: CabinetInk.red, diameter: diameter, hint: primaryHint, heldAction: { model.faceButtonHeld(.a, pressed: $0) }) { model.faceButtonAction(.a) }
                arcadeButton("B", color: CabinetInk.blue, diameter: diameter, hint: secondaryHint, heldAction: { model.faceButtonHeld(.b, pressed: $0) }) { model.faceButtonAction(.b) }
            }
            HStack(spacing: duo ? 22 : 16) {
                arcadeButton("X", color: CabinetInk.yellow, diameter: diameter, hint: primaryHint, heldAction: { model.faceButtonHeld(.x, pressed: $0) }) { model.faceButtonAction(.x) }
                arcadeButton("Y", color: CabinetInk.green, diameter: diameter, hint: secondaryHint, heldAction: { model.faceButtonHeld(.y, pressed: $0) }) { model.faceButtonAction(.y) }
            }
        }
    }

    private func arcadeButton(_ label: String, color: Color, diameter: CGFloat, hint: String, heldAction: ((Bool) -> Void)? = nil, action: @escaping () -> Void) -> some View {
        let finishScale: CGFloat = isPartiallyFolded ? 1 : diameter / 46
        return VStack(spacing: duo ? 4 : 3) {
            Button(action: action) {
                glossyButtonFace(color: color, diameter: diameter)
                .clipShape(Circle())
                .compositingGroup()
                .overlay(Circle().stroke(.black, lineWidth: 2 * finishScale))
                .shadow(color: .black.opacity(0.8), radius: 3 * finishScale, x: 0, y: isPartiallyFolded ? 5 : 0)
                .modifier(ArcadeButtonPerspective(isPartiallyFolded: isPartiallyFolded))
                .frame(width: diameter, height: diameter)
                .animation(.easeInOut(duration: 0.22), value: isPartiallyFolded)
            }
            .buttonStyle(CabinetPressStyle(onPressChanged: heldAction, isAngled: isPartiallyFolded))
            .buttonBorderShape(.circle)
            .accessibilityLabel("\(label): \(hint)")
            Text(label).font(.system(size: duo ? 22 : 15, weight: .black, design: .rounded)).foregroundStyle(CabinetTrim.ochre)
        }
    }

    private func glossyButtonFace(color: Color, diameter: CGFloat) -> some View {
        // Draw the SE's proportions directly at the target size, keeping every layer centered.
        let detailScale: CGFloat = isPartiallyFolded ? 1 : diameter / 46
        return ZStack {
            // The ring, sidewall, and cap remain concentric in the straight-on pose.
            Circle().fill(LinearGradient(colors: [Color(white: 0.48), .black, Color(white: 0.26), .black], startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().inset(by: 4 * detailScale)
                .fill(RadialGradient(colors: [color, color.opacity(0.8), .black.opacity(0.75)], center: .center, startRadius: diameter * 0.29, endRadius: diameter * 0.48))
            Circle().inset(by: 8 * detailScale)
                .fill(RadialGradient(stops: [.init(color: color, location: 0), .init(color: color, location: 0.65), .init(color: .black.opacity(0.48), location: 1)], center: .center, startRadius: 0, endRadius: diameter * 0.52))
                .overlay(Circle().inset(by: 8 * detailScale).fill(LinearGradient(colors: [.white.opacity(0.26), .clear, .black.opacity(0.12)], startPoint: .top, endPoint: .bottom)))
            // A broad soft reflection plus a sharp glint gives the cap a polished dome.
            Ellipse().fill(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                .frame(width: diameter * 0.58, height: diameter * 0.30)
                .offset(y: -diameter * 0.15)
                .blur(radius: diameter * 0.012)
            Ellipse().fill(.white.opacity(0.88))
                .frame(width: diameter * 0.29, height: diameter * 0.065)
                .rotationEffect(.degrees(-12))
                .offset(x: -diameter * 0.055, y: -diameter * 0.245)
                .blur(radius: 0.35 * detailScale)
            Circle().inset(by: 7 * detailScale).stroke(.white.opacity(0.48), lineWidth: detailScale)
            Circle().inset(by: 10 * detailScale).trim(from: 0.06, to: 0.39)
                .stroke(.white.opacity(0.22), style: StrokeStyle(lineWidth: detailScale, lineCap: .round))
        }
        .frame(width: diameter, height: diameter)
    }

    private func utilityButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Capsule().fill(isPartiallyFolded
                    ? AnyShapeStyle(LinearGradient(colors: [Color(white: 0.34), Color(white: 0.12)], startPoint: .top, endPoint: .bottom))
                    : AnyShapeStyle(RadialGradient(colors: [Color(white: 0.29), Color(white: 0.12)], center: .center, startRadius: 0, endRadius: duo ? 34 : 23)))
                    .overlay(Capsule().stroke(.black, lineWidth: 3))
                    .overlay(Capsule().inset(by: 3).stroke(.white.opacity(0.13)))
                    .frame(width: duo ? 66 : 43, height: duo ? 24 : 18)
                    .shadow(color: .black, radius: 2, x: 0, y: isPartiallyFolded ? 3 : 0)
                    .animation(.easeInOut(duration: 0.22), value: isPartiallyFolded)
                Text(label).font(.system(size: duo ? 12 : 9, weight: .black, design: .monospaced)).foregroundStyle(CabinetTrim.cream)
            }.frame(minWidth: 44, minHeight: 44)
        }.buttonStyle(CabinetPressStyle(isAngled: isPartiallyFolded))
    }

    private var screw: some View {
        Circle().fill(LinearGradient(colors: [Color(white: 0.5), .black, Color(white: 0.4)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay { Rectangle().fill(.black).frame(width: duo ? 6 : 4, height: 1).rotationEffect(.degrees(-35)) }
            .frame(width: duo ? 10 : 6, height: duo ? 10 : 6)
    }

    private var speaker: some View {
        VStack(spacing: duo ? 5 : 3) {
            ForEach(0..<3) { _ in Capsule().fill(.black).frame(height: duo ? 4 : 3).shadow(color: .white.opacity(0.1), radius: 0, y: 1) }
        }
    }
}

struct CabinetPressStyle: ButtonStyle {
    var onPressChanged: ((Bool) -> Void)? = nil
    var isAngled = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .offset(y: configuration.isPressed && isAngled ? 3 : 0)
            .brightness(configuration.isPressed ? -0.1 : 0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, pressed in onPressChanged?(pressed) }
            .onDisappear { onPressChanged?(false) }
    }
}

private struct ArcadeButtonPerspective: ViewModifier {
    let isPartiallyFolded: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isPartiallyFolded {
            content.rotation3DEffect(.degrees(12), axis: (x: 1, y: 0, z: 0), perspective: 0.2)
        } else {
            content
        }
    }
}
