import SwiftUI

struct GamepadView: View {
    @EnvironmentObject var daemonBridge: DaemonBridge
    @EnvironmentObject var controllerStore: ControllerStore
    @AppStorage("railBinding.leftSL") private var leftSLBinding = RailBindingTarget.none.rawValue
    @AppStorage("railBinding.leftSR") private var leftSRBinding = RailBindingTarget.none.rawValue
    @AppStorage("railBinding.rightSL") private var rightSLBinding = RailBindingTarget.none.rawValue
    @AppStorage("railBinding.rightSR") private var rightSRBinding = RailBindingTarget.none.rawValue
    @AppStorage("splitMode") private var splitMode = false
    @AppStorage("splitSwap") private var splitSwap = false
    @AppStorage("joycon.colorway") private var colorwayName = JoyConColorway.launch.rawValue
    @State private var captureSource: RailButtonSource?
    @State private var captureNeedsRelease = false
    @Environment(\.isActivePane) private var isActivePane

    private var leftController: ControllerState? {
        controllerStore.controllers.first { $0.side == "left" }
    }

    private var rightController: ControllerState? {
        controllerStore.controllers.first { $0.side == "right" }
    }

    private var primaryController: ControllerState? {
        leftController ?? rightController ?? controllerStore.controllers.first
    }

    private var leftButtons: UInt32 {
        leftController?.leftButtons ?? primaryController?.leftButtons ?? 0
    }

    private var rightButtons: UInt32 {
        rightController?.rightButtons ?? primaryController?.rightButtons ?? 0
    }

    private var leftStick: (x: Int16, y: Int16) {
        (leftController?.leftStickX ?? primaryController?.leftStickX ?? 0,
         leftController?.leftStickY ?? primaryController?.leftStickY ?? 0)
    }

    private var rightStick: (x: Int16, y: Int16) {
        // Show what the game receives (physical stick + gyro aiming), falling
        // back to the physical stick when no gamepad report is being sent.
        let source = rightController ?? primaryController
        return (source?.outputRightStickX ?? source?.rightStickX ?? 0,
                source?.outputRightStickY ?? source?.rightStickY ?? 0)
    }

    private var triggerL: UInt8 {
        leftController?.triggerL ?? primaryController?.triggerL ?? 0
    }

    private var triggerR: UInt8 {
        rightController?.triggerR ?? primaryController?.triggerR ?? 0
    }

    var body: some View {
        Group {
            if primaryController == nil {
                emptyState
            } else {
                // While the pane is hidden the key is constant, so nothing
                // below is redrawn however busy the controller is.
                Memo([isActivePane ? AnyHashable(controllerStore.revision) : AnyHashable(false),
                      leftSLBinding, leftSRBinding, rightSLBinding, rightSRBinding,
                      captureSource?.rawValue ?? "", splitMode, splitSwap, colorwayName]) {
                    // Each Joy-Con is equatable, so only the one that changed is redrawn.
                    DetailPage {
                        if splitMode {
                            // Rail bindings, L/R and ZL/ZR are not used by the daemon's split path.
                            splitSurface
                        } else {
                            handheld
                        }
                    }
                }
                .equatable()
            }
        }
        .transaction { transaction in
            transaction.animation = nil
        }
        .onAppear {
            syncRailBindings()
        }
        .onChange(of: buttonSnapshotKey) { _ in
            handleCaptureUpdate()
        }
        .onChange(of: leftSLBinding) { _ in syncRailBindings() }
        .onChange(of: leftSRBinding) { _ in syncRailBindings() }
        .onChange(of: rightSLBinding) { _ in syncRailBindings() }
        .onChange(of: rightSRBinding) { _ in syncRailBindings() }
    }

    private var emptyState: some View {
        EmptyState("No Controller Connected",
                   systemImage: "gamecontroller",
                   message: splitMode ? "Connect a Joy-Con 2 to see each player's gamepad."
                                      : "Connect a Joy-Con 2 to see the combined gamepad report.")
    }

    // MARK: - One player: both Joy-Con attached to a screen

    private var colorway: JoyConColorway { JoyConColorway(rawValue: colorwayName) ?? .launch }

    // The stage's Joy-Con sit on each side of this screen.
    private var handheld: some View {
        console
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
    }

    /// The console from the front, a still of a 3D model, with the report on its screen.
    private var console: some View {
        Image(nsImage: NSImage(named: "Console") ?? NSImage())
            .resizable()
            .aspectRatio(contentMode: .fit)
            .accessibilityHidden(true)
            .overlay {
                GeometryReader { picture in
                    // The panel takes 0.9865 of the picture's width and 0.8902 of its height, from 0.0584 down.
                    screen
                        .frame(width: 760, height: 398)
                        .scaleEffect(picture.size.width * 0.9865 / 760)
                        .position(x: picture.size.width / 2, y: picture.size.height * (0.0584 + 0.8902 / 2))
                }
            }
    }

