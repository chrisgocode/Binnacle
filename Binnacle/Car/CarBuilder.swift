import SceneKit
import UIKit

/// Builds a car out of lofted surfaces, so any body style and paint works without shipping models.
/// While building, +x is forward, +y is up and +z is the car's right; `build` turns it so forward is −z.
struct CarBuilder {
    private typealias Point = CarMesh.Point

    private let style: BodyStyle
    private let shape: CarShape
    private let paint: UIColor
    /// One flat colour with no detail, for other traffic.
    private let matte: Bool
    private let trim: UIColor

    /// Height of the car covered by the body pictures.
    private static let artHeight = 1.3
    /// The nose and tail pictures are a little wider than the body.
    private var artHalfWidth: Double { shape.halfWidth * 1.06 }
    private static let darkTrim = UIColor(white: 0.045, alpha: 1)
    private static let sides = [-1.0, 1.0]

    private init(style: BodyStyle, paint: UIColor, matte: Bool) {
        self.style = style
        self.paint = paint
        self.matte = matte
        shape = .of(style)
        trim = matte ? paint : UIColor(white: 0.07, alpha: 1)
    }

    /// Names its parts "wheel", "steer" (the front wheels' pivots) and, on materials, "rear" (the tail lamps).
    static func build(_ style: BodyStyle, paint: UIColor, matte: Bool = false) -> SCNNode {
        let builder = CarBuilder(style: style, paint: paint, matte: matte)
        let car = SCNNode()
        builder.addBody(to: car)
        builder.addCabin(to: car)
        if builder.shape.hasBed { builder.addBed(to: car) }
        builder.addFloor(to: car)
        builder.addWheels(to: car)
        builder.addMirrors(to: car)
        car.eulerAngles.y = .pi / 2

        let root = SCNNode()
        root.addChildNode(car)
        return root
    }
}

// MARK: - Body

extension CarBuilder {
    /// Exponent of the superellipse seen from above: higher is boxier.
    private static let planExponent = 7.0
    /// Exponent of the superellipse seen from the front.
    private static let sectionExponent = 4.6
    /// Points from the centre line of the roof to the sill on each side.
    private static let pointsPerSide = 34

    /// Sections swept from tail to nose, split so each part gets its own picture.
    private func addBody(to car: SCNNode) {
        let stations = bodyStations()
        let grid = stations.map(bodySection)
        let sideEnd = shape.halfLength * 0.80
        let noseStart = stations.firstIndex { $0 >= sideEnd }!
        let tailEnd = stations.lastIndex { $0 <= -sideEnd }!
        let inside = Point(0, 0.55, 0)

        let sides = CarMesh.surface(Array(grid[tailEnd...noseStart]), inside: inside) { point, _, _ in
            .init(x: (point.x + shape.halfLength) / (2 * shape.halfLength), y: 1 - point.y / Self.artHeight)
        }
        car.addChildNode(node(sides, paintMaterial(sideArt())))

        // Projected straight on, so the lamps wrap round the corners.
        let headOn: (Point, Int, Int) -> CGPoint = { point, _, _ in
            .init(x: (point.z + artHalfWidth) / (2 * artHalfWidth), y: 1 - point.y / Self.artHeight)
        }
        let nose = CarMesh.surface(Array(grid[noseStart...]), inside: inside, texture: headOn)
        let tail = CarMesh.surface(Array(grid[...tailEnd]), inside: inside, texture: headOn)
        car.addChildNode(node(nose, lampMaterial("front", art: noseArt, glow: 0.7)))
        car.addChildNode(node(tail, lampMaterial("rear", art: tailArt, glow: 0.3)))
    }

    /// Positions along the car, packed closely at the ends where the plan curves hardest.
    private func bodyStations() -> [Double] {
        let straightEnd = shape.halfLength * 0.9
        let widthThere = halfWidth(at: straightEnd) / shape.halfWidth
        let ends = (0...26).map { step in
            let width = widthThere * sin(Double(step) / 26 * .pi / 2)
            return shape.halfLength * pow(1 - pow(width, Self.planExponent), 1 / Self.planExponent)
        }
        let middle = (1..<150).map { -straightEnd + 2 * straightEnd * Double($0) / 150 }
        return ends.map { -$0 } + middle + ends.reversed()
    }

