import SceneKit
import simd
import SwiftUI

/// The Joy-Con 2 colour sets. The two editions keep their colours and get a pattern of our
/// own: their characters and crests are not reproduced.
enum JoyConColorway: String, CaseIterable, Identifiable {
    case launch, purpleGreen, blueYellow, forest, pink

    var id: String { rawValue }

    var name: String {
        switch self {
        case .launch: return "Light Blue · Light Red"
        case .purpleGreen: return "Light Purple · Light Green"
        case .blueYellow: return "Blue · Light Yellow"
        case .forest: return "Zelda Edition"
        case .pink: return "Kirby Edition"
        }
    }

    /// Rail colour, also the light of a pressed button.
    func accent(left: Bool) -> NSColor {
        switch self {
        case .launch: return rgb(left ? 0x3FD2F0 : 0xFF7A58)
        case .purpleGreen: return rgb(left ? 0xB98CF5 : 0x2FDDBB)
        case .blueYellow: return rgb(left ? 0x5A86E0 : 0xEDE760)
        case .forest: return rgb(0xD9B44A)
        case .pink: return rgb(0xF0628F)
        }
    }

    /// The collar around a stick; the launch set keeps the product photos' own hue.
    func ring(left: Bool) -> NSColor {
        self == .launch ? rgb(left ? 0x5EC1E0 : 0xF58F7B) : accent(left: left)
    }

    /// The flat colour behind the console.
    func backdrop(left: Bool) -> Color {
        switch self {
        case .launch: return left ? SwitchColor.blueBackdrop : SwitchColor.coralBackdrop
        case .purpleGreen: return Color(nsColor: rgb(left ? 0x8E6BD8 : 0x14B597))
        case .blueYellow: return Color(nsColor: rgb(left ? 0x3F66C4 : 0xD8C93C))
        case .forest: return Color(nsColor: rgb(left ? 0x1E472F : 0x2C6443))
        case .pink: return Color(nsColor: rgb(left ? 0xE4568A : 0xEC6C9A))
        }
    }

    /// Text on a block of this color: dark on the light sets, white on the deep ones.
    func ink(left: Bool) -> Color {
        guard let c = NSColor(backdrop(left: left)).usingColorSpace(.sRGB) else { return .white }
        let luminance = 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
        return luminance > 0.45 ? Color(white: 0.09) : .white
    }

    /// A picture cut from the product photos, repainted for another colour set. `part` is ""
    /// for the front (the cut-out the flat views use), "Stick", "Back", "Side" or "Rail".
    func photo(left: Bool, _ part: String = "") -> NSImage {
        let name = (left ? "JoyConLeft" : "JoyConRight") + part
        guard let original = NSImage(named: name) else { return NSImage() }
        guard self != .launch else { return original }
        if let done = Self.painted[rawValue + name] { return done }

        guard let source = original.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return original }
        let width = source.width, height = source.height
        func canvas(_ image: NSImage) -> CGContext? {
            guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return context
        }
        guard let picture = canvas(original), let data = picture.data else { return original }
        let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        let skin = (body(left: left) as? NSImage).flatMap(canvas)
        let skinPixels = skin?.data?.bindMemory(to: UInt8.self, capacity: width * height * 4)
        // Buttons and stick wells stay black on the patterned shells.
        let keys: [(Int, Int, Int)] = left
            ? [(247, 121, 30), (159, 259, 84), (158, 439, 38), (86, 509, 38), (231, 509, 38), (158, 578, 38), (221, 685, 34)]
            : [(114, 121, 32), (202, 191, 38), (130, 261, 38), (275, 261, 38), (202, 331, 38), (203, 509, 84),
               (140, 685, 36), (140, 785, 34)]

