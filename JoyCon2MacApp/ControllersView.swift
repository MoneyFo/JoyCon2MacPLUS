import SwiftUI
import IOKit.hid

struct ControllersView: View {
    @EnvironmentObject var daemonBridge: DaemonBridge
    // Status, battery and packet totals: the low-rate store is plenty.
    @EnvironmentObject var controllerStore: ControllerOverviewStore
    @AppStorage("splitMode") private var splitMode = false
    @AppStorage("splitSwap") private var splitSwap = false

    private let columns = [
        GridItem(.adaptive(minimum: 300, maximum: 460), spacing: Layout.sectionSpacing, alignment: .top)
    ]

    var body: some View {
        Group {
            if controllerStore.controllers.isEmpty {
                emptyState
            } else {
                DetailPage {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: Layout.sectionSpacing) {
                        ForEach(controllerStore.controllers) { controller in
                            ControllerCard(controller: controller, player: player(for: controller.side))
                        }
                    }
                    PlayerOrderSection()
                }
            }
        }
    }

    // Mirrors the daemon: combined mode is one player; split puts left on 1 unless swapped.
    private func player(for side: String) -> Int {
        guard splitMode else { return 1 }
        return (side == "right") != splitSwap ? 2 : 1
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
}

struct ControllerCard: View {
    let controller: ControllerState
    let player: Int

    private var hasBatteryReading: Bool {
        controller.batteryPercentage >= 0 || controller.batteryVoltageValid
    }

    private var batteryPercentage: Double {
        if controller.batteryPercentage >= 0 {
            if controller.batteryPercentage >= 88 {
                return 100
            }
            return controller.batteryPercentage
        }

        guard controller.batteryVoltageValid else {
            return 0
        }

        let emptyVoltage = 3.0
        let nominalVoltage = 3.89
        let fullVoltage = 4.45
        let percentage: Double
        if controller.batteryVoltage <= nominalVoltage {
            percentage =
                (controller.batteryVoltage - emptyVoltage)
                / (nominalVoltage - emptyVoltage) * 50
        } else {
            percentage =
                50
                + (controller.batteryVoltage - nominalVoltage)
                / (fullVoltage - nominalVoltage) * 50
        }
        return max(0, min(100, percentage))
    }

    private var batteryColor: Color {
        if batteryPercentage > 50 { return .green }
        if batteryPercentage > 20 { return .orange }
        return .red
    }

    // Only what a player looks for stays visible; the rest folds under Details.
    var body: some View {
        Card {
            HStack(spacing: 10) {
                Image(systemName: controller.side == "right" ? "r.circle.fill" : "l.circle.fill")
                    .font(.title)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Color.accentColor)
                Text(controller.name)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                StatusBadge(title: "Player \(player)", color: .accentColor)
            }

            HStack {
                StatusBadge(title: controller.statusText, color: controller.statusColor)
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: batteryIcon)
                        .foregroundStyle(hasBatteryReading ? batteryColor : .secondary)
                    Text(batteryText)
                        .font(.headline)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Battery \(batteryText)")
            }

            DisclosureGroup("Details") {
                VStack(alignment: .leading, spacing: 6) {
                    detailRow("Address", controller.macAddress)
                    detailRow("Voltage", validBatteryVoltageText)
                    detailRow("Temperature", controllerTemperatureText)
                    detailRow("Current", batteryCurrentText)
                    detailRow("Packets", "\(controller.packetCount)")
                    detailRow("Mouse", mouseText)
                }
                .font(.callout)
                .monospacedDigit()
                .padding(.top, 8)
            }
        }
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

    private var batteryText: String {
        hasBatteryReading ? "\(Int(batteryPercentage))%" : "Unknown"
    }

    // With mouse mode on, say which Joy-Con drives the pointer; this side's
    // distance shows which controller is on a surface.
    private var mouseText: String {
        controller.mouseMode == .off
            ? "Off · Distance \(controller.mouseDistance)"
            : "\(controller.mouseMode.description) · Active: \(controller.mouseActiveSide.capitalized) · d=\(controller.mouseDistance)"
    }

    private var batteryIcon: String {
        if batteryPercentage > 75 { return "battery.100" }
        if batteryPercentage > 50 { return "battery.75" }
        if batteryPercentage > 25 { return "battery.50" }
        return "battery.25"
    }

    private var validBatteryVoltageText: String {
        guard controller.batteryVoltageValid else {
            return "No voltage"
        }
        return String(format: "%.2fV", controller.batteryVoltage)
    }

    private var controllerTemperatureText: String {
        guard controller.controllerTemperatureValid else {
            return "Unavailable"
        }
        return String(format: "%.1f°C", controller.controllerTemperature)
    }

    private var batteryCurrentText: String {
        guard controller.batteryCurrentValid else {
            return "No current"
        }
        return String(format: "%.0fmA", controller.batteryCurrent)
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