    private func halfWidth(at x: Double) -> Double {
        let remaining = max(0, 1 - pow(abs(x) / shape.halfLength, Self.planExponent))
        return shape.halfWidth * pow(remaining, 1 / Self.planExponent)
    }

    /// The body's bottom edge, which rises over the wheels.
    private func bottomEdge(at x: Double) -> Double {
        var height = shape.sill + 0.10 * pow(abs(x) / shape.halfLength, 6)
        for axle in shape.axles {
            let distance = abs(x - axle)
            if distance < shape.archRadius {
                let arch = (shape.archRadius * shape.archRadius - distance * distance).squareRoot()
                height = max(height, shape.wheelRadius + arch)
            }
        }
        return height
    }

    /// The outline across the car at one position, from the left sill over the top to the right sill.
    private func bodySection(at x: Double) -> [Point] {
        let height = shape.deckHeight(at: x) - shape.sill
        let width = halfWidth(at: x)
        let curve = 2 / Self.sectionExponent

        // The angle at which the sill or wheel arch cuts the outline.
        let cutHeight = max(0, (bottomEdge(at: x) - shape.sill) / height)
        let cutAngle = asin(min(1, pow(cutHeight, Self.sectionExponent / 2)))
        let towardsEnd = pow(abs(x) / shape.halfLength, 14)

        return (-Self.pointsPerSide...Self.pointsPerSide).map { step in
            let fraction = 1 - abs(Double(step)) / Double(Self.pointsPerSide)
            let angle = cutAngle + (.pi / 2 - cutAngle) * fraction
            let up = pow(sin(angle), curve)
            let out = pow(max(0, cos(angle)), curve)

            // The nose and tail lean back at the top and tuck in at the bottom.
            let lean = (x > 0 ? 0.16 * pow(up, 2.4) : 0.13 * pow(up, 3)) + 0.10 * pow(1 - up, 3)
            return Point(
                x - (x > 0 ? 1 : -1) * towardsEnd * lean,
                shape.sill + height * up,
                (step < 0 ? -1 : 1) * out * width * sideProfile(at: x, up: up)
            )
        }
    }

    /// How far out the side sits: tucked under the doors, creased at the waist, flared over the wheels.
    private func sideProfile(at x: Double, up: Double) -> Double {
        func bump(_ value: Double, around centre: Double, width: Double) -> Double {
            exp(-pow((value - centre) / width, 2))
        }
        let tuck = 0.075 * pow(1 - up, 2.2)
        let crease = 0.02 * bump(up, around: 0.42, width: 0.12)
        let flares = shape.axles.map { axle in
            0.030 * bump(x, around: axle, width: 0.42) * bump(up, around: 0.62, width: 0.3)
        }
        return 1 - tuck - crease + flares.reduce(0, +)
    }
}

// MARK: - Body pictures

extension CarBuilder {
    private var isRugged: Bool { style == .suv || style == .pickup }