        // SIMD values and colors read once: per-pixel arrays made a first switch stall.
        func levels(_ color: NSColor) -> SIMD3<Double> {
            SIMD3(Double(color.redComponent), Double(color.greenComponent), Double(color.blueComponent)) * 255
        }
        let accentLevels = levels(accent(left: left)), railLevels = rail.map { levels($0) }

        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let c = SIMD3(Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2]))
                let light = c.sum() / 3
                let onRail = part.isEmpty && (left ? x >= 302 : x < 60)
                var new: SIMD3<Double>?
                if c.max() - c.min() > 45 {
                    // Rail and stick ring: the new hue, at the photo's brightness.
                    let isRail = onRail || part == "Back" || part == "Rail"
                    new = ((isRail ? railLevels : nil) ?? accentLevels) * (light / 178)
                } else if !onRail, light > 15, let skinPixels,
                          !(part.isEmpty && keys.contains(where: {
                              (x - $0.0) * (x - $0.0) + (y - $0.1) * (y - $0.1) < $0.2 * $0.2
                          })) {
                    let shade = min(1.12, 0.45 + light / 95)
                    new = SIMD3(Double(skinPixels[i]), Double(skinPixels[i + 1]), Double(skinPixels[i + 2])) * shade
                }
                guard let new else { continue }
                // Premultiplied: a channel never exceeds its alpha.
                for k in 0..<3 { pixels[i + k] = UInt8(min(Double(pixels[i + 3]), new[k])) }
            }
        }
        guard let result = picture.makeImage() else { return original }
        let image = NSImage(cgImage: result, size: NSSize(width: width, height: height))
        Self.painted[rawValue + name] = image
        return image
    }

    private static var painted: [String: NSImage] = [:]

    fileprivate var rail: NSColor? { self == .forest ? rgb(0x33383A) : nil }

    fileprivate func body(left: Bool) -> Any {
        switch self {
        case .forest: return pattern(rgb(left ? 0x548F68 : 0x6DB37F), triangles: true)
        case .pink: return pattern(rgb(left ? 0xF59BBB : 0xF7A9C5), triangles: false)
        default: return rgb(0x2C2F34)
        }
    }

    /// A 150 × 500 skin laid flat on the shell: triangle facets, or soft stars.
    private func pattern(_ base: NSColor, triangles: Bool) -> NSImage {
        NSImage(size: NSSize(width: 150, height: 500), flipped: true) { rect in
            base.setFill()
            rect.fill()
            var seed: UInt32 = 7
            func random(_ bound: CGFloat) -> CGFloat {
                seed = seed &* 1_103_515_245 &+ 12345
                return CGFloat((seed >> 16) % 1000) / 1000 * bound
            }
            if triangles {
                for row in 0..<17 {
                    for column in -1..<10 {
                        let x = CGFloat(column) * 34 + CGFloat(row % 2) * 17, y = CGFloat(row) * 30
                        let path = NSBezierPath()
                        path.move(to: NSPoint(x: x, y: y + 30))
                        path.line(to: NSPoint(x: x + 17, y: y))
                        path.line(to: NSPoint(x: x + 34, y: y + 30))
                        (random(1) > 0.5 ? NSColor.white : .black).withAlphaComponent(random(0.2)).setFill()
                        path.fill()
                    }
                }
            } else {
                for _ in 0..<70 {
                    let center = NSPoint(x: random(150), y: random(500)), radius = 7 + random(16)
                    let path = NSBezierPath()
                    for corner in 0..<10 {
                        let angle = CGFloat(corner) * .pi / 5, r = corner % 2 == 0 ? radius : radius * 0.55
                        let point = NSPoint(x: center.x + r * sin(angle), y: center.y + r * cos(angle))
                        if corner == 0 { path.move(to: point) } else { path.line(to: point) }
                    }
                    rgb(random(1) > 0.5 ? 0xEE6F9A : 0xFFC9DB).withAlphaComponent(0.7).setFill()
                    path.fill()
                }
            }
            return true
        }
    }
}

