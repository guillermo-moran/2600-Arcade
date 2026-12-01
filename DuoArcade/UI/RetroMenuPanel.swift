import SwiftUI

/// Data-only menu descriptions, shared by settings and future arcade flows.
struct RetroMenuRow: Identifiable, Equatable {
    let id: String
    let title: String
    var value: String? = nil
    var enabled = true
    var help = ""
}

struct RetroMenuSection: Identifiable, Equatable {
    let id: String
    let title: String
    let rows: [RetroMenuRow]
}

/// The same input controller can drive any RetroMenuPanel. The caller owns values
/// and actions; this class owns focus, directional input, and bounded key repeat.
@MainActor
final class RetroMenuController: ObservableObject {
    @Published private(set) var selectedID = ""
    var onAdjust: ((String, Int) -> Void)?
    var onActivate: ((String) -> Void)?
    var onFocus: (() -> Void)?
    private var rows: [RetroMenuRow] = []
    private var held = Direction.neutral
    private var repeatRemaining: Double = 0

    private enum Direction { case neutral, up, down, left, right }

    func configure(_ rows: [RetroMenuRow]) {
        self.rows = rows
        if !rows.contains(where: { $0.id == selectedID && $0.enabled }) {
            selectedID = rows.first(where: \.enabled)?.id ?? ""
        }
    }

    func focus(_ id: String) {
        guard rows.contains(where: { $0.id == id && $0.enabled }), selectedID != id else { return }
        selectedID = id
        onFocus?()
    }

    func move(x: CGFloat, y: CGFloat) {
        let next: Direction
        if max(abs(x), abs(y)) <= 0.55 { next = .neutral }
        else if abs(y) >= abs(x) { next = y > 0 ? .down : .up }
        else { next = x > 0 ? .right : .left }
        guard next != held else { return }
        held = next
        if next != .neutral { perform(next); repeatRemaining = 0.36 }
    }

    func tick(delta: Double = 1.0 / 30) {
        guard held != .neutral else { return }
        repeatRemaining -= max(0, delta)
        if repeatRemaining <= 0 {
            perform(held)
            repeatRemaining = 0.14
        }
    }

    func resetInput() { held = .neutral; repeatRemaining = 0 }

    func activate() {
        guard rows.contains(where: { $0.id == selectedID && $0.enabled }) else { return }
        onActivate?(selectedID)
    }

    func adjust(_ step: Int) {
        guard rows.contains(where: { $0.id == selectedID && $0.enabled && $0.value != nil }) else { return }
        onAdjust?(selectedID, step)
    }

    private func perform(_ direction: Direction) {
        switch direction {
        case .left: adjust(-1)
        case .right: adjust(1)
        case .up, .down:
            let enabled = rows.filter(\.enabled)
            guard !enabled.isEmpty else { return }
            let index = enabled.firstIndex(where: { $0.id == selectedID }) ?? 0
            let next = (index + (direction == .down ? 1 : -1) + enabled.count) % enabled.count
            focus(enabled[next].id)
        case .neutral: break
        }
    }
}

/// Reusable native SwiftUI arcade panel. It knows nothing about emulator options.
/// Supply sections, a controller, and a back action for each flow that uses it.
struct RetroMenuPanel: View {
    let title: String
    let sections: [RetroMenuSection]
    @ObservedObject var controller: RetroMenuController
    var onBack: () -> Void
    var controlHint = "STICK: MOVE / CHANGE"
    var message: String? = nil