    /// Shut lines, handles, sills and arch lips.
    private func sideArt() -> UIImage {
        let width = 2048.0
        let height = 512.0
        let pixelsPerMeter = width / (2 * shape.halfLength)
        func across(_ x: Double) -> Double { (x + shape.halfLength) * pixelsPerMeter }
        func down(_ y: Double) -> Double { (1 - y / Self.artHeight) * height }

        return CarArt.image(width: Int(width), height: Int(height)) { context in
            context.fillAll(paint, width: width, height: height)
            if matte { return }

            // Sill
            context.setFillColor(trim.cgColor)
            context.fill(.init(x: 0, y: down(shape.sill + 0.075), width: width, height: height))

            // Arch lips, drawn in metres so they stay round on the car.
            context.setStrokeColor(trim.cgColor)
            for axle in shape.axles {
                context.saveGState()
                context.translateBy(x: across(axle), y: down(shape.wheelRadius))
                context.scaleBy(x: pixelsPerMeter, y: height / Self.artHeight)
                context.setLineWidth(isRugged ? 0.10 : 0.035)
                context.addArc(
                    center: .zero,
                    radius: shape.archRadius,
                    startAngle: 0,
                    endAngle: 2 * .pi,
                    clockwise: false
                )
                context.strokePath()
                context.restoreGState()
            }

            // Shut lines
            let doorBottom = down(shape.sill + 0.10)
            context.setStrokeColor(UIColor(white: 0, alpha: 0.75).cgColor)
            context.setLineWidth(3.2)
            for (index, x) in shape.doorLines.enumerated() {
                context.move(to: .init(x: across(x), y: down(shape.deckHeight(at: x)) + 2))
                context.addCurve(
                    to: .init(x: across(x - (index == 0 ? 0.03 : -0.02)), y: doorBottom),
                    control1: .init(x: across(x + 0.05), y: down(0.7)),
                    control2: .init(x: across(x + 0.03), y: down(0.45))
                )
            }
            context.move(to: .init(x: across(shape.doorLines[0]), y: doorBottom))
            context.addLine(to: .init(x: across(shape.doorLines.last!), y: doorBottom))
            context.strokePath()

            // Handles
            context.setFillColor(UIColor(white: 0.12, alpha: 1).cgColor)
            for x in shape.doorLines.dropFirst() {
                let handle = CGRect(
                    x: across(x + 0.07),
                    y: down(shape.deckHeight(at: x) - 0.12),
                    width: 0.17 * pixelsPerMeter,
                    height: 9
                )
                context.addPath(UIBezierPath(roundedRect: handle, cornerRadius: 4).cgPath)
                context.fillPath()
            }
        }
    }

    /// Draws a picture of the car seen from the front or back. `box` takes metres: left, right, bottom, top.
    private func endArt(
        glow: Bool,
        draw: (CGContext, _ box: (Double, Double, Double, Double, Double) -> CGPath) -> Void
    ) -> UIImage {
        let width = 1024.0
        let height = 640.0
        func across(_ z: Double) -> Double { (z + artHalfWidth) / (2 * artHalfWidth) * width }
        func down(_ y: Double) -> Double { (1 - y / Self.artHeight) * height }

        return CarArt.image(width: Int(width), height: Int(height)) { context in
            context.fillAll(glow ? .black : paint, width: width, height: height)
            draw(context) { left, right, bottom, top, radius in
                let rect = CGRect(
                    x: across(left),
                    y: down(top),
                    width: across(right) - across(left),
                    height: down(bottom) - down(top)
                )
                return UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath
            }
        }
    }

    /// Bumper, intake and headlamps. With `glow`, only what lights up, on black.
    private func noseArt(glow: Bool) -> UIImage {
        let top = shape.noseHeight
        let edge = shape.halfWidth
        return endArt(glow: glow) { context, box in
            if !glow {
                context.setFillColor(Self.darkTrim.cgColor)
                context.addPath(box(-artHalfWidth, artHalfWidth, 0, shape.sill + 0.065, 0))
                context.addPath(box(-edge * 0.62, edge * 0.62, shape.sill + 0.09, top - 0.27, 26))
                context.addPath(box(-edge, -edge * 0.52, top - 0.175, top - 0.075, 16))
                context.addPath(box(edge * 0.52, edge, top - 0.175, top - 0.075, 16))
                context.fillPath()
                if isRugged {
                    context.addPath(box(-edge * 0.56, edge * 0.56, top - 0.20, top - 0.06, 14))
                    context.fillPath()
                }
            }
            // Three segments in each headlamp.
            context.setFillColor(UIColor(red: 1, green: 0.98, blue: 0.94, alpha: 1).cgColor)
            for side in Self.sides {
                for segment in 0..<3 {
                    let inner = side * edge * (0.56 + Double(segment) * 0.135)
                    let outer = inner + side * edge * 0.10
                    context.addPath(box(min(inner, outer), max(inner, outer), top - 0.148, top - 0.118, 5))
                }
            }
            context.fillPath()
        }
    }