private func rgb(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

/// Unlit, so a photo keeps its own light and shade.
private func printed(_ image: NSImage) -> SCNMaterial {
    let material = SCNMaterial()
    material.lightingModel = .constant
    material.diffuse.contents = image
    material.diffuse.mipFilter = .linear
    return material
}

private func material(_ contents: Any, roughness: CGFloat = 0.5) -> SCNMaterial {
    let material = SCNMaterial()
    material.lightingModel = .physicallyBased
    material.diffuse.contents = contents
    material.roughness.contents = roughness
    material.metalness.contents = 0.0
    material.emission.contents = NSColor.black
    return material
}

private struct Mesh {
    var vertices: [SCNVector3]
    var normals: [SCNVector3]
    var indices: [Int32]

    func geometry(uvs: [CGPoint]? = nil) -> SCNGeometry {
        var sources = [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals)]
        if let uvs { sources.append(SCNGeometrySource(textureCoordinates: uvs)) }
        return SCNGeometry(sources: sources,
                           elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    }
}

/// One Joy-Con as a scene, painted with the product photos. The front cut-out also gives
/// the outline: 9.94 px to the unit, the body 30 wide, 100 tall and 12 thick.
final class JoyConModel {
    let scene = SCNScene()
    private let spinner = SCNNode()
    private let roller = SCNNode()
    private let pivot = SCNNode()
    private let content = SCNNode()
    private let stickTilt = SCNNode()
    private var parts: [(mask: UInt32, show: (Bool) -> Void)] = []
    private var lights: [SCNNode] = []
    private let isLeft: Bool
    private let accent: NSColor
    private let collar: NSColor
    private let photo: NSImage
    /// Front, back, outer side, rail face, then the plain shell for the top and bottom.
    private var skins: [SCNMaterial] = []
    private let front: CGFloat = 6

    init(isLeft: Bool, colorway: JoyConColorway) {
        self.isLeft = isLeft
        accent = colorway.accent(left: isLeft)
        collar = colorway.ring(left: isLeft)
        photo = colorway.photo(left: isLeft)
        let side: CGFloat = isLeft ? 1 : -1 // towards the console

        skins = [printed(photo), printed(colorway.photo(left: isLeft, "Back")),
                 printed(colorway.photo(left: isLeft, "Side")), printed(colorway.photo(left: isLeft, "Rail"))]
        let shell = material(colorway.body(left: isLeft))
        shell.lightingModel = .constant
        skins.append(shell)

        // Shell: a front plate, a seam, and a rounded back.
        dress(slab(bodyOutline(), depth: 4, edge: 0.7, backEdge: 0.2), at: SCNVector3(0, 0, front - 2))
        add(slab(bodyOutline().map { CGPoint(x: $0.x * 0.97, y: $0.y * 0.99) }, depth: 2, edge: 0.2).geometry(),
            material(rgb(0x08090A), roughness: 0.9), at: SCNVector3(0, 0, 1.9))
        dress(slab(bodyOutline(), depth: 7.9, edge: 0.15, backEdge: 5, inner: side), at: SCNVector3(0, 0, -2.03))

        // Strap rail on the inner side.
        let railX = 18 * side, railFace = 21 * side
        dress(slab(roundedRect(width: 6, height: 98, radius: 2.6), depth: 9, edge: 0.6), at: SCNVector3(railX, 0, -0.5),
              rail: true)
        for index in 0..<4 {
            let green = SCNMaterial()
            green.lightingModel = .constant
            green.diffuse.contents = rgb(0x4CFF73)
            let node = add(SCNBox(width: 1.3, height: 1.3, length: 0.3, chamferRadius: 0.15), green,
                           at: SCNVector3(17.5 * side, 4.6 - CGFloat(index) * 3.42, 4.45))
            lights.append(node)
        }

        // SL and SR: pressed, the photo's key lights up, and a strip shows from the front.
        for (mask, y) in [(isLeft ? UInt32(0x0020) : 0x1000, CGFloat(24.7)), (isLeft ? 0x0010 : 0x2000, -25.1)] {
            let glow = material(accent)
            glow.lightingModel = .constant
            let key = add(SCNBox(width: 0.4, height: 16.8, length: 5, chamferRadius: 0.2), glow,
                          at: SCNVector3(railFace, y, -0.5))
            let strip = add(SCNBox(width: 1.6, height: 15, length: 0.3, chamferRadius: 0.15), glow,
                            at: SCNVector3(railX, y, 4.5))
            parts.append((mask, { lit in
                key.isHidden = !lit
                strip.isHidden = !lit
            }))
        }

        // L/R: the photo already shows it, so a band appears only when pressed.
        let bumper = material(accent, roughness: 0.4)
        bumper.emission.contents = accent
        let band = add(loft(shoulderCurve(), side: side, outer: 0.25, inner: -2) { _ in (3, 6.2) }.geometry(), bumper)
        parts.append((isLeft ? 0x0040 : 0x4000, { band.isHidden = !$0 }))
        // ZL/ZR: the wedge that sticks out of the back.
        let wedge = loft(shoulderCurve(), side: side, outer: 0, inner: -10.5) { t in
            (-8 - 5.5 * pow(sin(.pi * t), 0.6), -1)
        }
        let trigger = dress(wedge)
        // Its materials are its own, so lighting it leaves the shell alone.
        let skins = trigger.geometry?.materials.map { $0.copy() as! SCNMaterial } ?? []
        trigger.geometry?.materials = skins
        let pictures = skins.map(\.diffuse.contents)
        parts.append((isLeft ? 0x0080 : 0x8000, { [accent] lit in
            for (skin, picture) in zip(skins, pictures) { skin.diffuse.contents = lit ? accent : picture }
        }))
        // GL/GR, on the back.
        dress(slab(roundedRect(width: 6.4, height: 7, radius: 2.2), depth: 4, edge: 1),
              at: SCNVector3(9.2 * side, 34.5, -front - 0.5))

        // The buttons, placed in photo pixels.
        if isLeft {
            stick(at: point(159, 259), click: 0x0800)
            round(0x0002, at: point(158, 439), glyph: .arrow(0))
            round(0x0008, at: point(86, 509), glyph: .arrow(90))
            round(0x0004, at: point(231, 509), glyph: .arrow(-90))
            round(0x0001, at: point(158, 578), glyph: .arrow(180))
            key(0x2000, at: point(221, 685), [roundedRect(width: 5.5, height: 5.5, radius: 0.9)], glyph: .ring)
            key(0x0100, at: point(247, 121), [roundedRect(width: 5.2, height: 1.7, radius: 0.5)])
        } else {
            key(0x0002, at: point(114, 121), [roundedRect(width: 5.3, height: 1.7, radius: 0.5),
                                              roundedRect(width: 1.7, height: 5.3, radius: 0.5)])
            round(0x0200, at: point(202, 191), glyph: .text("X"))
            round(0x0100, at: point(130, 261), glyph: .text("Y"))
            round(0x0800, at: point(275, 261), glyph: .text("A"))
            round(0x0400, at: point(202, 331), glyph: .text("B"))
            stick(at: point(203, 509), click: 0x0004)
            round(0x0010, at: point(140, 685), radius: 3.35, glyph: .house)
            key(0x0040, at: point(140, 785), [roundedRect(width: 5.5, height: 5.5, radius: 0.9)], glyph: .text("C"))
        }

        content.position = SCNVector3(-3 * side, 0, 0)
        // The spin sits under the pose, so it turns about the Joy-Con's own long axis.
        pivot.addChildNode(spinner)
        spinner.addChildNode(content)
        roller.addChildNode(pivot)
        scene.rootNode.addChildNode(roller)
        lightScene()
        turn(x: 0, y: 0)
    }

    /// Extra rotation in radians on top of the resting pose, nearly head-on like the photo.
    /// The tilt is limited so the model stays inside `JoyCon3DView`'s canvas; turning is free.
    func turn(x: CGFloat, y: CGFloat) {
        let tilt = max(-0.4, min(0.4, x))
        pivot.eulerAngles = SCNVector3(0.02 + tilt, (isLeft ? 0.09 : -0.09) + y, 0)
    }

    /// A tracked pose (+X right edge, +Y top, +Z face; world Z up), seen from 45 degrees
    /// above, so a Joy-Con lying flat recedes towards the screen and one held upright
    /// stands up, as in the hand.
    func orient(_ pose: simd_quatd, lean: Double) {
        let view = simd_quatd(angle: -lean, axis: SIMD3(1, 0, 0)) * pose
        pivot.simdOrientation = simd_quatf(ix: Float(view.imag.x), iy: Float(view.imag.y),
                                           iz: Float(view.imag.z), r: Float(view.real))
    }

    /// Turns the whole posed model on the screen, to hold it sideways.
    func roll(_ angle: CGFloat) {
        roller.eulerAngles = SCNVector3(0, 0, angle)
    }

    static let halfSpin = 0.3

    /// Half a turn about the long axis: out of sight or back.
    func spin(from start: CGFloat, to end: CGFloat, timing: SCNActionTimingMode) {
        spinner.removeAllActions()
        spinner.eulerAngles = SCNVector3(0, start, 0)
        let action = SCNAction.rotateTo(x: 0, y: end, z: 0, duration: Self.halfSpin)
        action.timingMode = timing
        spinner.runAction(action)
    }

    private var applied: [Int] = []

    func apply(buttons pressed: UInt32, stickX: Int16, stickY: Int16, player: Int) {
        // Repainting materials that have not changed still costs a redraw.
        let input = [Int(pressed), Int(stickX), Int(stickY), player]
        guard input != applied else { return }
        applied = input
        for part in parts { part.show(pressed & part.mask != 0) }
        for (index, light) in lights.enumerated() { light.isHidden = index >= player }
        // Y is not negated on screen: the decoder's Y already points down.
        stickTilt.eulerAngles = SCNVector3(CGFloat(stickY) / 32767 * 0.4, CGFloat(stickX) / 32767 * 0.4, 0)
    }

    // MARK: - Parts

    private enum Glyph { case text(String), arrow(CGFloat), house, ring }

    /// Where a pixel of the photo cut-out sits on the front.
    private func point(_ px: CGFloat, _ py: CGFloat) -> CGPoint {
        CGPoint(x: (px - (isLeft ? 4 : 60)) / 9.94 - 15, y: 50 - py / 9.94)
    }

    /// And the other way, as texture coordinates.
    private func uv(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: ((x + 15) * 9.94 + (isLeft ? 4 : 60)) / 363, y: (50 - y) * 9.94 / 994)
    }

    @discardableResult
    private func add(_ geometry: SCNGeometry, _ material: SCNMaterial,
                     at position: SCNVector3 = SCNVector3Zero, to parent: SCNNode? = nil) -> SCNNode {
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        node.position = position
        (parent ?? content).addChildNode(node)
        return node
    }

    /// A mesh dressed in the photos: each triangle takes the picture it faces most.
    @discardableResult
    private func dress(_ mesh: Mesh, at position: SCNVector3 = SCNVector3Zero, rail: Bool = false) -> SCNNode {
        var vertices: [SCNVector3] = [], normals: [SCNVector3] = [], uvs: [CGPoint] = []
        var groups = [[Int32]](repeating: [], count: 5)
        for triangle in stride(from: 0, to: mesh.indices.count, by: 3) {
            let corners = (0..<3).map { Int(mesh.indices[triangle + $0]) }
            let facing = corners.map { mesh.normals[$0] }
            var view: Int
            if facing.contains(where: { $0.z > 0.6 }) {
                view = 0
            } else if facing.contains(where: { $0.z < -0.6 }) {
                view = 1
            } else if facing.contains(where: { abs($0.y) > 0.75 }) {
                view = 4
            } else {
                // The rail picture belongs to the rail: the shell wall behind it stays plain.
                view = (facing.reduce(0) { $0 + CGFloat($1.x) } > 0) == isLeft ? (rail ? 3 : 4) : 2
            }
            // The back photo shows its backdrop around the rail, and the rail's ends have no picture:
            // both take a blank margin of the rail one, which is the rail's colour.
            let blank = rail && (view == 1 || view == 4)
            if blank { view = 3 }
            for i in corners {
                let p = mesh.vertices[i]
                let x = CGFloat(p.x + position.x), y = CGFloat(p.y + position.y), z = CGFloat(p.z + position.z)
                // The windows the pictures cover; the right Joy-Con's are mirrored.
                let down = (50 - y) / 100
                var mapped: CGPoint
                switch view {
                case 0:
                    mapped = uv(x, y)
                    // The cut-out's notches along the rail's outer edge would open onto the dark inside.
                    if rail { mapped.x = isLeft ? min(mapped.x, 345 / 363) : max(mapped.x, 19 / 363) }
                case 1: mapped = CGPoint(x: ((isLeft ? 21 : 15) - x) / 36, y: down)
                case 2: mapped = CGPoint(x: isLeft ? (z + 14) / 26 : 1 - (z + 14) / 26, y: down)
                case 3: mapped = CGPoint(x: isLeft ? (6 - z) / 12 : (z + 6) / 12, y: down)
                default: mapped = CGPoint(x: (x + 15) / 30, y: down)
                }
                if blank { mapped = CGPoint(x: 0.02, y: 0.5) }
                groups[view].append(Int32(vertices.count))
                vertices.append(p)
                normals.append(mesh.normals[i])
                uvs.append(mapped)
            }
        }
        let used = groups.indices.filter { !groups[$0].isEmpty }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals),
                                             SCNGeometrySource(textureCoordinates: uvs)],
                                   elements: used.map { SCNGeometryElement(indices: groups[$0], primitiveType: .triangles) })
        geometry.materials = used.map { skins[$0] }
        let node = SCNNode(geometry: geometry)
        node.position = position
        content.addChildNode(node)
        return node
    }

    private func round(_ mask: UInt32, at center: CGPoint, radius: CGFloat = 3.6, glyph: Glyph) {
        let circle = (0..<48).map { step -> CGPoint in
            let angle = CGFloat(step) / 48 * 2 * .pi
            return CGPoint(x: radius * cos(angle), y: radius * sin(angle))
        }
        key(mask, at: center, [circle], glyph: glyph)
    }

    /// A button cut out of the photo, raised off the shell. Pressed, it sinks and lights up.
    private func key(_ mask: UInt32, at center: CGPoint, _ outlines: [[CGPoint]], glyph: Glyph? = nil) {
        let cap = printed(photo)
        let node = SCNNode()
        node.position = SCNVector3(center.x, center.y, front + 0.1)
        content.addChildNode(node)
        for outline in outlines {
            let mesh = slab(outline, depth: 1.4, edge: 0.35)
            let uvs = mesh.vertices.map { uv(CGFloat($0.x) + center.x, CGFloat($0.y) + center.y) }
            add(mesh.geometry(uvs: uvs), cap, to: node)
        }
        let mark = glyph.map { label($0, size: 6, at: 0.72, on: node, ink: .white) }
        parts.append((mask, { [accent, photo, front] lit in
            cap.diffuse.contents = lit ? accent : photo
            mark?.isHidden = !lit
            node.position.z = front + (lit ? -0.35 : 0.1)
        }))
    }

    @discardableResult
    private func label(_ glyph: Glyph, size: CGFloat, at z: CGFloat, on parent: SCNNode,
                       ink: NSColor) -> SCNNode {
        let image = NSImage(size: NSSize(width: 160, height: 160), flipped: false) { _ in
            ink.setFill()
            ink.setStroke()
            switch glyph {
            case .text(let text):
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 90, weight: .semibold), .foregroundColor: ink,
                ]
                let box = (text as NSString).size(withAttributes: attributes)
                (text as NSString).draw(at: NSPoint(x: 80 - box.width / 2, y: 80 - box.height / 2),
                                        withAttributes: attributes)
            case .arrow(let degrees):
                let turn = NSAffineTransform()
                turn.translateX(by: 80, yBy: 80)
                turn.rotate(byDegrees: degrees)
                let path = NSBezierPath()
                path.move(to: NSPoint(x: 0, y: 30))
                path.line(to: NSPoint(x: 30, y: -20))
                path.line(to: NSPoint(x: -30, y: -20))
                path.close()
                turn.transform(path).fill()
            case .house:
                let path = NSBezierPath()
                for (index, p) in [(80, 122), (122, 82), (108, 82), (108, 44), (90, 44), (90, 68),
                                   (70, 68), (70, 44), (52, 44), (52, 82), (38, 82)].enumerated() {
                    let point = NSPoint(x: p.0, y: p.1)
                    if index == 0 { path.move(to: point) } else { path.line(to: point) }
                }
                path.close()
                path.fill()
            case .ring:
                let path = NSBezierPath(ovalIn: NSRect(x: 45, y: 45, width: 70, height: 70))
                path.lineWidth = 11
                path.stroke()
            }
            return true
        }
        let print = SCNMaterial()
        print.lightingModel = .constant
        print.diffuse.contents = image
        return add(SCNPlane(width: size, height: size), print, at: SCNVector3(0, 0, z), to: parent)
    }

    /// The broad coloured collar, and in its well the ball, neck and cap of the stick.
    private func stick(at center: CGPoint, click: UInt32) {
        let base = SCNVector3(center.x, center.y, front - 0.05)
        let lip = lathe([(8.4, 0), (8.15, 0.45)]) { [self] x, y in uv(x + center.x, y + center.y) }
        add(lip, printed(photo), at: base)
        add(lathe([(8.15, 0.45), (7.7, 0.95), (6.6, 1.1), (5.1, 0.95), (4.4, 0.4)]), material(collar, roughness: 0.55),
            at: base)
        add(lathe([(4.4, 0.4), (0, 0.3)]), material(rgb(0x08090A), roughness: 0.9), at: base)
        stickTilt.position = SCNVector3(center.x, center.y, front)
        content.addChildNode(stickTilt)
        add(lathe([(3.1, 0.2), (3, 1.3), (2.7, 1.8)]), material(rgb(0x5A5E64), roughness: 0.45), to: stickTilt)
        add(lathe([(2.7, 1.8), (3.5, 2.1), (3.7, 2.5), (3.4, 4)]), material(rgb(0x1C1E22), roughness: 0.6), to: stickTilt)
        let picture = NSImage(named: isLeft ? "JoyConLeftStick" : "JoyConRightStick") ?? NSImage()
        let top = printed(picture)
        // The sprite is 132 px, or 13.3 units, across.
        add(lathe([(0, 3.9), (5.2, 3.9), (6.2, 4.2), (6.55, 4.8), (6.35, 5.4), (5.8, 5.8), (0, 5.9)]) { x, y in
            CGPoint(x: x / 13.3 + 0.5, y: 0.5 - y / 13.3)
        }, top, to: stickTilt)
        parts.append((click, { [accent] in top.diffuse.contents = $0 ? accent : picture }))
    }

    // MARK: - Shapes

    private func bezier(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, steps: Int = 28) -> [CGPoint] {
        (0...steps).map { step in
            let t = CGFloat(step) / CGFloat(steps), s = 1 - t
            let w = [s * s * s, 3 * s * s * t, 3 * s * t * t, t * t * t]
            return CGPoint(x: w[0] * a.x + w[1] * b.x + w[2] * c.x + w[3] * d.x,
                           y: w[0] * a.y + w[1] * b.y + w[2] * c.y + w[3] * d.y)
        }
    }

    private func arc(_ cx: CGFloat, _ cy: CGFloat, _ radius: CGFloat, from: CGFloat) -> [CGPoint] {
        (0...8).map { step in
            let angle = (from + CGFloat(step) * 90 / 8) * .pi / 180
            return CGPoint(x: cx + radius * cos(angle), y: cy + radius * sin(angle))
        }
    }

    /// Counter-clockwise, read off the photo: how far the body reaches from the rail (px)
    /// at each height (px).
    private func bodyOutline() -> [CGPoint] {
        let reach: [(CGFloat, CGFloat)] = [
            (3, 20), (5, 49), (15, 126), (30, 170), (50, 205), (80, 240), (110, 262), (150, 281), (200, 295),
            (300, 298), (500, 299), (700, 298), (800, 288), (850, 274), (900, 247), (940, 208), (970, 155),
            (985, 103), (992, 30),
        ]
        // Catmull-Rom between the samples.
        let samples = reach.map { CGPoint(x: 15 - $0.1 / 9.94, y: 50 - $0.0 / 9.94) }
        var points = [CGPoint(x: 15, y: -49.6), CGPoint(x: 15, y: 49.4)]
        for i in 0..<samples.count - 1 {
            let a = samples[max(i - 1, 0)], b = samples[i], c = samples[i + 1]
            let d = samples[min(i + 2, samples.count - 1)]
            points += bezier(b, CGPoint(x: b.x + (c.x - a.x) / 6, y: b.y + (c.y - a.y) / 6),
                             CGPoint(x: c.x - (d.x - b.x) / 6, y: c.y - (d.y - b.y) / 6), c, steps: 5)
        }
        return isLeft ? points : points.reversed().map { CGPoint(x: -$0.x, y: $0.y) }
    }

    /// For the left Joy-Con; the right one mirrors it.
    private func shoulderCurve() -> [CGPoint] {
        bezier(CGPoint(x: 12, y: 49.6), CGPoint(x: -3, y: 50.4), CGPoint(x: -15, y: 43), CGPoint(x: -15.1, y: 24))
    }

    private func roundedRect(width: CGFloat, height: CGFloat, radius: CGFloat) -> [CGPoint] {
        let x = width / 2 - radius, y = height / 2 - radius
        return arc(x, -y, radius, from: -90) + arc(x, y, radius, from: 0)
            + arc(-x, y, radius, from: 90) + arc(-x, -y, radius, from: 180)
    }

    /// Extrudes a convex counter-clockwise outline, rounding the front by `edge` and the back
    /// by `backEdge`. With `inner`, the x direction of the rail, that side keeps `edge`.
    private func slab(_ outline: [CGPoint], depth: CGFloat, edge: CGFloat, backEdge: CGFloat? = nil,
                      inner: CGFloat? = nil) -> Mesh {
        // Coincident neighbours would have no normal.
        var points: [CGPoint] = []
        for p in outline where points.last.map({ hypot(p.x - $0.x, p.y - $0.y) > 0.01 }) ?? true {
            points.append(p)
        }
        let n = points.count
        func unit(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let length = max(hypot(x, y), 0.0001)
            return CGPoint(x: x / length, y: y / length)
        }
        let normals = (0..<n).map { i -> CGPoint in
            let a = points[(i + n - 1) % n], b = points[i], c = points[(i + 1) % n]
            let first = unit(b.y - a.y, a.x - b.x), second = unit(c.y - b.y, b.x - c.x)
            return unit(first.x + second.x, first.y + second.y)
        }

        var vertices: [SCNVector3] = [], directions: [SCNVector3] = []
        var indices: [Int32] = []
        func vertex(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat, _ normal: SCNVector3) {
            vertices.append(SCNVector3(x, y, z))
            directions.append(normal)
        }
        let steps = 7
        let back = (0..<steps).map { -CGFloat.pi / 2 * (1 - CGFloat($0) / CGFloat(steps - 1)) }
        let profile: [(angle: CGFloat, side: CGFloat)] = back.map { ($0, -1) } + back.reversed().map { (-$0, 1) }
        for (angle, side) in profile {
            for i in 0..<n {
                var radius = edge
                if side < 0, let backEdge {
                    let weight = inner.map { max(0, min(1, 1 - normals[i].x * $0)) } ?? 1
                    radius = max(edge, edge + (backEdge - edge) * weight)
                }
                let inset = radius * (1 - cos(angle)), z = side * (depth / 2 - radius) + radius * sin(angle)
                vertex(points[i].x - normals[i].x * inset, points[i].y - normals[i].y * inset, z,
                       SCNVector3(normals[i].x * cos(angle), normals[i].y * cos(angle), sin(angle)))
            }
        }
        for ring in 0..<profile.count - 1 {
            for i in 0..<n {
                let a = Int32(ring * n + i), b = Int32(ring * n + (i + 1) % n)
                let c = b + Int32(n), d = a + Int32(n)
                indices += [a, b, c, a, c, d]
            }
        }
        for (ring, direction) in [(0, CGFloat(-1)), (profile.count - 1, CGFloat(1))] {
            let start = Int32(vertices.count), z = direction * depth / 2
            for i in 0..<n {
                let p = vertices[ring * n + i]
                vertex(p.x, p.y, z, SCNVector3(0, 0, direction))
            }
            let cx = points.map(\.x).reduce(0, +) / CGFloat(n), cy = points.map(\.y).reduce(0, +) / CGFloat(n)
            vertex(cx, cy, z, SCNVector3(0, 0, direction))
            let center = Int32(vertices.count - 1)
            for i in 0..<n {
                let a = start + Int32(i), b = start + Int32((i + 1) % n)
                indices += direction > 0 ? [center, a, b] : [center, b, a]
            }
        }
        return Mesh(vertices: vertices, normals: directions, indices: indices)
    }

    /// A rounded solid swept along the shoulder curve, tapering shut at both ends. `outer`
    /// and `inner` are offsets from the curve, `depth` the back and front z at `t` in 0...1.
    private func loft(_ path: [CGPoint], side: CGFloat, outer: CGFloat, inner: CGFloat,
                      depth: (CGFloat) -> (CGFloat, CGFloat)) -> Mesh {
        let sides = 32
        var vertices: [SCNVector3] = [], indices: [Int32] = []
        for (i, p) in path.enumerated() {
            let a = path[max(i - 1, 0)], b = path[min(i + 1, path.count - 1)]
            let length = max(hypot(b.x - a.x, b.y - a.y), 0.0001)
            let nx = (b.y - a.y) / length, ny = -(b.x - a.x) / length
            let t = CGFloat(i) / CGFloat(path.count - 1)
            // Blunt at the top, pointed down the side.
            let taper = min(1, sqrt(t * 30) + 0.3, sqrt((1 - t) * 6) + 0.05)
            let (back, front) = depth(t)
            for k in 0..<sides {
                let angle = CGFloat(k) / CGFloat(sides) * 2 * .pi
                // A superellipse: flat faces with soft corners.
                let c = copysign(pow(abs(cos(angle)), 0.6), cos(angle))
                let s = copysign(pow(abs(sin(angle)), 0.6), sin(angle))
                let offset = outer - (outer - inner) / 2 * (1 - c * taper)
                let z = (back + front) / 2 + (front - back) / 2 * s * taper
                vertices.append(SCNVector3((p.x + nx * offset) * side, p.y + ny * offset, z))
            }
        }
        for i in 0..<path.count - 1 {
            for k in 0..<sides {
                let a = Int32(i * sides + k), b = Int32(i * sides + (k + 1) % sides)
                let c = b + Int32(sides), d = a + Int32(sides)
                // Mirroring turns the faces inside out, so wind the other way.
                indices += side > 0 ? [a, c, b, a, d, c] : [a, b, c, a, c, d]
            }
        }
        return smoothed(vertices, indices)
    }

    /// A profile of (radius, z), from the underside to the middle of the top, turned about z.
    private func lathe(_ profile: [(CGFloat, CGFloat)], uvs: ((CGFloat, CGFloat) -> CGPoint)? = nil) -> SCNGeometry {
        let sides = 64
        var vertices: [SCNVector3] = [], indices: [Int32] = []
        for (radius, z) in profile {
            for k in 0..<sides {
                let angle = CGFloat(k) / CGFloat(sides) * 2 * .pi
                vertices.append(SCNVector3(radius * cos(angle), radius * sin(angle), z))
            }
        }
        for i in 0..<profile.count - 1 {
            for k in 0..<sides {
                let a = Int32(i * sides + k), b = Int32(i * sides + (k + 1) % sides)
                indices += [a, b, b + Int32(sides), a, b + Int32(sides), a + Int32(sides)]
            }
        }
        return smoothed(vertices, indices).geometry(uvs: uvs.map { map in vertices.map { map(CGFloat($0.x), CGFloat($0.y)) } })
    }

    private func smoothed(_ vertices: [SCNVector3], _ indices: [Int32]) -> Mesh {
        var normals = [SIMD3<Double>](repeating: .zero, count: vertices.count)
        let points = vertices.map { SIMD3(Double($0.x), Double($0.y), Double($0.z)) }
        for face in stride(from: 0, to: indices.count, by: 3) {
            let (a, b, c) = (Int(indices[face]), Int(indices[face + 1]), Int(indices[face + 2]))
            let normal = simd_cross(points[b] - points[a], points[c] - points[a])
            normals[a] += normal
            normals[b] += normal
            normals[c] += normal
        }
        let smooth = normals.map { n -> SCNVector3 in
            let unit = simd_length(n) > 0 ? simd_normalize(n) : SIMD3(0, 0, 1)
            return SCNVector3(unit.x, unit.y, unit.z)
        }
        return Mesh(vertices: vertices, normals: smooth, indices: indices)
    }

    private func lightScene() {
        // A soft studio sky for the shell to reflect.
        scene.lightingEnvironment.contents = NSImage(size: NSSize(width: 256, height: 128), flipped: false) { rect in
            NSGradient(colors: [rgb(0x30343A), rgb(0x8A9099), rgb(0xFFFFFF)])?.draw(in: rect, angle: 90)
            return true
        }
        scene.lightingEnvironment.intensity = 1.3

        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.intensity = 500
        key.eulerAngles = SCNVector3(-0.6, -0.5, 0)
        scene.rootNode.addChildNode(key)
        let rim = SCNNode()
        rim.light = SCNLight()
        rim.light?.type = .directional
        rim.light?.intensity = 350
        rim.eulerAngles = SCNVector3(-0.3, 2.4, 0)
        scene.rootNode.addChildNode(rim)

        // Frames 108 units of height.
        let camera = SCNNode()
        camera.camera = SCNCamera()
        // 14 degrees frames the Joy-Con at its layout size; the canvas is taller.
        camera.camera?.fieldOfView = 2 * atan(JoyCon3DView.canvas.height * tan(7 * .pi / 180)) * 180 / .pi
        camera.camera?.zFar = 2000
        camera.position = SCNVector3(0, 0, 54 / tan(7 * CGFloat.pi / 180))
        scene.rootNode.addChildNode(camera)
    }
}

