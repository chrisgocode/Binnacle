import SceneKit
import UIKit

/// Draws a `CarStage` and animates it between updates.
final class CarStageView: SCNView {
    private let cameraNode = SCNNode()
    private let light = SCNNode()
    private let car = StageCar()
    private let road = StageRoad()
    private let traffic = StageTraffic()

    private var stage: CarStage?
    private var frames: FrameLoop?

    // The parked camera, moved by hand.
    private var yaw = 0.62
    private var pitch = 0.20
    private var pinchZoom = 1.0
    private var lastTouch = Date.distantPast
    /// Radians the turntable still has to go. It turns the parked car once, then rests so the device can cool.
    private var turnLeft = CarStageView.fullTurn
    private static let fullTurn = 2 * Double.pi

    /// 0 is the parked view and 1 the chase view.
    private var chase = 0.0
    private var speed = 0.0

    init() {
        super.init(frame: .zero, options: nil)
        isOpaque = true
        antialiasingMode = .multisampling4X
        preferredFramesPerSecond = 60
        buildScene()

        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(spin)))
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(zoom)))

        frames = FrameLoop { [weak self] in self?.step($0) }

        isAccessibilityElement = true
        accessibilityLabel = "3D view of your car"
        accessibilityTraits = .image
    }

    required init?(coder: NSCoder) { nil }

    func stop() {
        frames?.stop()
        frames = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        frames?.pace = .smooth
    }

    private func buildScene() {
        let scene = SCNScene()
        self.scene = scene
        let camera = SCNCamera()
        camera.zNear = 0.1
        camera.zFar = 260
        cameraNode.camera = camera
        pointOfView = cameraNode

        let sun = SCNLight()
        sun.type = .directional
        light.light = sun
        light.eulerAngles = .init(-1.0, 0.7, 0)

        for node in [road.node, car.node, traffic.node, cameraNode, light] { scene.rootNode.addChildNode(node) }
    }

    // MARK: Touch

    @objc private func spin(_ gesture: UIPanGestureRecognizer) {
        let movement = gesture.translation(in: self)
        gesture.setTranslation(.zero, in: self)
        yaw -= movement.x * 0.009
        pitch = max(0.03, min(1.2, pitch + movement.y * 0.006))
        touched()
    }

    @objc private func zoom(_ gesture: UIPinchGestureRecognizer) {
        pinchZoom = max(0.65, min(1.5, pinchZoom / gesture.scale))
        gesture.scale = 1
        touched()
    }

    private func touched() {
        lastTouch = .now
        turnLeft = Self.fullTurn
        frames?.pace = .smooth
    }

    // MARK: Updates

    func show(_ stage: CarStage) {
        let previous = self.stage
        guard stage != previous else { return }
        self.stage = stage
        frames?.pace = .smooth
        if previous?.night != stage.night { applyLighting(night: stage.night) }
        if previous?.style != stage.style || previous?.paint != stage.paint {
            car.rebuild(stage.style, paint: UIColor(hex: stage.paint))
            turnLeft = Self.fullTurn
        }
        if previous == nil {
            // Start in place rather than sweeping in.
            chase = stage.driving ? 1 : 0
            speed = stage.speed
            if stage.driving { step(0) }
        }
    }

    private func applyLighting(night: Bool) {
        // Opaque page colour: SceneKit double-multiplies soft edges when drawn over a clear layer.
        let page = Theme.groundColor(night: night)
        backgroundColor = page
        scene?.background.contents = page
        scene?.lightingEnvironment.contents = CarArt.studio(night: night)
        scene?.lightingEnvironment.intensity = night ? 1.6 : 1.3
        light.light?.intensity = night ? 750 : 420
        car.applyLighting(night: night)
        road.applyLighting(night: night)
    }

    private func step(_ dt: Double) {
        guard let stage, bounds.width > 1 else { return }
        chase += ((stage.driving ? 1 : 0) - chase) * ease(2.4, dt)
        if chase < 0.002 { chase = 0 }
        speed += (stage.speed - speed) * ease(5, dt)
        if speed < 0.01 { speed = 0 }
        if stage.driving { turnLeft = Self.fullTurn } else { turnTable(dt) }

        car.step(dt, stage: stage, speed: speed)
        road.step(dt, speed: speed, opacity: chase)
        traffic.step(dt, sightings: stage.sightings, night: stage.night, opacity: chase)
        placeCamera(for: stage)
        frames?.pace = pace(for: stage)
    }

    private func turnTable(_ dt: Double) {
        guard turnLeft > 0, !UIAccessibility.isReduceMotionEnabled, Date.now.timeIntervalSince(lastTouch) > 5 else {
            return
        }
        // Slows down over the last stretch.
        let turn = min(turnLeft, dt * 0.05 * min(1, 0.05 + turnLeft / 0.2))
        yaw += turn
        turnLeft -= turn
    }

    /// Every step redraws the scene, so it stops once nothing moves.
    private func pace(for stage: CarStage) -> FrameLoop.Pace {
        if stage.driving || chase > 0 || speed > 0 || car.isSettling { return .smooth }
        if turnLeft > 0, !UIAccessibility.isReduceMotionEnabled { return .gentle }
        return .paused
    }

    /// Keeps the whole car in frame whatever the container's shape.
    private func placeCamera(for stage: CarStage) {
        let aspect = bounds.width / bounds.height
        let carLength = CarShape.of(stage.style).halfLength * 2
        let distance = max(7.8, carLength * 1.26 / (0.536 * aspect)) * pinchZoom / stage.zoom
        let direction = SIMD3(sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
        let parkedTarget = SIMD3(0, 0.55, 0)
        let parkedPosition = parkedTarget + direction * distance

        let pullBack = max(1, 0.95 / aspect)
        let chaseTarget = SIMD3(0, 0.2, -5.2)
        let chasePosition = SIMD3(0, 4.0 * pullBack, 9.6 * pullBack)

        let blend = chase * chase * (3 - 2 * chase)
        var position = parkedPosition + (chasePosition - parkedPosition) * blend
        // Stay above the ground while swinging round.
        if blend > 0.01, blend < 0.99 { position.y = max(position.y, 1.2) }
        let target = parkedTarget + (chaseTarget - parkedTarget) * blend

        cameraNode.camera?.fieldOfView = 30 + 8 * blend
        cameraNode.position = .init(position.x, position.y, position.z)
        cameraNode.look(
            at: .init(target.x, target.y, target.z),
            up: .init(0, 1, 0),
            localFront: .init(0, 0, -1)
        )
    }
}