    /// Bumper, plate and a light bar across the back. With `glow`, only what lights up, on black.
    private func tailArt(glow: Bool) -> UIImage {
        let top = shape.tailHeight
        let edge = shape.halfWidth
        return endArt(glow: glow) { context, box in
            if !glow {
                context.setFillColor(Self.darkTrim.cgColor)
                context.addPath(box(-artHalfWidth, artHalfWidth, 0, shape.sill + 0.13, 0))
                context.addPath(box(-edge * 0.28, edge * 0.28, top - 0.44, top - 0.29, 10))
                context.addPath(box(-edge, edge, top - 0.215, top - 0.115, 12))
                context.fillPath()
            }
            context.setFillColor(UIColor(red: 0.95, green: 0.03, blue: 0.02, alpha: 1).cgColor)
            context.addPath(box(-edge, edge, top - 0.176, top - 0.154, 4))
            context.addPath(box(-edge, -edge * 0.60, top - 0.20, top - 0.13, 10))
            context.addPath(box(edge * 0.60, edge, top - 0.20, top - 0.13, 10))
            context.fillPath()
        }
    }
}

// MARK: - Cabin

extension CarBuilder {
    private static let cabinExponent = 5.0
    private static let pointsAround = 128
    private static let wallRings = 18
    private static let roofRings = 12
    /// The roof curves up this much from the top of the walls to its centre.
    private static let roofCrown = 0.05

    /// Rounded rings rising from the beltline and closing over the roof.
    private func addCabin(to car: SCNNode) {
        let cabin = shape.cabin
        let wallTop = cabin.roofHeight - Self.roofCrown

        let walls = (0...Self.wallRings).map { step in
            let rise = Double(step) / Double(Self.wallRings)
            return cabinRing(rise: rise, scale: 1) { x in
                let base = shape.deckHeight(at: max(-shape.halfLength, min(shape.halfLength, x))) - 0.035
                return base + (wallTop - base) * rise
            }
        }
        let roof = (1...Self.roofRings).map { step in
            let angle = Double(step) / Double(Self.roofRings) * .pi / 2
            let height = wallTop + Self.roofCrown * pow(sin(angle), 0.8)
            return cabinRing(rise: 1, scale: max(0.001, cos(angle))) { _ in height }
        }

        let rings = walls + roof
        let centre = Point((cabin.windshieldBase + cabin.rearWindowBase) / 2, 0.8, 0)
        let surface = CarMesh.surface(rings, wraps: true, inside: centre) { _, ring, point in
            .init(x: Double(point) / Double(Self.pointsAround), y: Double(ring) / Double(rings.count - 1))
        }
        let material = paintMaterial(cabinArt(ringCount: rings.count - 1))
        if !matte {
            material.roughness.contents = 0.12
            material.metalness.contents = 0.0
        }
        car.addChildNode(node(surface, material))
    }

    /// One ring around the cabin. `rise` goes from 0 at the beltline to 1 at the roof.
    private func cabinRing(rise: Double, scale: Double, height: (Double) -> Double) -> [Point] {
        let cabin = shape.cabin
        let slope = pow(rise, 1.12)
        let front = cabin.windshieldBase + (cabin.roofFront - cabin.windshieldBase) * slope
        let rear = cabin.rearWindowBase + (cabin.roofRear - cabin.rearWindowBase) * slope
        let baseWidth = shape.halfWidth * 0.875
        let width = baseWidth + (cabin.roofHalfWidth - baseWidth) * pow(rise, 1.35)
        let curve = 2 / Self.cabinExponent

        return (0...Self.pointsAround).map { step in
            let angle = Double(step) / Double(Self.pointsAround) * 2 * .pi
            let x = (front + rear) / 2 + (front - rear) / 2 * scale * Self.signedPower(cos(angle), curve)
            return Point(x, height(x), width * scale * Self.signedPower(sin(angle), curve))
        }
    }

    private static func signedPower(_ value: Double, _ exponent: Double) -> Double {
        value < 0 ? -pow(-value, exponent) : pow(value, exponent)
    }