/// The model in a view: drag to turn it, let go and it settles back.
struct JoyCon3DView: View {
    let isLeft: Bool
    let colorway: JoyConColorway
    var player = 0
    var buttons: UInt32 = 0
    var stickX: Int16 = 0
    var stickY: Int16 = 0
    /// Resting turn in radians around the long axis; a drag adds to it.
    var yaw: CGFloat = 0
    /// A tracked pose to show instead of the resting turn.
    var orientation: simd_quatd?
    /// Radians the tracked pose is seen from: 0 is straight down onto a Joy-Con lying flat.
    var lean = Double.pi / 4
    /// 0 upright, 1 lying on its side, rail up, as each of two players holds one.
    var turn: CGFloat = 0

    /// How much larger than its layout size the scene is drawn, so a turning
    /// Joy-Con is never cut along the edges of a rectangle.
    static let canvas = CGSize(width: JoyConView.size.height * 1.2 / JoyConView.size.width, height: 1.2)

    @State private var drag = CGSize.zero

    var body: some View {
        JoyConSceneView(isLeft: isLeft, colorway: colorway, player: player, buttons: buttons,
                        stickX: stickX, stickY: stickY, drag: drag, yaw: yaw, orientation: orientation, lean: lean,
                        roll: (isLeft ? 1 : -1) * turn * .pi / 2)
            .frame(width: JoyConView.size.width * Self.canvas.width,
                   height: JoyConView.size.height * Self.canvas.height)
            .frame(width: turn > 0.5 ? JoyConView.size.height : JoyConView.size.width,
                   height: turn > 0.5 ? JoyConView.size.width : JoyConView.size.height)
            .overlay(Color.clear.contentShape(Rectangle()).gesture(
                DragGesture().onChanged { drag = $0.translation }.onEnded { _ in drag = .zero }))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(isLeft ? "Left" : "Right") Joy-Con" + (player > 0 ? ", player \(player)" : ""))
            .accessibilityValue(JoyConView(isLeft: isLeft, buttons: buttons).pressedNames)
    }
}

