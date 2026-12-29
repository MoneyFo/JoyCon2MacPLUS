import SwiftUI

/// Nintendo's red and Switch 2 page backgrounds (nintendo.com), and the two Joy-Con
/// side colours sampled from a product photo.
enum SwitchColor {
    static let red = Color(red: 0.902, green: 0.000, blue: 0.071)
    static let blueBackdrop = Color(red: 0.000, green: 0.714, blue: 0.871)
    static let coralBackdrop = Color(red: 0.953, green: 0.498, blue: 0.408)
    static let joyConBlue = Color(red: 0.392, green: 0.800, blue: 0.953)
    static let joyConRed = Color(red: 1.000, green: 0.588, blue: 0.514)
}

/// A real Joy-Con 2 with its strap rail (from a product photo) that lights up from its
/// button masks, upright or held sideways (rail up).
struct JoyConView: View, Equatable {
    let isLeft: Bool
    var sideways = false
    /// Lights that many of the rail's four squares; 0 leaves them off.
    var player = 0
    var buttons: UInt32 = 0
    var stickX: Int16 = 0
    var stickY: Int16 = 0
    var colorway = JoyConColorway.launch

    /// Pixel size of JoyConLeft.png / JoyConRight.png; every position below is in these pixels.
    private static let photo = CGSize(width: 363, height: 994)
    private static let scale = 440 / photo.height
    static let size = CGSize(width: photo.width * scale, height: 440)

    private var accent: Color { Color(nsColor: colorway.accent(left: isLeft)) }

    var body: some View {
        ZStack {
            Image(nsImage: colorway.photo(left: isLeft)).resizable().interpolation(.high)
                .shadow(color: .black.opacity(0.3), radius: 12, y: 8)
            if isLeft { leftLights } else { rightLights }
            if player > 0 { playerLights }
            // The daemon ignores L/ZL and R/ZR in two-player mode.
            if !sideways { shoulders }
            stick
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .rotationEffect(.degrees(!sideways ? 0 : isLeft ? -90 : 90))
        .frame(width: sideways ? Self.size.height : Self.size.width,
               height: sideways ? Self.size.width : Self.size.height)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(isLeft ? "Left" : "Right") Joy-Con" + (player > 0 ? ", player \(player)" : ""))
        .accessibilityValue(pressedNames)
    }

    @ViewBuilder
    private var leftLights: some View {
        rail(0x0020, y: 260)   // SL
        rail(0x0010, y: 730)   // SR
        light(0x0100, 247, 121, width: 66, height: 30)
        light(0x0002, 158, 439)
        light(0x0008, 86, 509)
        light(0x0004, 231, 509)
        light(0x0001, 158, 578)
        light(0x2000, 221, 685, width: 56, height: 56, radius: 8)
    }

    @ViewBuilder
    private var rightLights: some View {
        rail(0x1000, y: 260)   // SR
        rail(0x2000, y: 730)   // SL
        light(0x0002, 114, 121, width: 62, height: 62)
        light(0x0200, 202, 191)
        light(0x0100, 130, 261)
        light(0x0800, 275, 261)
        light(0x0400, 202, 331)
        light(0x0010, 140, 685)
        light(0x0040, 140, 785, width: 56, height: 56, radius: 8)
    }

    /// One square for player 1, two for player 2: the photo's own squares, lit in place.
    private var playerLights: some View {
        let green = Color(red: 0.30, green: 1.00, blue: 0.45)
        return ForEach(0..<min(player, 4), id: \.self) { index in
            RoundedRectangle(cornerRadius: 3 * Self.scale)
                .fill(green)
                // The dark rim the printed square already has, so green reads on the pale rail.
                .overlay(RoundedRectangle(cornerRadius: 3 * Self.scale).stroke(.black.opacity(0.45), lineWidth: 0.7))
                .shadow(color: green, radius: 3)
                .frame(width: 14 * Self.scale, height: 13 * Self.scale)
                .position(x: (isLeft ? 327 : 35) * Self.scale, y: (451.5 + CGFloat(index) * 34) * Self.scale)
        }
    }

    /// The curve of the top outer corner, where L/R and ZL/ZR sit behind the body.
    @ViewBuilder
    private var shoulders: some View {
        let bumper = pressed(isLeft ? 0x0040 : 0x4000)
        let trigger = pressed(isLeft ? 0x0080 : 0x8000)
        if bumper || trigger {
            let x: (CGFloat) -> CGFloat = { (isLeft ? $0 : Self.photo.width - $0) * Self.scale }
            Path { path in
                path.move(to: CGPoint(x: x(8), y: 230 * Self.scale))
                path.addQuadCurve(to: CGPoint(x: x(220), y: 8 * Self.scale),
                                  control: CGPoint(x: x(8), y: 12 * Self.scale))
            }
            .stroke(accent, style: StrokeStyle(lineWidth: 7, lineCap: .round))
            HStack(spacing: 3) {
                if trigger { tag(isLeft ? "ZL" : "ZR") }
                if bumper { tag(isLeft ? "L" : "R") }
            }
            .position(x: x(70), y: -6)
        }
    }

    private func tag(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.black)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(accent, in: Capsule())
    }