/// The share of the remaining way to go this frame. Higher rates settle sooner.
private func ease(_ rate: Double, _ dt: Double) -> Double { 1 - exp(-dt * rate) }

// MARK: - The car

/// The user's car with its shadow, and the parts of it that move.
@MainActor private final class StageCar {
    let node = SCNNode()
    private let shadow = SCNNode()
    private var body: SCNNode?
    private var wheels: [SCNNode] = []
    private var steeringPivots: [SCNNode] = []
    private var tailLamps: SCNMaterial?
    private var wheelAngle = 0.0
    private var steering = 0.0
    /// True while the front wheels are still straightening.
    private(set) var isSettling = false

    private static let wheelRadius = 0.35

    init() {
        let plane = SCNPlane(width: 3.7, height: 7.4)
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = CarArt.shadow()
        material.writesToDepthBuffer = false
        plane.materials = [material]
        shadow.geometry = plane
        shadow.eulerAngles.x = -.pi / 2
        shadow.position.y = 0.012
        shadow.renderingOrder = -1
        node.addChildNode(shadow)
    }

    func rebuild(_ style: BodyStyle, paint: UIColor) {
        body?.removeFromParentNode()
        let new = CarBuilder.build(style, paint: paint)
        node.addChildNode(new)
        body = new
        wheels = new.childNodes { child, _ in child.name == "wheel" }
        steeringPivots = new.childNodes { child, _ in child.name == "steer" }
        tailLamps =
            new.childNodes { child, _ in child.geometry?.firstMaterial?.name == "rear" }.first?.geometry?.firstMaterial
    }

    func applyLighting(night: Bool) { shadow.opacity = night ? 1 : 0.8 }

    func step(_ dt: Double, stage: CarStage, speed: Double) {
        wheelAngle -= speed * dt / Self.wheelRadius
        let turn = max(-0.35, min(0.35, -stage.lateral / max(4, stage.speed) * 0.9))
        steering += (turn - steering) * ease(4, dt)
        isSettling = abs(turn - steering) > 0.002
        for wheel in wheels { wheel.eulerAngles.z = Float(wheelAngle) }
        for pivot in steeringPivots { pivot.eulerAngles.y = Float(steering) }

        // Lean in bends, and dip or lift with the brakes and throttle.
        node.eulerAngles.z = Float(max(-0.02, min(0.02, stage.lateral * 0.005)))
        body?.eulerAngles.x = Float(max(-0.015, min(0.015, stage.accel * 0.004)))
        tailLamps?.emission.intensity = stage.driving && stage.accel < -0.7 ? 1.6 : 0.35
    }
}

// MARK: - The road

/// Three lanes whose dashes scroll past at the car's speed.
@MainActor private final class StageRoad {
    let node = SCNNode()
    private let surface = SCNMaterial()
    private let paint = SCNMaterial()
    private let dashes = SCNNode()
    private var scroll = 0.0

    private static let laneEdge = 1.8
    private static let roadEdge = 5.4
    private static let dashSpacing = 9.0
    private static let dashesPerLine = 14