private struct JoyConSceneView: NSViewRepresentable {
    let isLeft: Bool
    let colorway: JoyConColorway
    let player: Int
    let buttons: UInt32
    let stickX: Int16
    let stickY: Int16
    let drag: CGSize
    let yaw: CGFloat
    let orientation: simd_quatd?
    let lean: Double
    let roll: CGFloat

    final class Coordinator {
        var model: JoyConModel?
        var colorway: JoyConColorway?
        /// The new colors, waiting for the old ones to turn their back.
        var next: JoyConModel?
        /// The latest input, for a model that takes over mid-turn.
        var pose: (JoyConModel) -> Void = { _ in }
        var resting: [Double] = []
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    // The oversized canvas lies over its neighbors: clicks must go through it.
    private final class Canvas: SCNView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

    }

    func makeNSView(context: Context) -> SCNView {
        let view = Canvas()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        // Each report eases over 80 ms, so it renders nearly all the time a Joy-Con
        // moves: at the display's own rate that was several frames per report.
        view.preferredFramesPerSecond = 30
        return view
    }

    /// The Joy-Con turns its back, changes colors there, and comes round.
    private func turnOver(_ view: SCNView, to model: JoyConModel, state: Coordinator) {
        let waiting = state.next != nil
        state.next = model
        view.prepare([model.scene], completionHandler: nil)
        // A turn already under way picks up the latest choice.
        if waiting { return }
        let half: CGFloat = isLeft ? .pi : -.pi
        state.model?.spin(from: 0, to: half, timing: .easeIn)
        DispatchQueue.main.asyncAfter(deadline: .now() + JoyConModel.halfSpin) { [weak view, weak state] in
            guard let view, let state, let model = state.next else { return }
            state.next = nil
            state.model = model
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0
            state.pose(model)
            SCNTransaction.commit()
            model.spin(from: -half, to: 0, timing: .easeOut)
            view.scene = model.scene
        }
    }