    // Laid out at one size and scaled with the console. Dark in both appearances.
    private var screen: some View {
        VStack(spacing: 14) {
            ScreenStatus()

            HStack(spacing: 56) {
                StickPad(title: "Left Stick", x: leftStick.x, y: leftStick.y, color: Color(nsColor: colorway.accent(left: true)))
                StickPad(title: "Right Stick", x: rightStick.x, y: rightStick.y, color: Color(nsColor: colorway.accent(left: false)))
            }

            HStack(spacing: 24) {
                TriggerMeter(title: "ZL", value: triggerL, color: Color(nsColor: colorway.accent(left: true)))
                TriggerMeter(title: "ZR", value: triggerR, color: Color(nsColor: colorway.accent(left: false)))
            }

            Spacer(minLength: 0)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(RailButtonSource.allCases) { source in
                    railChip(source)
                }
            }

            Text(captureSource.map { "Press a button to bind \($0.title)" }
                 ?? "Click a side rail button to bind it")
                .font(.caption)
                .foregroundStyle(captureSource == nil ? Color.secondary : .orange)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark)
    }

    private func railChip(_ source: RailButtonSource) -> some View {
        let target = RailBindingTarget(rawValue: bindingValue(for: source)) ?? .none
        let listening = captureSource == source
        let held = source.isPressed(leftButtons: leftButtons, rightButtons: rightButtons)
        return HStack(spacing: 6) {
            Button {
                beginCapture(for: source)
            } label: {
                HStack {
                    Text(source.title)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Text(listening ? "Listening" : target.displayName)
                        .fontWeight(.bold)
                }
                .lineLimit(1)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Click, then press what \(source.title) should send")

            if target != .none {
                Button {
                    setBinding(.none, for: source)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear \(source.title)")
                .accessibilityLabel("Clear \(source.title)")
            }
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(held ? source.sideColor.opacity(0.45) : Color.white.opacity(0.09), in: Capsule())
        .overlay(Capsule().strokeBorder(listening ? Color.orange : .clear, lineWidth: 2))
    }

    // MARK: - Two players

    // Same assignment as playerForSide() in main.mm.
    private var splitSurface: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Two Players · Joy-Con Held Sideways")
                .font(.headline)
            SidewaysPadView(player: 1, isLeft: !splitSwap, controller: splitSwap ? rightController : leftController,
                            colorway: colorway)
                .equatable()
            SidewaysPadView(player: 2, isLeft: splitSwap, controller: splitSwap ? leftController : rightController,
                            colorway: colorway)
                .equatable()
        }
    }

    private var buttonSnapshotKey: String {
        "\(leftButtons):\(rightButtons)"
    }

    private var railBindingsPayload: [String: String] {
        [
            "leftSL": leftSLBinding,
            "leftSR": leftSRBinding,
            "rightSL": rightSLBinding,
            "rightSR": rightSRBinding
        ]
    }

    private func bindingValue(for source: RailButtonSource) -> String {
        switch source {
        case .leftSL: return leftSLBinding
        case .leftSR: return leftSRBinding
        case .rightSL: return rightSLBinding
        case .rightSR: return rightSRBinding
        }
    }

    private func setBinding(_ target: RailBindingTarget, for source: RailButtonSource) {
        switch source {
        case .leftSL: leftSLBinding = target.rawValue
        case .leftSR: leftSRBinding = target.rawValue
        case .rightSL: rightSLBinding = target.rawValue
        case .rightSR: rightSRBinding = target.rawValue
        }
    }

    private func syncRailBindings() {
        daemonBridge.setRailBindings(railBindingsPayload)
    }

    private func beginCapture(for source: RailButtonSource) {
        captureSource = source
        captureNeedsRelease = RailBindingTarget.detect(leftButtons: leftButtons, rightButtons: rightButtons) != nil
        handleCaptureUpdate()
    }

    private func handleCaptureUpdate() {
        guard let source = captureSource else { return }
        let target = RailBindingTarget.detect(leftButtons: leftButtons, rightButtons: rightButtons)
        if captureNeedsRelease {
            if target == nil {
                captureNeedsRelease = false
            }
            return
        }
        guard let target else { return }
        setBinding(target, for: source)
        captureSource = nil
        captureNeedsRelease = false
    }
}

/// Player number and batteries at the top of the console screen. Battery changes
/// rarely, so this reads the low-rate store.
private struct ScreenStatus: View {
    @EnvironmentObject private var overview: ControllerOverviewStore

