import SwiftUI

struct GameScreen: View {
    @ObservedObject var model: ArcadeModel

    var body: some View {
        Canvas { context, size in
            let painter = ArcadePainter(context: context, size: size)
            painter.draw(model: model)
        }
        .background(Color(red: 0.012, green: 0.016, blue: 0.024))
        .overlay {
            GeometryReader { geometry in
                Path { path in
                    for y in stride(from: 0.0, through: geometry.size.height, by: 3) {
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: geometry.size.width, y: y))
                    }
                }.stroke(.black.opacity(0.15), lineWidth: 1)
            }.allowsHitTesting(false)
        }
        .overlay {
            RadialGradient(colors: [.clear, .black.opacity(0.25)], center: .center, startRadius: 70, endRadius: 450)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(model.selectedGame.rawValue). Score \(model.score). \(model.playing ? "Playing" : "Paused").")
    }
}

@MainActor
private struct ArcadePainter {
    var context: GraphicsContext
    let size: CGSize
    var scale: CGFloat { size.width / 600 }
    var cyan: Color { Color(red: 0.08, green: 0.89, blue: 0.93) }

    func draw(model: ArcadeModel) {
        text("1UP", x: 0.13, y: 0.043, color: CabinetInk.red, size: 21)
        text(String(format: "%06d", model.score), x: 0.13, y: 0.095, size: 22)
        text("HIGH SCORE", x: 0.49, y: 0.043, color: CabinetInk.red, size: 21)
        text("078600", x: 0.49, y: 0.095, size: 22)
        text("L–02", x: 0.88, y: 0.065, color: Color(red: 0.2, green: 0.3, blue: 1), size: 22)

        // Ladders sit behind the girders, as on a physical arcade cabinet.
        ladder(x: 0.22, top: 0.64, bottom: 0.84)
        ladder(x: 0.59, top: 0.66, bottom: 0.87)
        ladder(x: 0.80, top: 0.63, bottom: 0.90)
        ladder(x: 0.38, top: 0.43, bottom: 0.65)
        ladder(x: 0.89, top: 0.46, bottom: 0.60)
        ladder(x: 0.67, top: 0.30, bottom: 0.45)
        ladder(x: 0.39, top: 0.17, bottom: 0.44)
        platform(from: CGPoint(x: 0.08, y: 0.43), to: CGPoint(x: 0.95, y: 0.47), color: model.selectedGame.platformColor)
        platform(from: CGPoint(x: 0.15, y: 0.66), to: CGPoint(x: 0.98, y: 0.60), color: model.selectedGame.platformColor)
        platform(from: CGPoint(x: 0.08, y: 0.84), to: CGPoint(x: 0.98, y: 0.91), color: model.selectedGame.platformColor)
        platform(from: CGPoint(x: 0.46, y: 0.30), to: CGPoint(x: 0.69, y: 0.30), color: model.selectedGame.platformColor)

        // Original pixel characters and cabinet art; no external assets required.
        sprite(Self.gorilla, x: 0.17, bottom: 0.432, pixel: 5.0)
        sprite(Self.princess, x: 0.52, bottom: 0.285, pixel: 3.0)
        sprite(Self.runner, x: model.playerX, bottom: 0.84 + (model.playerX - 0.08) * 0.077 - model.jumpHeight, pixel: 3.4)
        barrel(x: 0.105, y: 0.338, radius: 13, rotation: 0)
        barrel(x: 0.105, y: 0.398, radius: 13, rotation: 0)
        let phase = model.elapsed * 0.07
        for index in 0..<4 {
            let fraction = (Double(index) * 0.24 + phase).truncatingRemainder(dividingBy: 0.78)
            let x = 0.17 + fraction
            let row = index % 2
            let y = row == 0 ? 0.405 + (x - 0.08) * 0.046 : 0.63 - (x - 0.15) * 0.072
            barrel(x: x, y: y, radius: 14, rotation: model.elapsed * 2 + Double(index))
        }
        sprite(Self.flame, x: 0.84, bottom: 0.89, pixel: 3.0)
        bonusBox()
        text(model.selectedGame.rawValue, x: 0.5, y: 0.98, color: CabinetInk.cream.opacity(0.4), size: 10)
    }

