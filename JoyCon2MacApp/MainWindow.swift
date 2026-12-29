import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case controllers = "Controllers"
    case gamepad = "Gamepad"
    case mouse = "Mouse"
    case gyro = "Gyro"
    case nfc = "NFC"
    case settings = "Settings"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .controllers: return "" // drawn: JoyConPairIcon
        case .gamepad: return "dpad"
        case .mouse: return "computermouse"
        case .gyro: return "gyroscope"
        case .nfc: return "wave.3.right"
        case .settings: return "gearshape"
        }
    }
}

/// The page on top and a dock of round buttons under it, like the console's
/// HOME menu. The toolbar is the system one; nothing is painted behind it.
struct MainWindow: View {
    @EnvironmentObject var daemonBridge: DaemonBridge
#if UI_PREVIEW
    @State private var selection = DaemonBridge.page()
#else
    @State private var selection = AppSection.controllers
#endif
    // Panes that have been built. A pane is built once and then kept: see
    // `detail`.
    @State private var loadedSections: Set<AppSection> = []
    @Environment(\.colorScheme) private var colorScheme

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("splitMode") private var splitMode = false

    // The whole window is one black stage in dark mode.
    private var onBlack: Bool { colorScheme == .dark }

    private func placement(of section: AppSection) -> JoyConStage.Placement {
        switch section {
        case .controllers:
            return daemonBridge.bluetoothProblem != nil && daemonBridge.connectedControllerCount == 0
                ? .away : .together
        case .gamepad:
            // Two players draw their own Joy-Con, held sideways.
            return splitMode ? .away : .apart
        default:
            return .apart
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            dock
        }
        .background((onBlack ? Color.black : Color.clear).ignoresSafeArea())
        .toolbarBackground(onBlack ? .hidden : .automatic, for: .windowToolbar)
        // The dock names the page.
        .navigationTitle("")
        // The toolbar always holds the same items. The second one changes
        // its contents with the pane; adding and removing toolbar items on
        // every switch was a large part of the lag.
        .toolbar {
            ToolbarItem(placement: .principal) {
                if selection == .controllers {
                    ColorwayBar()
                }
            }
            ToolbarItem(placement: .primaryAction) {
                daemonButton
            }
            ToolbarGroupSpacer()
            ToolbarItem {
                PaneActions(section: selection,
                            daemonBridge: daemonBridge,
                            overview: daemonBridge.overviewStore)
            }
        }
        .frame(minWidth: 900, minHeight: 600)
        .task {
            // Build the remaining panes one at a time while the window is
            // idle, so the first visit to each is as quick as a return visit.
            for section in AppSection.allCases {
                try? await Task.sleep(nanoseconds: 350_000_000)
                loadedSections.insert(section)
            }
        }
    }