    func updateNSView(_ view: SCNView, context: Context) {
        let state = context.coordinator
        state.pose = { [drag, yaw, orientation, lean, roll, buttons, stickX, stickY, player] model in
            if let orientation {
                model.orient(orientation, lean: lean)
            } else {
                // A drag only tips it a little, as far as the gyro does on Controllers.
                model.turn(x: drag.height / 150, y: yaw + max(-0.35, min(0.35, drag.width / 80)))
            }
            // The roll is already a frame of SwiftUI's animation: SceneKit must not ease it again.
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0
            model.roll(roll)
            SCNTransaction.commit()
            model.apply(buttons: buttons, stickX: stickX, stickY: stickY, player: player)
        }
        var appeared = false
        if state.colorway != colorway {
            state.colorway = colorway
            let model = JoyConModel(isLeft: isLeft, colorway: colorway)
            if state.model == nil || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                state.model = model
                view.scene = model.scene
                appeared = true
            } else {
                turnOver(view, to: model, state: state)
            }
        }
        // A page change turns the model slowly; live input follows at once.
        let resting = [Double(yaw), orientation == nil ? 0 : 1, lean]
        SCNTransaction.begin()
        SCNTransaction.animationDuration = appeared ? 0 : state.resting == resting ? 0.08 : 0.45
        state.resting = resting
        if let model = state.model { state.pose(model) }
        SCNTransaction.commit()
    }
}