    func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }

    func text(_ value: String, x: CGFloat, y: CGFloat, color: Color = .white, size fontSize: CGFloat) {
        context.draw(Text(value).font(.system(size: fontSize * scale, weight: .black, design: .monospaced)).foregroundStyle(color), at: CGPoint(x: x * size.width, y: y * size.height))
    }

    func platform(from start: CGPoint, to end: CGPoint, color: Color) {
        let a = point(start), b = point(end)
        let thickness = 13 * scale
        var path = Path()
        path.move(to: a); path.addLine(to: b)
        path.move(to: CGPoint(x: a.x, y: a.y + thickness)); path.addLine(to: CGPoint(x: b.x, y: b.y + thickness))
        let segments = Int((b.x - a.x) / (20 * scale))
        for i in 0..<segments {
            let t1 = CGFloat(i) / CGFloat(segments)
            let t2 = CGFloat(i + 1) / CGFloat(segments)
            let p1 = CGPoint(x: a.x + (b.x - a.x) * t1, y: a.y + (b.y - a.y) * t1)
            let p2 = CGPoint(x: a.x + (b.x - a.x) * t2, y: a.y + (b.y - a.y) * t2)
            path.move(to: p1); path.addLine(to: CGPoint(x: p2.x, y: p2.y + thickness))
            path.move(to: CGPoint(x: p1.x, y: p1.y + thickness)); path.addLine(to: p2)
        }
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 3.5 * scale, lineCap: .square))
    }

    func ladder(x: CGFloat, top: CGFloat, bottom: CGFloat) {
        let a = point(CGPoint(x: x, y: top)), b = point(CGPoint(x: x, y: bottom))
        let width = 19 * scale
        var path = Path()
        path.move(to: a); path.addLine(to: b)
        path.move(to: CGPoint(x: a.x + width, y: a.y)); path.addLine(to: CGPoint(x: b.x + width, y: b.y))
        for y in stride(from: a.y + 4 * scale, to: b.y, by: 12 * scale) {
            path.move(to: CGPoint(x: a.x, y: y)); path.addLine(to: CGPoint(x: a.x + width, y: y))
        }
        context.stroke(path, with: .color(cyan), lineWidth: 3.5 * scale)
    }

    func barrel(x: CGFloat, y: CGFloat, radius: CGFloat, rotation: Double) {
        let center = point(CGPoint(x: x, y: y)), r = radius * scale
        var ctx = context
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: .radians(rotation))
        ctx.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)), with: .color(Color(red: 0.72, green: 0.26, blue: 0.04)))
        ctx.stroke(Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)), with: .color(CabinetInk.yellow), lineWidth: 3 * scale)
        ctx.stroke(Path(ellipseIn: CGRect(x: -r * 0.52, y: -r * 0.76, width: r, height: r * 1.5)), with: .color(Color.orange), lineWidth: 2 * scale)
        var band = Path()
        band.move(to: CGPoint(x: -r * 0.6, y: -r * 0.75)); band.addLine(to: CGPoint(x: -r * 0.6, y: r * 0.75))
        band.move(to: CGPoint(x: r * 0.65, y: -r * 0.75)); band.addLine(to: CGPoint(x: r * 0.65, y: r * 0.75))
        ctx.stroke(band, with: .color(Color(red: 0.25, green: 0.54, blue: 0.95)), lineWidth: 2 * scale)
    }

    func bonusBox() {
        let rect = CGRect(x: size.width * 0.77, y: size.height * 0.19, width: size.width * 0.18, height: size.height * 0.12)
        context.stroke(Path(rect), with: .color(CabinetInk.cream), lineWidth: 2 * scale)
        context.stroke(Path(rect.insetBy(dx: 5 * scale, dy: 5 * scale)), with: .color(.pink), lineWidth: 2 * scale)
        text("BONUS", x: 0.86, y: 0.194, color: .pink, size: 19)
        text("3700", x: 0.86, y: 0.265, color: cyan, size: 23)
    }

    func sprite(_ rows: [String], x: CGFloat, bottom: CGFloat, pixel: CGFloat) {
        let palette: [Character: Color] = [
            "r": Color(red: 0.95, green: 0.17, blue: 0.12),
            "b": Color(red: 0.12, green: 0.35, blue: 0.94),
            "s": Color(red: 1, green: 0.69, blue: 0.33),
            "d": Color(red: 0.48, green: 0.12, blue: 0.025),
            "o": Color(red: 0.75, green: 0.25, blue: 0.04),
            "y": CabinetInk.yellow, "w": .white, "k": .black,
            "p": Color(red: 0.93, green: 0.24, blue: 0.66), "l": Color(red: 1, green: 0.65, blue: 0.86)
        ]
        let unit = pixel * scale
        let left = x * size.width
        let top = bottom * size.height - CGFloat(rows.count) * unit
        for (row, line) in rows.enumerated() {
            for (column, cell) in line.enumerated() {
                guard let color = palette[cell] else { continue }
                context.fill(Path(CGRect(x: left + CGFloat(column) * unit, y: top + CGFloat(row) * unit, width: unit + 0.2, height: unit + 0.2)), with: .color(color))
            }
        }
    }

    static let runner = [
        "....rrrrrr......", "...rrrrrrrrr....", "...dddssks......", "..dsdsssksss....",
        "..dsddsssdsss...", "...dssssdddd....", "....ssssss......", "...rrbrrbrr.....",
        "..rrrbrrbrrrr...", ".rrrrbbbbrrrrss.", ".ssrbybbybrssss.", ".sssbbbbbb.sss..",
        "...bbbbbbbb.....", "..bbbb..bbbb....", ".dddd....dddd...", "dddddd..dddddd.."
    ]
    static let princess = [
        ".....yyy......", "....yyyyy.....", "...yyssks.....", "...yyssss.....",
        "....yss.......", "....ppp.......", "...lpppl......", "..slpppls.....",
        "...ppppp......", "...pppppp.....", "..pppppppp....", ".pppppppppp...",
        ".....ss.......", "....pppp......"
    ]
    static let gorilla = [
        "..........oooooo......", ".........ooosssoo.....", ".........ooskskso.....", "......oooosssssso.....",
        ".....ooooosdsdsso.....", "....oooooossssssoo....", "...oooooooswwwsoooo...", "..oooooooossssssoooo..",
        ".oooooooodooooooodooo.", ".oooooooddooooooddoooo", "ooooooodddooooooddoooo", "ooooooodddssssdddooooo",
        "ooooddddddssssddddoooo", "oooodddddssssssdddoooo", "ooooddddssssssssddooo.", ".ssoddddssssssssddoss.",
        "sssoddddooooooooddoss.", "sssoddddooooooooddoss.", "...ooooddd..dddoooo...", "..oooooodd..ddoooooo..",
        ".sssssoodd..ddoosssss.", "sssssss......ssssssss."
    ]
    static let flame = [
        "......r.......", "...r..rr......", "...rr.rr..r...", "..rrrrrr.rr...",
        "..rrryrrrrr...", ".rrryyyrrrrr..", ".rryyyyyrrrr..", "rryyyyyyyrrr..",
        "rryyywyyyrrr..", "rryywwwyyrrr..", ".rywwwwwyrr...", "..yyyyyyy....."
    ]
}