    /// Every pane that has been built stays in the hierarchy and only the
    /// selected one is shown. Switching is then a visibility change instead
    /// of tearing one pane down and constructing the next, which was costing
    /// 100 ms or more per click.
    private var detail: some View {
        ZStack {
            // Behind the pages, so their controls get the clicks first.
            JoyConStage(section: selection, placement: placement(of: selection))
                .modifier(FollowsControllers(source: daemonBridge.controllerStore,
                                             isShown: placement(of: selection) != .away))

            ForEach(AppSection.allCases) { section in
                if section == selection || loadedSections.contains(section) {
                    let isActive = section == selection
                    pane(for: section)
                        .padding(.horizontal, placement(of: section) == .apart ? JoyConStage.sideWidth : 0)
                        .frame(maxWidth: JoyConStage.pageWidth)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        // A scroll view touching the toolbar slides under it and
                        // over its buttons; one point of room keeps it below.
                        .padding(.top, 1)
                        .mask(PageFade())
                        // Live panes stop redrawing while this is false.
                        .environment(\.isActivePane, isActive)
                        .modifier(FollowsControllers(source: daemonBridge.controllerStore, isShown: isActive))
                        // The page grows out of the gap as the Joy-Con part.
                        .opacity(isActive ? 1 : 0)
                        .scaleEffect(isActive || reduceMotion ? 1 : 0.9)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.3).delay(isActive ? 0.12 : 0),
                                   value: isActive)
                        .allowsHitTesting(isActive)
                        .accessibilityHidden(!isActive)
                }
            }
        }
        .onChange(of: selection) { loadedSections.insert($0) }
    }

    /// One round button per pane, with the name under the current one.
    /// Command-1 to Command-6 do the same from the keyboard.
    private var dock: some View {
        HStack(spacing: 22) {
            ForEach(Array(AppSection.allCases.enumerated()), id: \.element) { index, section in
                dockItem(section, key: KeyEquivalent(Character("\(index + 1)")))
            }
        }
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private func dockItem(_ section: AppSection, key: KeyEquivalent) -> some View {
        let isSelected = section == selection
        return Button {
            selection = section
        } label: {
            VStack(spacing: 6) {
                Group {
                    if section == .controllers {
                        JoyConPairIcon()
                            .fill(style: FillStyle(eoFill: true))
                            .frame(width: 24, height: 28)
                    } else {
                        Image(systemName: section.icon)
                            .font(.system(size: 20, weight: .medium))
                    }
                }
                // The current button is white in both appearances; the ring
                // sets it off in light.
                .foregroundStyle(isSelected ? Color.black : Color.primary)
                .frame(width: 52, height: 52)
                .background(Circle().fill(isSelected ? Color.white : Color.primary.opacity(0.08)))
                .overlay(Circle().strokeBorder(Color.primary, lineWidth: isSelected ? 2.5 : 0))
                Text(section.rawValue)
                    .font(.caption.weight(.medium))
                    .opacity(isSelected ? 1 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(key)
        .help(section.rawValue)
        .accessibilityLabel(section.rawValue)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Global daemon switch. A toggle rather than a Start/Stop button so its
    /// label never collides with a pane's own "Stop" action. The power glyph
    /// is drawn heavier than the title so it holds up against the tinted glass.
    private var daemonButton: some View {
        Toggle(isOn: Binding(
            get: { daemonBridge.isDaemonRunning },
            set: { $0 ? daemonBridge.startDaemon() : daemonBridge.stopDaemon() }
        )) {
            Label {
                Text("Daemon")
            } icon: {
                Image(systemName: "power")
                    .fontWeight(.bold)
            }
        }
        .toggleStyle(.button)
        .labelStyle(.toolbarButton)
        .help(daemonBridge.isDaemonRunning ? "Stop the JoyCon2Mac+ daemon" : "Start the JoyCon2Mac+ daemon")
    }

    @ViewBuilder
    private func pane(for section: AppSection) -> some View {
        switch section {
        case .controllers:
            ControllersView()
        case .gamepad:
            GamepadView()
        case .mouse:
            MouseView().scrollContentBackground(.hidden)
        case .gyro:
            GyroView()
        case .nfc:
            NFCView()
        case .settings:
            SettingsView().scrollContentBackground(.hidden)
        }
    }
}

/// Gives a view its own copy of the controllers, which follows only while the
/// view is shown and the window can be seen: every page that watched the real
/// store was laid out again on each report, even behind a game.
struct FollowsControllers: ViewModifier {
    let source: ControllerStore
    let isShown: Bool
    @StateObject private var copy = ControllerStore()
    /// False while the window is hidden, minimized, covered or on another Space.
    @State private var onScreen = true

    func body(content: Content) -> some View {
        content
            .environmentObject(copy)
            .onAppear {
                copy.follow(source)
                if !isShown { copy.follow(nil) }
            }
            .onChange(of: isShown && onScreen) { copy.follow($0 ? source : nil) }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { _ in
                onScreen = NSApp.windows.contains { $0.canBecomeMain && $0.occlusionState.contains(.visible) }
            }
    }
}

/// Fades a page out towards the toolbar and the dock, so that what scrolls
/// past them is not cut along a hard line.
private struct PageFade: View {
    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: 18)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 28)
        }
    }
}

/// The two Joy-Con 2 side by side: round outer corners, flat rails inside, the
/// stick high on the left one and low on the right one.
private struct JoyConPairIcon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let width = rect.width * 0.44
        func dot(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) {
            path.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }
        for isLeft in [true, false] {
            let body = CGRect(x: isLeft ? rect.minX : rect.maxX - width, y: rect.minY,
                              width: width, height: rect.height)
            let outer = width * 0.6, rail = width * 0.12
            let left = isLeft ? outer : rail, right = isLeft ? rail : outer
            let topLeft = CGPoint(x: body.minX, y: body.minY), topRight = CGPoint(x: body.maxX, y: body.minY)
            let bottomLeft = CGPoint(x: body.minX, y: body.maxY), bottomRight = CGPoint(x: body.maxX, y: body.maxY)
            path.move(to: CGPoint(x: body.midX, y: body.minY))
            path.addArc(tangent1End: topRight, tangent2End: bottomRight, radius: right)
            path.addArc(tangent1End: bottomRight, tangent2End: bottomLeft, radius: right)
            path.addArc(tangent1End: bottomLeft, tangent2End: topLeft, radius: left)
            path.addArc(tangent1End: topLeft, tangent2End: topRight, radius: left)
            path.closeSubpath()

            // Even-odd filling turns these into holes.
            dot(body.midX, body.minY + body.height * (isLeft ? 0.28 : 0.68), width * 0.27)
            let cluster = body.minY + body.height * (isLeft ? 0.67 : 0.29)
            for (dx, dy) in [(0.0, -1.0), (1, 0), (0, 1), (-1, 0)] {
                dot(body.midX + dx * width * 0.25, cluster + dy * width * 0.25, width * 0.115)
            }
        }
        return path
    }
}