    /// Glass, pillars and roof. Across the picture is around the cabin; down it is beltline to roof.
    private func cabinArt(ringCount: Int) -> UIImage {
        let width = 1024.0
        let height = 512.0
        func down(ring: Double) -> Double { height * ring / Double(ringCount) }

        return CarArt.image(width: Int(width), height: Int(height)) { context in
            context.fillAll(paint, width: width, height: height)
            if matte {
                context.setFillColor(UIColor(white: 0.32, alpha: 1).cgColor)
                context.fill(.init(x: 0, y: 0, width: width, height: down(ring: 17)))
                return
            }
            let glassTop = down(ring: 16.6)
            func pillar(at position: Double, width pillarWidth: Double) {
                context.fill(.init(x: position * width - pillarWidth / 2, y: 0, width: pillarWidth, height: glassTop))
            }

            context.setFillColor(UIColor(red: 0.03, green: 0.04, blue: 0.05, alpha: 1).cgColor)
            context.fill(.init(x: 0, y: 0, width: width, height: glassTop))

            // Slim windshield pillars, wider ones at the back.
            context.setFillColor(paint.cgColor)
            pillar(at: 0.125, width: 9)
            pillar(at: 0.375, width: 20)
            pillar(at: 0.625, width: 20)
            pillar(at: 0.875, width: 9)

            // The post between the doors, on both sides.
            if shape.doorLines.count > 1 {
                let cabin = shape.cabin
                let centre = (cabin.windshieldBase + cabin.rearWindowBase) / 2
                let halfLength = (cabin.windshieldBase - cabin.rearWindowBase) / 2
                let along = max(-0.95, min(0.95, (shape.doorLines[1] - 0.05 - centre) / halfLength))
                let position = acos(Self.signedPower(along, Self.cabinExponent / 2)) / (2 * .pi)
                context.setFillColor(UIColor(white: 0.01, alpha: 1).cgColor)
                pillar(at: position, width: 10)
                pillar(at: 1 - position, width: 10)
            }

            // Panoramic roof
            if style != .pickup {
                context.setFillColor(UIColor(white: 0.02, alpha: 1).cgColor)
                context.fill(.init(x: 0, y: down(ring: 22.5), width: width, height: height))
            }
        }
    }
}

// MARK: - Other parts

extension CarBuilder {
    private func addBed(to car: SCNNode) {
        let bed = SCNBox(width: 1.42, height: 0.04, length: 1.30, chamferRadius: 0.015)
        let part = node(bed, plainMaterial(matte ? paint : UIColor(white: 0.03, alpha: 1), roughness: 0.95))
        part.position = .init(-1.72, 1.09, 0)
        car.addChildNode(part)
    }

    private func addFloor(to car: SCNNode) {
        let floor = SCNBox(
            width: shape.halfLength * 1.8,
            height: 0.22,
            length: shape.halfWidth * 1.45,
            chamferRadius: 0.05
        )
        let part = node(floor, plainMaterial(UIColor(white: 0.02, alpha: 1), roughness: 1))
        part.position = .init(0, shape.sill + 0.13, 0)
        car.addChildNode(part)
    }

    private func addWheels(to car: SCNNode) {
        let wellMaterial = plainMaterial(.black, roughness: 1)
        for axle in shape.axles {
            for side in Self.sides {
                // A dark drum hides the inside of the body behind the wheel.
                let well = SCNCylinder(radius: shape.archRadius - 0.035, height: 0.26)
                let wellPart = node(well, wellMaterial)
                wellPart.eulerAngles.x = .pi / 2
                wellPart.position = .init(axle, shape.wheelRadius + 0.02, side * (shape.halfWidth - 0.34))
                car.addChildNode(wellPart)

                let pivot = SCNNode()
                pivot.name = axle == shape.frontAxle ? "steer" : nil
                pivot.position = .init(axle, shape.wheelRadius, side * (shape.halfWidth - 0.125))
                // Flattened, a wheel is drawn as three pieces instead of nine.
                let wheel = wheel(side: side).flattenedClone()
                wheel.name = "wheel"
                pivot.addChildNode(wheel)
                car.addChildNode(pivot)
            }
        }
    }

