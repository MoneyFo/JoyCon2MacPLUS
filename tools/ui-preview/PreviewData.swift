// Fake controllers for looking at the UI without Joy-Cons. Only build.sh here compiles this file.
// Scenarios: -preview pair (default) | one | lost | empty | bluetooth
// Add -dark YES to see the dark appearance.
// -live still|moving feeds 30 samples a second, to measure load; -page gyro opens that pane;
// -hidden YES hides the window after a moment, as behind a game.
import AppKit
import simd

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
        if UserDefaults.standard.bool(forKey: "dark") {
            DispatchQueue.main.async { NSApp.appearance = NSAppearance(named: .darkAqua) }
        }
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
        left.leftButtons = 0x0002 | 0x0020 | 0x0080   // Up, SL, ZL
        left.triggerL = 255
        left.leftStickX = -18000
        left.leftStickY = 12000

        // Tilted up towards upright, so the Gyro page has a pose to show.
        let tilt = simd_quatd(angle: 1.0, axis: SIMD3(1, 0, 0)).vector
        left.orientation = tilt
        right.orientation = tilt

        switch scenario {
        case "empty", "bluetooth": controllers = []
        case "one": controllers = [left]
        default: controllers = [left, right]
        }

        if UserDefaults.standard.bool(forKey: "hidden") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { NSApp.hide(nil) }
        }

        guard let live = UserDefaults.standard.string(forKey: "live") else { return }
        let base = controllers
        // Self-check of what may be skipped.
        var noisy = left
        noisy.gyroX += 1
        noisy.packetCount += 1
        var pressed = left
        pressed.leftButtons ^= 1
        precondition(noisy.looks(like: left) && !pressed.looks(like: left))
        var tick = 0.0
        Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            tick += 1
            self?.publish(base.map { Self.sample($0, at: tick, moving: live == "moving") })
        }
    }

    /// One report: the noise of a Joy-Con at rest, or one being waved about.
    private static func sample(_ base: ControllerState, at tick: Double, moving: Bool) -> ControllerState {
        var c = base
        func noise(_ amount: Double) -> Double { .random(in: -amount...amount) }
        let sway = moving ? sin(tick / 20) : 0
        c.orientation = (simd_quatd(angle: 1.0 + 0.6 * sway + noise(0.0005), axis: SIMD3(1, 0, 0))
            * simd_quatd(angle: 0.5 * sway, axis: SIMD3(0, 0, 1))).vector
        c.gyroX = 60 * sway + noise(0.4)
        c.gyroY = noise(0.4)
        c.gyroZ = 40 * sway + noise(0.4)
        c.accelX = 0.3 * sway + noise(0.004)
        c.accelY = noise(0.004)
        c.accelZ = 1 + noise(0.004)
        c.leftStickX = c.leftStickX &+ Int16(moving ? 6000 * sway : noise(40))
        c.packetCount += UInt32(tick)
        return c
    }

    static func page() -> AppSection {
        let name = UserDefaults.standard.string(forKey: "page")
        return AppSection.allCases.first { "\($0)" == name } ?? .controllers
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