    init() {
        surface.lightingModel = .constant
        surface.transparent.contents = CarArt.roadFade()
        surface.writesToDepthBuffer = false
        let plane = SCNPlane(width: 19, height: 130)
        plane.materials = [surface]
        let ground = SCNNode(geometry: plane)
        ground.eulerAngles.x = -.pi / 2
        ground.position = .init(0, -0.01, -45)
        ground.renderingOrder = -3
        node.addChildNode(ground)

        paint.lightingModel = .constant
        for x in [-Self.roadEdge, Self.roadEdge] {
            let line = stripe(width: 0.12, length: 62, at: .init(x, 0, -19))
            line.opacity = 0.7
            node.addChildNode(line)
        }
        let pattern = SCNNode()
        for x in [-Self.laneEdge, Self.laneEdge] {
            for index in 0..<Self.dashesPerLine {
                let start = 12 - Double(index) * Self.dashSpacing
                pattern.addChildNode(stripe(width: 0.13, length: 3.2, at: .init(x, 0, start)))
            }
        }
        dashes.addChildNode(pattern.flattenedClone())
        node.addChildNode(dashes)
    }

    private func stripe(width: Double, length: Double, at position: SCNVector3) -> SCNNode {
        let box = SCNBox(width: width, height: 0.002, length: length, chamferRadius: 0)
        box.materials = [paint]
        let node = SCNNode(geometry: box)
        node.position = position
        return node
    }

    func applyLighting(night: Bool) {
        paint.diffuse.contents = UIColor(white: night ? 0.62 : 0.60, alpha: 1)
        surface.diffuse.contents = UIColor(white: night ? 0.13 : 0.80, alpha: 1)
    }

    func step(_ dt: Double, speed: Double, opacity: Double) {
        node.isHidden = opacity == 0
        if opacity == 0 { return }
        node.opacity = opacity
        scroll = (scroll + speed * dt).truncatingRemainder(dividingBy: Self.dashSpacing)
        dashes.position.z = Float(scroll)
    }
}

// MARK: - Traffic

/// What the camera sees around the car, as plain grey shapes.
@MainActor private final class StageTraffic {
    let node = SCNNode()
    private var visible: [Int: Vehicle] = [:]
    private var prototypes: [Prototype: SCNNode] = [:]

    private struct Vehicle {
        var node: SCNNode
        var x: Double
        var z: Double
    }

    private struct Prototype: Hashable {
        var kind: Sighting.Kind
        var night: Bool
    }

    func step(_ dt: Double, sightings: [Sighting], night: Bool, opacity: Double) {
        node.opacity = opacity
        let current = Set(sightings.map(\.id))
        for (id, vehicle) in visible where !current.contains(id) {
            vehicle.node.runAction(.sequence([.fadeOut(duration: 0.3), .removeFromParentNode()]))
            visible[id] = nil
        }
        for sighting in sightings {
            let x = sighting.side
            // Measured from the phone, which sits behind the car's nose.
            let z = -sighting.ahead - 2
            var vehicle = visible[sighting.id] ?? add(sighting.kind, night: night, x: x, z: z)
            vehicle.x += (x - vehicle.x) * ease(6, dt)
            vehicle.z += (z - vehicle.z) * ease(6, dt)
            vehicle.node.position = .init(vehicle.x, 0, vehicle.z)
            visible[sighting.id] = vehicle
        }
    }

    private func add(_ kind: Sighting.Kind, night: Bool, x: Double, z: Double) -> Vehicle {
        let shape = copy(of: .init(kind: kind, night: night))
        shape.opacity = 0
        shape.runAction(.fadeIn(duration: 0.4))
        node.addChildNode(shape)
        return Vehicle(node: shape, x: x, z: z)
    }

    private func copy(of prototype: Prototype) -> SCNNode {
        let original = prototypes[prototype] ?? Self.build(prototype)
        prototypes[prototype] = original
        return original.clone()
    }

    private static func build(_ prototype: Prototype) -> SCNNode {
        let grey = UIColor(white: prototype.night ? 0.55 : 0.66, alpha: 1)
        if prototype.kind == .car { return CarBuilder.build(.sedan, paint: grey, matte: true) }

        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = grey
        material.roughness.contents = 0.7

        let node = SCNNode()
        func add(_ geometry: SCNGeometry, height: Double) {
            geometry.materials = [material]
            let part = SCNNode(geometry: geometry)
            part.position.y = Float(height)
            node.addChildNode(part)
        }
        switch prototype.kind {
        case .car:
            break
        case .truck:
            add(SCNBox(width: 2.4, height: 2.6, length: 6.5, chamferRadius: 0.15), height: 1.75)
        case .bike:
            add(SCNBox(width: 0.35, height: 0.8, length: 1.9, chamferRadius: 0.17), height: 0.6)
            add(SCNCapsule(capRadius: 0.24, height: 1.0), height: 1.35)
        case .person:
            add(SCNCapsule(capRadius: 0.24, height: 1.4), height: 0.75)
            add(SCNSphere(radius: 0.14), height: 1.62)
        case .light:
            add(SCNBox(width: 0.4, height: 1.05, length: 0.3, chamferRadius: 0.08), height: 4.6)
            add(SCNCylinder(radius: 0.05, height: 4.1), height: 2.05)
        }
        return node
    }
}
