import SwiftUI
import IOKit.hid

// The Controllers page is the two Joy-Con themselves (JoyConStage); the pane
// only has something to say when Bluetooth is missing.
struct ControllersView: View {
    @EnvironmentObject var daemonBridge: DaemonBridge
    // Status, battery and packet totals: the low-rate store is plenty.
    @EnvironmentObject var controllerStore: ControllerOverviewStore

    var body: some View {
        if controllerStore.controllers.isEmpty && daemonBridge.bluetoothProblem != nil {
            emptyState
        }
    }

    private var emptyState: some View {
        let problem = daemonBridge.bluetoothProblem
        return EmptyState(problem == nil ? "No Controllers Connected" : "Bluetooth Unavailable",
                          systemImage: problem == nil ? "dot.radiowaves.left.and.right" : "exclamationmark.triangle",
                          message: problem ?? "Hold SYNC on each Joy-Con 2.") {
            if problem != nil {
                Button {
                    NSWorkspace.shared.open(URL(string: daemonBridge.bluetoothUnauthorized
                        ? "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth"
                        : "x-apple.systempreferences:com.apple.BluetoothSettings")!)
                } label: {
                    Label("Open Bluetooth Settings", systemImage: "gear")
                }
            }
            Button {
                daemonBridge.restartDaemon()
            } label: {
                Label("Restart Scan", systemImage: "arrow.clockwise")
            }
        }
    }
}

/// The Joy-Con color sets as dots, left and right half, for the middle of the toolbar.
struct ColorwayBar: View {
    @AppStorage("joycon.colorway") private var colorwayName = JoyConColorway.launch.rawValue