    var body: some View {
        HStack {
            Text("P1")
                .foregroundStyle(SwitchColor.joyConBlue)
            Spacer()
            Text("\(battery("left", "L")) · \(battery("right", "R"))")
                .monospacedDigit()
        }
        .font(.callout.weight(.bold))
    }

    private func battery(_ side: String, _ letter: String) -> String {
        guard let controller = overview.controllers.first(where: { $0.side == side }),
              controller.isConnected else { return "\(letter) missing" }
        return controller.batteryLevel.map { "\(letter) \(Int($0))%" } ?? "\(letter) ?"
    }
}

private struct StickPad: View {
    let title: String
    let x: Int16
    let y: Int16
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().strokeBorder(Color.white.opacity(0.2), lineWidth: 1.5)
                Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
                Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1)
                Circle()
                    .fill(color)
                    .frame(width: 22, height: 22)
                    // Y is not negated: the decoder's Y already points down, like
                    // the screen's. X is correct as it is: tilt right, dot goes right.
                    .offset(x: CGFloat(x) / 32767 * 48, y: CGFloat(y) / 32767 * 48)
            }
            .frame(width: 120, height: 120)

            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("\(x), \(y)")
                .font(.callout.weight(.bold))
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

private struct TriggerMeter: View {
    let title: String
    let value: UInt8
    let color: Color

    var body: some View {
        VStack(spacing: 5) {
            HStack {
                Text(title)
                Spacer()
                Text("\(value)")
                    .monospacedDigit()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.12))
                    Capsule()
                        .fill(color)
                        .frame(width: proxy.size.width * CGFloat(value) / 255)
                }
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .combine)
    }
}

private enum RailButtonSource: String, CaseIterable, Identifiable {
    case leftSL
    case leftSR
    case rightSL
    case rightSR

    var id: String { rawValue }

    var title: String {
        switch self {
        case .leftSL: return "Left SL"
        case .leftSR: return "Left SR"
        case .rightSL: return "Right SL"
        case .rightSR: return "Right SR"
        }
    }

    var sideColor: Color {
        switch self {
        case .leftSL, .leftSR: return SwitchColor.joyConBlue
        case .rightSL, .rightSR: return SwitchColor.joyConRed
        }
    }

    func isPressed(leftButtons: UInt32, rightButtons: UInt32) -> Bool {
        switch self {
        case .leftSL: return leftButtons & 0x0020 != 0
        case .leftSR: return leftButtons & 0x0010 != 0
        case .rightSL: return rightButtons & 0x002000 != 0
        case .rightSR: return rightButtons & 0x001000 != 0
        }
    }
}

private enum RailBindingTarget: String, CaseIterable, Identifiable {
    case none
    case cross
    case circle
    case square
    case triangle
    case l1
    case r1
    case l2
    case r2
    case share
    case options
    case l3
    case r3
    case dpadUp
    case dpadDown
    case dpadLeft
    case dpadRight
    case home
    case capture

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: return "No output"
        case .cross: return "Cross"
        case .circle: return "Circle"
        case .square: return "Square"
        case .triangle: return "Triangle"
        case .l1: return "L1"
        case .r1: return "R1"
        case .l2: return "L2"
        case .r2: return "R2"
        case .share: return "Share"
        case .options: return "Options"
        case .l3: return "L3"
        case .r3: return "R3"
        case .dpadUp: return "D-pad Up"
        case .dpadDown: return "D-pad Down"
        case .dpadLeft: return "D-pad Left"
        case .dpadRight: return "D-pad Right"
        case .home: return "Home"
        case .capture: return "Capture"
        }
    }

    static func detect(leftButtons: UInt32, rightButtons: UInt32) -> RailBindingTarget? {
        if rightButtons & 0x000400 != 0 { return .cross }
        if rightButtons & 0x000800 != 0 { return .circle }
        if rightButtons & 0x000100 != 0 { return .square }
        if rightButtons & 0x000200 != 0 { return .triangle }
        if leftButtons & 0x0040 != 0 { return .l1 }
        if rightButtons & 0x004000 != 0 { return .r1 }
        if leftButtons & 0x0080 != 0 { return .l2 }
        if rightButtons & 0x008000 != 0 { return .r2 }
        if leftButtons & 0x0100 != 0 { return .share }
        if rightButtons & 0x000002 != 0 { return .options }
        if leftButtons & 0x0800 != 0 { return .l3 }
        if rightButtons & 0x000004 != 0 { return .r3 }
        if leftButtons & 0x0002 != 0 { return .dpadUp }
        if leftButtons & 0x0001 != 0 { return .dpadDown }
        if leftButtons & 0x0008 != 0 { return .dpadLeft }
        if leftButtons & 0x0004 != 0 { return .dpadRight }
        if rightButtons & 0x000010 != 0 { return .home }
        if leftButtons & 0x2000 != 0 { return .capture }
        return nil
    }
}