    private var stick: some View {
        let center = isLeft ? CGPoint(x: 159, y: 259) : CGPoint(x: 203, y: 509)
        let clicked = pressed(isLeft ? 0x0800 : 0x0004)
        return Image(nsImage: colorway.photo(left: isLeft, "Stick")).resizable().interpolation(.high)
            .frame(width: 132 * Self.scale, height: 132 * Self.scale)
            .overlay(Circle().fill(accent.opacity(clicked ? 0.6 : 0)))
            .shadow(color: .black.opacity(0.5), radius: 3, y: 2)
            // Y is not negated: the decoder's Y already points down, like the screen's.
            .offset(x: CGFloat(stickX) / 32767 * 9, y: CGFloat(stickY) / 32767 * 9)
            .position(x: center.x * Self.scale, y: center.y * Self.scale)
    }

    @ViewBuilder
    private func light(_ mask: UInt32, _ x: CGFloat, _ y: CGFloat,
                       width: CGFloat = 70, height: CGFloat = 70, radius: CGFloat = 35) -> some View {
        if pressed(mask) {
            let shape = RoundedRectangle(cornerRadius: radius * Self.scale)
            shape.fill(accent.opacity(0.5))
                .overlay(shape.stroke(accent, lineWidth: 2))
                .shadow(color: accent, radius: 6)
                .blendMode(.screen) // keeps the printed symbol readable
                .frame(width: width * Self.scale, height: height * Self.scale)
                .position(x: x * Self.scale, y: y * Self.scale)
        }
    }

    /// SL and SR are on the inner side: the rail shows them.
    @ViewBuilder
    private func rail(_ mask: UInt32, y: CGFloat) -> some View {
        if pressed(mask) {
            Capsule().fill(.white)
                .shadow(color: accent, radius: 6)
                .shadow(color: accent, radius: 3)
                .frame(width: 9, height: 130 * Self.scale)
                .position(x: (isLeft ? 330 : 33) * Self.scale, y: y * Self.scale)
        }
    }

    private func pressed(_ mask: UInt32) -> Bool { buttons & mask != 0 }

    var pressedNames: String {
        let names: [(UInt32, String)] = isLeft
            ? [(0x0002, "Up"), (0x0001, "Down"), (0x0008, "Left"), (0x0004, "Right"), (0x0040, "L"),
               (0x0080, "ZL"), (0x0020, "SL"), (0x0010, "SR"), (0x0100, "Minus"), (0x0800, "L3"), (0x2000, "Capture")]
            : [(0x0800, "A"), (0x0400, "B"), (0x0200, "X"), (0x0100, "Y"), (0x4000, "R"), (0x8000, "ZR"),
               (0x2000, "SL"), (0x1000, "SR"), (0x0002, "Plus"), (0x0004, "R3"), (0x0010, "Home"), (0x0040, "C")]
        let down = names.filter { pressed($0.0) }.map(\.1)
        return down.isEmpty ? "No button pressed" : "Pressed: " + down.joined(separator: ", ")
    }
}

/// Draws fixed-size content and scales it down when the pane is narrower.
struct FitWidth<Content: View>: View {
    let size: CGSize
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            content()
                .frame(width: size.width, height: size.height)
                .scaleEffect(min(1, proxy.size.width / size.width), anchor: .top)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
        }
        .aspectRatio(size.width / size.height, contentMode: .fit)
        .frame(maxWidth: size.width)
    }
}