    var body: some View {
        HStack(spacing: 12) {
            ForEach(JoyConColorway.allCases) { colorway in
                let selected = colorway.rawValue == colorwayName
                Button {
                    colorwayName = colorway.rawValue
                } label: {
                    HStack(spacing: 0) {
                        colorway.backdrop(left: true)
                        colorway.backdrop(left: false)
                    }
                    .frame(width: 22, height: 22)
                    .clipShape(Circle())
                    .padding(3)
                    .overlay(Circle().strokeBorder(Color.primary, lineWidth: selected ? 2 : 0))
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(colorway.name)
                .accessibilityLabel("Joy-Con colors: \(colorway.name)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 6)
    }
}

// Shared by the controller cards and the two-player Gamepad view.
extension ControllerState {
    var statusText: String {
        switch status {
        case "scanning": return "Scanning"
        case "queued": return "Queued"
        case "connecting": return "Connecting"
        case "bleConnected": return "BLE linked"
        case "servicesReady": return "Services ready"
        case "initializing": return "Initializing"
        case "ready": return "Ready"
        case "streaming": return "Streaming"
        case "commandTimeout": return "Command timeout"
        case "connectFailed": return "Connect failed"
        case "writeFailed": return "Write failed"
        case "disconnected": return "Disconnected"
        case "daemonStopped": return "Daemon stopped"
        default: return isConnected ? "BLE Active" : "Offline"
        }
    }

    var statusColor: Color {
        switch status {
        case "ready": return .green
        case "streaming", "bleConnected", "servicesReady", "initializing", "connecting", "queued": return .blue
        case "commandTimeout": return .orange
        case "connectFailed", "writeFailed", "disconnected", "daemonStopped": return .red
        default: return isConnected ? .green : .secondary
        }
    }

    /// Percentage to show, or nil without any battery reading.
    var batteryLevel: Double? {
        if batteryPercentage >= 0 {
            return batteryPercentage >= 88 ? 100 : batteryPercentage
        }

        guard batteryVoltageValid else { return nil }

        let emptyVoltage = 3.0
        let nominalVoltage = 3.89
        let fullVoltage = 4.45
        let percentage: Double
        if batteryVoltage <= nominalVoltage {
            percentage =
                (batteryVoltage - emptyVoltage)
                / (nominalVoltage - emptyVoltage) * 50
        } else {
            percentage =
                50
                + (batteryVoltage - nominalVoltage)
                / (fullVoltage - nominalVoltage) * 50
        }
        return max(0, min(100, percentage))
    }
}

/// The toolbar button for the player mode and order.
struct PlayerOrderButton: View {
    let daemonBridge: DaemonBridge
    @AppStorage("splitMode") private var splitMode = false
    @State private var showsPlayerOrder = false

    var body: some View {
        Button {
            showsPlayerOrder = true
        } label: {
            Label(splitMode ? "Two Players" : "One Player", systemImage: splitMode ? "person.2" : "person")
        }
        .labelStyle(.toolbarButton)
        .help("Player mode and order")
        // Out of the way of the Joy-Con, which rearrange under it.
        .onChange(of: splitMode) { _ in showsPlayerOrder = false }
        .popover(isPresented: $showsPlayerOrder, arrowEdge: .bottom) {
            PlayerOrderSection()
                .environmentObject(daemonBridge)
                .padding(8)
                .frame(width: 420)
                // Lets the explanations wrap instead of being cut off.
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The two Joy-Con, on screen on every page. Together on Controllers (one above
/// the other, held sideways, with two players); on the others they part and the page opens between them.
struct JoyConStage: View {
    enum Placement: Equatable { case together, apart, away }
    /// Room a page leaves on each side for a parted Joy-Con.
    static let sideWidth: CGFloat = 150
    static let pageWidth: CGFloat = 1120

    let section: AppSection
    let placement: Placement
    @EnvironmentObject var daemonBridge: DaemonBridge
    @EnvironmentObject var overview: ControllerOverviewStore
    @AppStorage("splitMode") private var splitMode = false
    @AppStorage("splitSwap") private var splitSwap = false
    @AppStorage("joycon.colorway") private var colorwayName = JoyConColorway.launch.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { space in
            ZStack {
                joyCon(isLeft: true, in: space.size)
                joyCon(isLeft: false, in: space.size)
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.78), value: placement)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: [splitMode, splitSwap])
        // Coming to the Gyro page, wherever a Joy-Con points is straight ahead.
        .onChange(of: section) { if $0 == .gyro { HeadingReference.recenterJoyCon() } }
    }

    private func joyCon(isLeft: Bool, in space: CGSize) -> some View {
        let natural = JoyConView.size
        var scale: CGFloat
        let distance: CGFloat // from the middle of the window to this Joy-Con's
        var y = space.height / 2
        let player = splitMode && isLeft == splitSwap ? 2 : 1
        switch placement {
        case .together:
            let gap: CGFloat = 110
            scale = max(0, min(1.15, space.width / (natural.width * 2 + gap), space.height / (natural.height + 80)))
            distance = (natural.width + gap) / 2 * scale
            y -= 20 * scale // room for the caption
        case .apart:
            scale = max(0, min(0.72, (space.height - 40) / natural.height))
            distance = (min(space.width, Self.pageWidth) - Self.sideWidth) / 2
        case .away:
            scale = 0.72
            distance = space.width / 2 + natural.width
        }

        // Two players on Controllers hold them sideways, one above the other, as on Gamepad.
        let stacked = splitMode && placement == .together
        let gap: CGFloat = 80
        let stackedScale = max(0, min(1.15, space.width / (natural.height + 80), space.height / (natural.width * 2 + gap + 80)))
        if stacked {
            scale = stackedScale
            y = space.height / 2 - 20 * scale
        }

        // A controller that has not said its side yet counts as the left one.
        let controller = overview.controllers.first { ($0.side != "right") == isLeft }
        let mouseSide = overview.controllers.first?.mouseActiveSide == "left"

        return Orbit(distance: distance, lift: (natural.width + gap) / 2 * stackedScale, y: y, scale: scale,
                     turn: stacked ? 1 : 0, swap: splitSwap ? 1 : 0,
                     side: isLeft ? -1 : 1, middle: space.width / 2) { turn in
            StageJoyCon(
                controller: controller, isLeft: isLeft,
                player: player,
                colorway: JoyConColorway(rawValue: colorwayName) ?? .launch,
                hint: daemonBridge.isDaemonRunning ? "Hold SYNC to connect" : "Daemon stopped",
                captioned: placement == .together && (turn < 0.01 || turn > 0.99),
                // The Mouse page turns the pointing Joy-Con to show the rail it slides on.
                yaw: section == .mouse && isLeft == mouseSide ? (isLeft ? -0.95 : 0.95) : 0,
                followsMotion: section == .gyro || section == .controllers,
                calm: section == .controllers,
                turn: turn,
                // The NFC reader is in the right one.
                dimmed: section == .nfc && isLeft)
        }
        .opacity(placement == .away ? 0 : 1)
        .accessibilityHidden(placement == .away)
    }
}

/// Places one Joy-Con. From side by side to one above the other, each swings a quarter
/// circle round the middle as it lies down, smaller on the way so the two never touch.
/// Place, size and roll all come from these numbers, so they stay in step.
private struct Orbit<Content: View>: View, Animatable {
    var distance: CGFloat // from the middle, side by side
    var lift: CGFloat // from the middle, stacked
    var y: CGFloat
    var scale: CGFloat
    var turn: CGFloat // 0 side by side, 1 stacked
    var swap: CGFloat // 1 once the players have traded places
    let side: CGFloat // -1 left, 1 right
    let middle: CGFloat
    @ViewBuilder let content: (CGFloat) -> Content

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>,
                                       AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>>> {
        get { AnimatablePair(AnimatablePair(distance, lift), AnimatablePair(AnimatablePair(y, scale), AnimatablePair(turn, swap))) }
        set {
            (distance, lift) = (newValue.first.first, newValue.first.second)
            (y, scale) = (newValue.second.first.first, newValue.second.first.second)
            (turn, swap) = (newValue.second.second.first, newValue.second.second.second)
        }
    }

    var body: some View {
        let angle = turn * .pi / 2
        // Trading places, each goes round its own side.
        let passing = sin(swap * .pi) * turn
        content(turn)
            .scaleEffect(scale * (1 - 0.35 * max(0, sin(turn * .pi))) * (1 - 0.35 * passing))
            .position(x: middle + side * (distance * cos(angle) + 1.3 * lift * passing),
                      y: y + side * lift * cos(swap * .pi) * sin(angle))
    }
}

/// One Joy-Con on the stage. Its name and battery show under the pointer, or
/// by themselves when something needs attention; a click gives the details.
private struct StageJoyCon: View {
    let controller: ControllerState?
    let isLeft: Bool
    let player: Int
    let colorway: JoyConColorway
    let hint: String
    let captioned: Bool
    let yaw: CGFloat
    let followsMotion: Bool
    let calm: Bool
    let turn: CGFloat
    let dimmed: Bool
    @State private var hovering = false
    @State private var showsDetails = false

    private var isConnected: Bool { controller?.isConnected == true }

    private var isStreaming: Bool {
        isConnected && ["ready", "streaming"].contains(controller?.status ?? "")
    }

    private var battery: Double? { controller?.batteryLevel }

    private var lowBattery: Bool { isConnected && (battery ?? 100) <= 20 }

    private var caption: String {
        guard let controller else { return hint }
        guard isStreaming else { return controller.statusText }
        let level = battery.map { "\(Int($0))%" } ?? "battery unknown"
        return "Player \(player) · \(level)" + (lowBattery ? " · Low battery" : "")
    }

    var body: some View {
        LiveJoyCon(id: controller?.id, isLeft: isLeft, colorway: colorway,
                   player: isConnected ? player : 0, yaw: yaw, followsMotion: followsMotion, calm: calm, turn: turn)
            .opacity(isConnected && !dimmed ? 1 : 0.35)
            .onTapGesture { showsDetails = controller != nil }
            .popover(isPresented: $showsDetails, arrowEdge: isLeft ? .leading : .trailing) { details }
            .overlay(alignment: .bottom) {
                Text(caption)
                    .font(.callout.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(lowBattery ? Color.orange : Color.secondary)
                    .fixedSize()
                    .offset(y: 40)
                    .opacity(captioned && (hovering || !isStreaming || lowBattery) ? 1 : 0)
            }
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(isLeft ? "Left" : "Right") Joy-Con, \(caption)")
            .accessibilityAction { showsDetails = controller != nil }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            detailRow("Name", controller?.name ?? "")
            detailRow("Status", controller?.statusText ?? "")
            detailRow("Player", "\(player)")
            detailRow("Battery", battery.map { "\(Int($0))%" } ?? "Unknown")
            detailRow("Address", controller?.macAddress ?? "")
            detailRow("Voltage", validBatteryVoltageText)
            detailRow("Temperature", controllerTemperatureText)
            detailRow("Current", batteryCurrentText)
            detailRow("Packets", "\(controller?.packetCount ?? 0)")
            detailRow("Mouse", mouseText)
        }
        .font(.callout)
        .monospacedDigit()
        .padding(14)
        .frame(width: 300)
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }

    // With mouse mode on, say which Joy-Con drives the pointer; this side's
    // distance shows which controller is on a surface.
    private var mouseText: String {
        guard let controller else { return "" }
        return controller.mouseMode == .off
            ? "Off · Distance \(controller.mouseDistance)"
            : "\(controller.mouseMode.description) · Active: \(controller.mouseActiveSide.capitalized) · d=\(controller.mouseDistance)"
    }

    private var validBatteryVoltageText: String {
        guard let controller, controller.batteryVoltageValid else {
            return "No voltage"
        }
        return String(format: "%.2fV", controller.batteryVoltage)
    }

    private var controllerTemperatureText: String {
        guard let controller, controller.controllerTemperatureValid else {
            return "Unavailable"
        }
        return String(format: "%.1f°C", controller.controllerTemperature)
    }

    private var batteryCurrentText: String {
        guard let controller, controller.batteryCurrentValid else {
            return "No current"
        }
        return String(format: "%.0fmA", controller.batteryCurrent)
    }
}

/// The Joy-Con itself. It alone follows the 30 Hz store, so presses light up
/// without the rest of the page being redrawn.
private struct LiveJoyCon: View {
    let id: ControllerState.ID?
    let isLeft: Bool
    let colorway: JoyConColorway
    let player: Int
    let yaw: CGFloat
    let followsMotion: Bool
    /// Seen from straight above, so lying flat shows the face, and only leaning a little.
    let calm: Bool
    let turn: CGFloat
    @EnvironmentObject var store: ControllerStore
    @AppStorage("gyro.invertRightAxes") private var invertRightAxes = false

    var body: some View {
        let live = store.controllers.first { $0.id == id }
        let pose = followsMotion ? live?.pose(invertRightAxes: invertRightAxes) : nil
        let reference = isLeft ? HeadingReference.left : HeadingReference.right
        let shown = pose.map(reference.apply).map {
            calm ? JoyConPose.restrained($0, limit: .pi / 9) : $0
        }
        JoyCon3DView(isLeft: isLeft, colorway: colorway, player: player,
                     buttons: (isLeft ? live?.leftButtons : live?.rightButtons) ?? 0,
                     stickX: (isLeft ? live?.leftStickX : live?.rightStickX) ?? 0,
                     stickY: (isLeft ? live?.leftStickY : live?.rightStickY) ?? 0,
                     yaw: yaw, orientation: shown, lean: calm ? 0 : .pi / 4,
                     turn: turn)
            .onChange(of: pose) { reference.update($0, at: ProcessInfo.processInfo.systemUptime) }
    }
}

private struct PlayerOrderSection: View {
    @EnvironmentObject var daemonBridge: DaemonBridge
    @AppStorage("splitMode") private var splitMode = false
    @AppStorage("splitSwap") private var splitSwap = false
    @State private var systemControllers: [SystemController] = []

    var body: some View {
        Card("Player Order") {
            Picker("Mode", selection: Binding(
                get: { splitMode },
                set: { enabled in
                    splitMode = enabled
                    daemonBridge.restartDaemon()
                }
            )) {
                Text("One Player").tag(false)
                Text("Two Players").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Text("Changing the mode restarts the daemon. Press a button on each Joy-Con to reconnect.")
                .font(.caption)
                .foregroundColor(.secondary)

            Divider()

            Toggle("Swap Player 1 / Player 2", isOn: Binding(
                get: { splitSwap },
                set: { swapped in
                    splitSwap = swapped
                    daemonBridge.setSplitSwap(swapped)
                }
            ))
            .disabled(!splitMode)
            .help(splitMode
                  ? "Right Joy-Con becomes player 1 and left becomes player 2"
                  : "Only in Two Players mode")

            Button {
                daemonBridge.replugVirtualPads()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { refresh() }
            } label: {
                Label("Re-enumerate After Other Controllers", systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(daemonBridge.virtualPadHotplug == false)
            Text(daemonBridge.virtualPadHotplug == false
                 ? "Needs the new driver: restart the Mac after installing it."
                 : "Use it outside a game: the Joy-Con controllers are removed and added back, so macOS lists them after the other controllers.")
                .font(.caption)
                .foregroundColor(.secondary)

            Divider()

            HStack {
                Text("Controllers Seen by macOS")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Spacer()
                Button("Refresh") { refresh() }
                    .buttonStyle(.borderless)
            }
            if systemControllers.isEmpty {
                Text("None")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                ForEach(Array(systemControllers.enumerated()), id: \.element.id) { index, controller in
                    HStack(spacing: 8) {
                        Text("\(index + 1).")
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                        Text(controller.name)
                        if let label = controller.joyConLabel {
                            Text(label)
                                .font(.caption)
                                .foregroundColor(.accentColor)
                        }
                    }
                    .font(.callout)
                }
            }
        }
        .onAppear { refresh() }
    }

    private func refresh() {
        systemControllers = SystemController.current()
    }
}

/// A game controller macOS has enumerated, read from IOHID without opening it (no permission needed).
struct SystemController: Identifiable {
    let id: UInt64      // registry entry ID: grows with each new device, so it sorts by enumeration order
    let name: String
    let joyConLabel: String?

    static func current() -> [SystemController] {
        #if UI_PREVIEW
        return preview
        #else
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matches = [kHIDUsage_GD_GamePad, kHIDUsage_GD_Joystick, kHIDUsage_GD_MultiAxisController].map {
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: $0] as CFDictionary
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, matches as CFArray)
        guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return [] }

        return devices.map { device in
            var entryID: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(device), &entryID)
            let name = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? "Unknown controller"
            let location = (IOHIDDeviceGetProperty(device, kIOHIDLocationIDKey as CFString) as? NSNumber)?.uint32Value ?? 0
            let serial = IOHIDDeviceGetProperty(device, kIOHIDSerialNumberKey as CFString) as? String ?? ""
            // Location IDs and serials set by VirtualJoyConDriver.cpp.
            let label: String?
            if location == 0x4A43_3202 || serial == "66:55:44:33:22:11" {
                label = "JoyCon2Mac+ DualSense 1"
            } else if location == 0x4A43_3205 || serial == "66:55:44:33:22:12" {
                label = "JoyCon2Mac+ DualSense 2"
            } else if location == 0x4A43_3201 {
                label = "JoyCon2Mac+ gamepad"
            } else {
                label = nil
            }
            return SystemController(id: entryID, name: name, joyConLabel: label)
        }
        .sorted { $0.id < $1.id }
        #endif
    }
}
#Preview {
    ControllersView()
        .environmentObject(DaemonBridge.shared)
        .environmentObject(DaemonBridge.shared.overviewStore)
        .frame(width: 800, height: 600)
}