    private func wheel(side: Double) -> SCNNode {
        let radius = shape.wheelRadius
        let wheel = SCNNode()

        /// Adds a round part, turned to face sideways.
        func addRound(_ geometry: SCNGeometry, _ material: SCNMaterial, outward: Double = 0) {
            let part = node(geometry, material)
            part.eulerAngles.x = .pi / 2
            part.position.z = Float(side * outward)
            wheel.addChildNode(part)
        }

        let tyre = SCNTube(innerRadius: radius * 0.74, outerRadius: radius, height: 0.235)
        tyre.radialSegmentCount = 56
        addRound(tyre, plainMaterial(matte ? UIColor(white: 0.25, alpha: 1) : CarArt.tyreBlack, roughness: 0.9))
        let dish = SCNCylinder(radius: radius * 0.75, height: 0.12)
        addRound(dish, plainMaterial(UIColor(white: matte ? 0.4 : 0.05, alpha: 1), roughness: 0.7))
        if matte { return wheel }

        let alloy = plainMaterial(UIColor(white: 0.80, alpha: 1), roughness: 0.28, metalness: 0.9)
        addRound(SCNTorus(ringRadius: radius * 0.735, pipeRadius: 0.011), alloy, outward: 0.112)
        addRound(SCNCylinder(radius: radius * 0.13, height: 0.04), alloy, outward: 0.098)
        for index in 0..<5 {
            let spoke = SCNShape(path: spokePath(), extrusionDepth: 0.03)
            spoke.chamferRadius = 0.006
            let part = node(spoke, alloy)
            part.eulerAngles.z = Float(index) * 2 * .pi / 5
            part.position.z = Float(side * 0.092)
            wheel.addChildNode(part)
        }
        return wheel
    }

    /// A spoke that forks into a V towards the rim.
    private func spokePath() -> UIBezierPath {
        let halfWidth = shape.wheelRadius * 0.10
        let length = shape.wheelRadius * 0.74
        let path = UIBezierPath()
        path.move(to: .init(x: -halfWidth * 0.75, y: 0))
        path.addLine(to: .init(x: -halfWidth * 1.05, y: length))
        path.addLine(to: .init(x: -halfWidth * 0.30, y: length))
        path.addLine(to: .init(x: 0, y: length * 0.42))
        path.addLine(to: .init(x: halfWidth * 0.30, y: length))
        path.addLine(to: .init(x: halfWidth * 1.05, y: length))
        path.addLine(to: .init(x: halfWidth * 0.75, y: 0))
        path.close()
        return path
    }

    private func addMirrors(to car: SCNNode) {
        let x = shape.cabin.windshieldBase - 0.40
        let y = shape.deckHeight(at: x) + 0.075
        let z = shape.halfWidth * 0.875
        for side in Self.sides {
            let shell = SCNBox(width: 0.13, height: 0.115, length: 0.20, chamferRadius: 0.05)
            shell.chamferSegmentCount = 8
            let mirror = node(shell, paintMaterial(paint))
            mirror.position = .init(x, y, side * (z + 0.11))
            mirror.eulerAngles.y = Float(side * 0.18)
            car.addChildNode(mirror)

            let arm = node(
                SCNBox(width: 0.06, height: 0.03, length: 0.16, chamferRadius: 0.012),
                plainMaterial(trim, roughness: 0.6)
            )
            arm.position = .init(x, y - 0.05, side * (z + 0.01))
            car.addChildNode(arm)
        }
    }
}

// MARK: - Materials

extension CarBuilder {
    private func node(_ geometry: SCNGeometry, _ material: SCNMaterial) -> SCNNode {
        geometry.materials = [material]
        return SCNNode(geometry: geometry)
    }

    /// `contents` is a colour or a picture.
    private func paintMaterial(_ contents: Any) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = contents
        material.isDoubleSided = true
        material.metalness.contents = matte ? 0.0 : 0.25
        material.roughness.contents = matte ? 0.75 : 0.32
        if !matte {
            material.clearCoat.contents = 1.0
            material.clearCoatRoughness.contents = 0.04
        }
        return material
    }

    private func plainMaterial(_ color: UIColor, roughness: Double, metalness: Double = 0) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = color
        material.roughness.contents = roughness
        material.metalness.contents = metalness
        material.isDoubleSided = true
        return material
    }

    /// Paint whose lamps light up.
    private func lampMaterial(_ name: String, art: (_ glow: Bool) -> UIImage, glow: Double) -> SCNMaterial {
        let material = paintMaterial(matte ? paint : art(false))
        material.name = name
        if !matte {
            material.emission.contents = art(true)
            material.emission.intensity = glow
        }
        return material
    }
}
