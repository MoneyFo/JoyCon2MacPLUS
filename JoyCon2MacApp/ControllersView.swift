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
                    PlayerOrderSection()
                    LazyVGrid(columns: columns, alignment: .leading, spacing: Layout.sectionSpacing) {
                        ForEach(controllerStore.controllers) { controller in
                            ControllerCard(controller: controller, player: player(for: controller.side))
                        }
                    }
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

    var body: some View {
        Card {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: controller.side == "right" ? "r.circle.fill" : "l.circle.fill")
                    .font(.title)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Color.accentColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text(controller.name)
                        .font(.headline)
                    Text(controller.macAddress)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Spacer()

                StatusBadge(title: "Player \(player)", color: .accentColor)
                StatusBadge(title: controller.statusText, color: controller.statusColor)
            }

            Divider()

            HStack(spacing: 16) {
                MetricTile(
                    title: "Battery",
                    value: hasBatteryReading ? "\(Int(batteryPercentage))%" : "Unknown",
                    detail: validBatteryVoltageText,
                    icon: batteryIcon,
                    color: hasBatteryReading ? batteryColor : .secondary
                )

                MetricTile(
                    title: "Temp",
                    value: controllerTemperatureText,
                    detail: batteryCurrentText,
                    icon: "thermometer.medium",
                    color: .orange
                )
            }

            HStack(spacing: 16) {
                MetricTile(
                    title: "Packets",
                    value: "\(controller.packetCount)",
                    detail: controller.side.capitalized,
                    icon: "waveform.path.ecg",
                    color: .blue
                )

                MetricTile(
                    title: "Mouse",
                    value: controller.mouseMode.description,
                    // When mouse is on, show which Joy-Con is currently
                    // driving the pointer ("active: left/right"), plus
                    // this side's distance so you can tell at a glance
                    // which controller is on a surface.
                    detail: controller.mouseMode == .off
                        ? "Distance \(controller.mouseDistance)"
                        : "Active: \(controller.mouseActiveSide.capitalized) · d=\(controller.mouseDistance)",
                    icon: "computermouse",
                    color: controller.mouseMode == .off ? .secondary : .accentColor
                )
            }
        }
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
                  : "Only in Two Players mode (Settings → Virtual Driver)")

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
    }
}
private struct MetricTile: View {
    let title: String
    let value: String
    let detail: String
    let icon: String
    let color: Color

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(value)
                    .font(.headline)
                    .monospacedDigit()
                    .lineLimit(1)
                Text(detail)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
    }
}

#Preview {
    ControllersView()
        .environmentObject(DaemonBridge.shared)
        .environmentObject(DaemonBridge.shared.overviewStore)
        .frame(width: 800, height: 600)
}