/// One Joy-Con held sideways (rail up, stick on the left), drawn as the DualSense main.mm emits
/// for it in --split mode. Masks and stick rotation are copied from the split branch there.
private struct SidewaysPadView: View, Equatable {
    let player: Int
    let isLeft: Bool
    let controller: ControllerState?
    let colorway: JoyConColorway

    private var buttons: UInt32 {
        (isLeft ? controller?.leftButtons : controller?.rightButtons) ?? 0
    }

    // (mask, physical label) for the buttons that land west / north / east / south once turned.
    private var face: [(mask: UInt32, label: String)] {
        isLeft
            ? [(0x0002, "Up"), (0x0004, "Right"), (0x0001, "Down"), (0x0008, "Left")]   // turned counterclockwise
            : [(0x0400, "B"), (0x0100, "Y"), (0x0200, "X"), (0x0800, "A")]             // turned clockwise
    }

    // Every input this pad sends: Joy-Con button, DualSense output.
    private var mappings: [(mask: UInt32, label: String, output: String)] {
        [
            (isLeft ? 0x0020 : 0x2000, "SL", "L1"),
            (isLeft ? 0x0010 : 0x1000, "SR", "R1"),
            (face[3].mask, face[3].label, "×"),
            (face[2].mask, face[2].label, "○"),
            (face[0].mask, face[0].label, "□"),
            (face[1].mask, face[1].label, "△"),
            (isLeft ? 0x0100 : 0x0002, isLeft ? "−" : "+", "Options"),
            (isLeft ? 0x2000 : 0x0010, isLeft ? "Capture" : "Home", "PS"),
            (isLeft ? 0x0800 : 0x0004, "Stick Click", "L3"),
        ]
    }

    // The upright stick turned a quarter with the Joy-Con, as main.mm sends it (stickLX/LY).
    private var stick: (x: Int16, y: Int16) {
        guard let controller else { return (0, 0) }
        return isLeft
            ? (controller.leftStickY, 0 &- controller.leftStickX)
            : (0 &- controller.rightStickY, controller.rightStickX)
    }

    // Redraw only when something this pad draws changes, not on every sample.
    static func == (a: SidewaysPadView, b: SidewaysPadView) -> Bool {
        a.player == b.player && a.isLeft == b.isLeft && a.colorway == b.colorway
            && a.buttons == b.buttons && a.stick == b.stick
            && a.controller?.status == b.controller?.status
            && a.controller?.isConnected == b.controller?.isConnected
    }

    private var accent: Color { Color(nsColor: colorway.accent(left: isLeft)) }

    var body: some View {
        Card {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Player \(player)")
                        .font(.title3.weight(.bold))
                    Text("\(isLeft ? "Left" : "Right") Joy-Con → DualSense \(player) · Stick → Left Stick \(stick.x), \(stick.y)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Spacer()
                StatusBadge(title: controller?.statusText ?? "Disconnected",
                            color: controller?.statusColor ?? .red)
            }

            HStack(spacing: 16) {
                FitWidth(size: CGSize(width: JoyConView.size.height, height: JoyConView.size.width)) {
                    JoyConView(isLeft: isLeft, sideways: true, player: controller?.isConnected == true ? player : 0, buttons: buttons, stickX: stick.x, stickY: stick.y, colorway: colorway)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity)
                .background(colorway.backdrop(left: isLeft),
                            in: RoundedRectangle(cornerRadius: Layout.wellRadius, style: .continuous))

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible())], spacing: 2) {
                    ForEach(mappings, id: \.label) { mapping in
                        let lit = buttons & mapping.mask != 0
                        HStack {
                            Text(mapping.label).foregroundStyle(lit ? .primary : .secondary)
                            Spacer(minLength: 4)
                            Text(mapping.output).fontWeight(lit ? .bold : .regular)
                        }
                        .font(.callout)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(lit ? accent.opacity(0.4) : .clear,
                                    in: RoundedRectangle(cornerRadius: 4))
                        .accessibilityElement(children: .combine)
                        .accessibilityValue(lit ? "Pressed" : "")
                    }
                }
                .frame(width: 250)
            }
            .opacity(controller?.isConnected == true ? 1 : 0.45)
        }
    }
}

#Preview {
    GamepadView()
        .environmentObject(DaemonBridge.shared)
        .environmentObject(DaemonBridge.shared.controllerStore)
        .environmentObject(DaemonBridge.shared.overviewStore)
        .frame(width: 800, height: 600)
}
