// Fake controllers for looking at the UI without Joy-Cons. Only build.sh here compiles this file.
// Scenarios: -preview pair (default) | one | lost | empty | bluetooth
import Foundation

extension SystemController {
    static let preview = [
        SystemController(id: 1, name: "Xbox Wireless Controller", joyConLabel: nil),
        SystemController(id: 2, name: "DualSense Wireless Controller", joyConLabel: "JoyCon2Mac+ DualSense 1"),
        SystemController(id: 3, name: "DualSense Wireless Controller", joyConLabel: "JoyCon2Mac+ DualSense 2"),
    ]
}

extension DaemonBridge {
    func loadPreviewData() {
        let scenario = UserDefaults.standard.string(forKey: "preview") ?? "pair"
        isDaemonRunning = true
        virtualPadHotplug = true
        bluetoothProblem = scenario == "bluetooth"
            ? "Bluetooth is off. Turn it on in Control Center; scanning restarts by itself." : nil

        var right = Self.previewController(side: "right", status: "streaming")
        right.rightButtons = 0x000800 | 0x001000   // A, SR
        right.rightStickX = 9000
        right.rightStickY = -21000
        right.batteryPercentage = 34
        right.batteryVoltage = 3.71
        if scenario == "lost" {
            right.status = "disconnected"
            right.isConnected = false
        }

        var left = Self.previewController(side: "left", status: "streaming")
        left.leftButtons = 0x0002 | 0x0020         // Up, SL
        left.leftStickX = -18000
        left.leftStickY = 12000

        switch scenario {
        case "empty", "bluetooth": controllers = []
        case "one": controllers = [left]
        default: controllers = [left, right]
        }
    }

    private static func previewController(side: String, status: String) -> ControllerState {
        ControllerState(
            id: side, side: side, name: side == "left" ? "Joy-Con L" : "Joy-Con R",
            macAddress: side == "left" ? "AA:BB:CC:00:00:01" : "AA:BB:CC:00:00:02",
            isConnected: true, status: status,
            batteryVoltage: 4.02, batteryCurrent: -112, controllerTemperature: 29.4,
            batteryPercentage: 76, batteryChargeStatus: 0,
            batteryVoltageValid: true, batteryCurrentValid: true, controllerTemperatureValid: true,
            buttons: 0, leftButtons: 0, rightButtons: 0,
            leftStickX: 0, leftStickY: 0, rightStickX: 0, rightStickY: 0,
            gyroX: 0, gyroY: 0, gyroZ: 0, accelX: 0, accelY: 0, accelZ: 1,
            mouseX: 0, mouseY: 0, mouseDistance: 0, triggerL: 0, triggerR: 0,
            packetCount: 48213, mouseMode: .off, mouseSource: .auto, mouseActiveSide: "right",
            pointerMethod: .optical, gyroMouseSource: .fused, gyroOutputMode: .mouse,
            gyroStickFullRate: 250, gyroStickMinimumOutput: 0.1, gyroStickResponseCurve: 1,
            gyroAimingEnabled: false, gyroOutputActive: false, gyroCalibrating: false,
            gyroActiveSource: "none", gyroActivationMode: .continuous,
            gyroActivationSlot1: .none, gyroActivationSlot2: .none, gyroActivationSlot3: .none,
            rssi: -52)
    }
}