    private var rows: [RetroMenuRow] { sections.flatMap(\.rows) }

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < 380
            VStack(spacing: 0) {
                HStack {
                    Text(title.uppercased())
                        .font(.system(size: compact ? 16 : 20, weight: .black, design: .monospaced)).tracking(2)
                    Spacer()
                    Button("BACK", action: onBack)
                        .font(.system(size: compact ? 11 : 13, weight: .bold, design: .monospaced))
                        .frame(minWidth: 44, minHeight: 44)
                }
                .foregroundStyle(CabinetInk.cream).padding(.horizontal, 14)
                .overlay(alignment: .bottom) { Rectangle().fill(CabinetInk.yellow.opacity(0.4)).frame(height: 1) }

                if let message {
                    ScrollView {
                        Text(message)
                            .font(.system(size: compact ? 12 : 14, design: .monospaced))
                            .foregroundStyle(CabinetInk.cream.opacity(0.85))
                            .lineSpacing(4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(18)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("retroMenuMessage")
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(sections) { section in
                                if !section.title.isEmpty {
                                    Text(section.title.uppercased())
                                        .font(.system(size: compact ? 10 : 11, weight: .black, design: .monospaced))
                                        .tracking(2).foregroundStyle(CabinetInk.red)
                                        .padding(.top, 10).padding(.horizontal, 9)
                                }
                                ForEach(section.rows) { row in
                                    menuRow(row, compact: compact).id(row.id)
                                }
                            }
                        }.padding(10)
                    }
                    .onChange(of: controller.selectedID) { _, selected in
                        withAnimation(.easeOut(duration: 0.16)) { proxy.scrollTo(selected, anchor: .center) }
                    }
                    .onAppear {
                        controller.configure(rows)
                        proxy.scrollTo(controller.selectedID, anchor: .center)
                    }
                    .onChange(of: sections) { _, _ in controller.configure(rows) }
                }
                // Confirmation prose scrolls independently; its actions stay
                // visible even on short displays or with larger text sizes.
                .frame(maxHeight: message == nil ? .infinity : CGFloat(rows.count * 52 + 20))

                VStack(alignment: .leading, spacing: 5) {
                    if geometry.size.height > 330, let hint = rows.first(where: { $0.id == controller.selectedID })?.help, !hint.isEmpty {
                        Text(hint).font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.5)).lineLimit(2).frame(height: 30, alignment: .topLeading)
                    }
                    HStack(spacing: 12) {
                        Text(controlHint).lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 0)
                        Label(rows.first(where: { $0.id == controller.selectedID })?.value == nil ? "SELECT" : "NEXT", systemImage: "a.circle")
                        Label("BACK", systemImage: "b.circle")
                    }.font(.system(size: compact ? 8 : 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(CabinetInk.cream.opacity(0.75))
                }.padding(.horizontal, 14).padding(.vertical, 8)
                    .overlay(alignment: .top) { Rectangle().fill(CabinetInk.yellow.opacity(0.2)).frame(height: 1) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(red: 0.015, green: 0.022, blue: 0.03))
        }
        .accessibilityIdentifier("retroMenuPanel")
    }

    private func menuRow(_ row: RetroMenuRow, compact: Bool) -> some View {
        let selected = row.id == controller.selectedID
        return HStack(spacing: 4) {
            Button {
                controller.focus(row.id)
                controller.activate()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill").font(.system(size: 9))
                        .opacity(selected ? 1 : 0).frame(width: 10)
                    Text(row.title.uppercased()).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }.frame(maxWidth: .infinity, minHeight: 44)
            }
            if let value = row.value {
                Button { controller.focus(row.id); controller.adjust(-1) } label: {
                    Image(systemName: "chevron.left").frame(width: compact ? 23 : 28, height: 44)
                }.accessibilityLabel("Decrease \(row.title)")
                Text(value.uppercased()).lineLimit(1).minimumScaleFactor(0.65)
                    .frame(minWidth: compact ? 45 : 70)
                    .accessibilityLabel("\(row.title): \(value)")
                Button { controller.focus(row.id); controller.adjust(1) } label: {
                    Image(systemName: "chevron.right").frame(width: compact ? 23 : 28, height: 44)
                }.accessibilityLabel("Increase \(row.title)")
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: compact ? 11 : 13, weight: selected ? .black : .semibold, design: .monospaced))
        .foregroundStyle(selected ? CabinetInk.yellow : CabinetInk.cream.opacity(0.8))
        .padding(.horizontal, 8)
        .background(selected ? CabinetInk.yellow.opacity(0.11) : Color.white.opacity(0.025), in: RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(selected ? CabinetInk.yellow.opacity(0.8) : .clear, lineWidth: 1))
        .opacity(row.enabled ? 1 : 0.3).disabled(!row.enabled)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(row.id)
    }
}