// MARK: - Toolbar actions for the visible pane

/// The contents of the one toolbar item that follows the visible pane. Every
/// pane supplies an action, so the item is never empty and the toolbar's
/// structure never changes.
private struct PaneActions: View {
    let section: AppSection
    @ObservedObject var daemonBridge: DaemonBridge
    @ObservedObject var overview: ControllerOverviewStore
    @AppStorage("gyro.showRawValues") private var showRawValues = false
    @AppStorage("gyro.invertRightAxes") private var invertRightAxes = false

    var body: some View {
        switch section {
        case .controllers:
            HStack {
                PlayerOrderButton(daemonBridge: daemonBridge)
                Button {
                    daemonBridge.restartDaemon()
                } label: {
                    Label("Restart Scan", systemImage: "arrow.clockwise")
                }
                .labelStyle(.toolbarButton)
                .help("Restart the daemon and scan for controllers again")
            }

        case .mouse:
            mouseAction

        case .gyro:
            Menu {
                Toggle("Show Raw Values", isOn: $showRawValues)
                Toggle("Invert Right Axes", isOn: $invertRightAxes)
            } label: {
                Label("View Options", systemImage: "slider.horizontal.3")
            }
            .labelStyle(.toolbarButton)
            .help("Motion view options. Only invert the right Joy-Con's Y and Z axes if it tilts opposite the left when both are held the same way.")

        case .nfc:
            Toggle(isOn: Binding(
                get: { daemonBridge.isScanningNFC },
                set: { daemonBridge.setNFCScanning($0) }
            )) {
                Label("Scan", systemImage: "wave.3.right")
            }
            .toggleStyle(.button)
            .labelStyle(.toolbarButton)
            .help(daemonBridge.isScanningNFC
                  ? "Stop scanning for NFC tags"
                  : "Scan for NFC tags with the right Joy-Con")

        case .gamepad:
            findMenu

        case .settings:
            Button {
                LogsWindow.show(daemonBridge: daemonBridge)
            } label: {
                Label("View Logs", systemImage: "text.alignleft")
            }
            .labelStyle(.toolbarButton)
            .help("Open the daemon log window")
        }
    }

    private var findMenu: some View {
        let hasLeft = overview.controllers.contains { $0.side == "left" }
        let hasRight = overview.controllers.contains { $0.side == "right" }
        let finding = daemonBridge.findingLeftJoyCon || daemonBridge.findingRightJoyCon
        return Menu {
            Button("Left Joy-Con") { daemonBridge.setFindJoyCon(left: true, right: false) }
                .disabled(!hasLeft)
            Button("Right Joy-Con") { daemonBridge.setFindJoyCon(left: false, right: true) }
                .disabled(!hasRight)
            Button("Both") { daemonBridge.setFindJoyCon(left: true, right: true) }
                .disabled(!hasLeft && !hasRight)
            Divider()
            Button("Stop") { daemonBridge.setFindJoyCon(left: false, right: false) }
                .disabled(!finding)
        } label: {
            Label("Find Joy-Con", systemImage: finding ? "speaker.wave.3.fill" : "speaker.wave.2")
        }
        .labelStyle(.toolbarButton)
        .help("Play a sound on a Joy-Con to locate it")
    }

    private var mouseAction: some View {
        let first = overview.controllers.first
        let gyroAiming = (first?.pointerMethod ?? .optical) == .gyroAiming
        let gyroEnabled = first?.gyroAimingEnabled ?? false
        return Button {
            if gyroAiming {
                daemonBridge.setGyroAimingEnabled(!gyroEnabled)
            } else {
                daemonBridge.toggleMouseMode()
            }
        } label: {
            Label(gyroAiming ? (gyroEnabled ? "Stop Aiming" : "Start Aiming") : "Cycle Mode",
                  systemImage: gyroAiming ? (gyroEnabled ? "stop.fill" : "scope") : "computermouse.fill")
        }
        .labelStyle(.toolbarButton)
        .help(gyroAiming ? "Start or stop gyro aiming" : "Cycle the mouse speed preset")
    }
}

#Preview {
    MainWindow()
        .environmentObject(DaemonBridge.shared)
        .environmentObject(DaemonBridge.shared.controllerStore)
        .environmentObject(DaemonBridge.shared.overviewStore)
}
