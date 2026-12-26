import MapKit
import SwiftUI

/// The live map. An `MKMapView` driven frame by frame, so the car glides between once-a-second fixes.
struct MapCanvas: UIViewRepresentable {
    let app: AppModel
    var compact: Bool

    func makeCoordinator() -> MapDriver { MapDriver(app) }
    func makeUIView(context: Context) -> MKMapView { context.coordinator.start() }

    func updateUIView(_ view: MKMapView, context: Context) {
        let preferences = app.settings.prefs
        let driver = context.coordinator
        driver.compact = compact
        driver.isVisible = app.panel == .map
        driver.setStyle(app.map.look, traffic: preferences.showsTraffic)
        driver.setCar(preferences.body, paint: preferences.paint)
        driver.setFasterRoute(app.nav.active ? app.nav.fasterRoute : nil)
        driver.setRoute(revision: app.nav.revision, phase: app.nav.phase, night: app.night)
    }

    static func dismantleUIView(_ view: MKMapView, coordinator: MapDriver) { coordinator.stop() }
}

/// Owns the map view and moves the car, camera and route once per frame.
@MainActor final class MapDriver: NSObject {
    var compact = false
    /// False while another panel covers the map.
    var isVisible = true { didSet { if isVisible, !oldValue { catchUp() } } }

    private let app: AppModel
    private let map = MKMapView()
    private let car = MKPointAnnotation()
    private var flag: MKPointAnnotation?
    private let marks = MarkLayer()
    private var frames: FrameLoop?
    /// Seconds since the car last moved on the map.
    private var waited = 0.0

    // What's currently shown, so updates only touch what changed.
    private var styleShown = ""
    private var carShown = ""
    private var revision = -1
    private var phase = Navigator.Phase.idle
    private var night = false

    private var sprites: CarSprites?
    private var spriteTask: Task<Void, Never>?
    private var spriteShown: (angle: CarSprites.Angle, index: Int)?

    // Route layers.
    private var aheadRenderer: MKPolylineRenderer?
    private var drawnTo = -1.0
    private var faster: (path: RoutePath, route: UUID)?
    private var arrow: (overlay: TurnArrow, maneuver: Int)?

    // Smoothed motion.
    private var along = 0.0
    private var position: CLLocationCoordinate2D?
    private var course = 0.0
    private var heading = 0.0
    private var camera: SmartCamera?

    init(_ app: AppModel) { self.app = app }

    func start() -> MKMapView {
        map.delegate = self
        map.showsCompass = false
        map.showsScale = false
        map.addAnnotation(car)
        let gestures: [UIGestureRecognizer] = [
            UIPanGestureRecognizer(target: self, action: #selector(touched)),
            UIPinchGestureRecognizer(target: self, action: #selector(touched)),
            UIRotationGestureRecognizer(target: self, action: #selector(touched)),
        ]
        for gesture in gestures {
            gesture.delegate = self
            map.addGestureRecognizer(gesture)
        }
        frames = FrameLoop { [weak self] in self?.frame(after: $0) }
        return map
    }

    func stop() {
        frames?.stop()
        frames = nil
    }

    @objc private func touched(_ gesture: UIGestureRecognizer) {
        if gesture.state == .began || gesture.state == .changed { app.map.release() }
    }
}

// MARK: - Settings that change now and then

extension MapDriver {
    func setStyle(_ look: MapModel.Look, traffic: Bool) {
        let key = "\(look) \(traffic)"
        guard key != styleShown else { return }
        styleShown = key
        if look == .satellite {
            let style = MKHybridMapConfiguration(elevationStyle: .realistic)
            style.showsTraffic = traffic
            map.preferredConfiguration = style
        } else {
            // MapKit's muted style never draws traffic, whatever it's told.
            let style = MKStandardMapConfiguration(
                elevationStyle: .realistic,
                emphasisStyle: look == .muted && !traffic ? .muted : .default
            )
            style.showsTraffic = traffic
            style.pointOfInterestFilter =
                look == .muted ? .init(including: [.gasStation, .evCharger, .parking]) : .includingAll
            map.preferredConfiguration = style
        }
    }

    func setCar(_ body: BodyStyle, paint: String) {
        let key = body.rawValue + paint
        guard key != carShown else { return }
        carShown = key
        spriteTask?.cancel()
        spriteTask = Task {
            let new = await CarSprites.render(body, paint: paint)
            guard !Task.isCancelled else { return }
            sprites = new
            spriteShown = nil
        }
    }

    func setRoute(revision: Int, phase: Navigator.Phase, night: Bool) {
        guard revision != self.revision || phase != self.phase || night != self.night else { return }
        self.revision = revision
        self.phase = phase
        self.night = night
        drawRoute()
    }

    /// Draws the offered way from where it turns off, under the current route.
    func setFasterRoute(_ new: FasterRoute?) {
        guard new?.route.id != faster?.route else { return }
        if let faster { map.removeOverlay(faster.path) }
        faster = nil
        guard let new else { return }
        let line = new.route.line
        let path = RoutePath(line.slice(new.leavesAt - 20, line.length), role: .alternate)
        map.insertOverlay(path, at: 0, level: .aboveRoads)
        faster = (path, new.route.id)
    }

    private func drawRoute() {
        map.removeOverlays(map.overlays.filter { $0 !== faster?.path })
        aheadRenderer = nil
        arrow = nil
        drawnTo = -1
        drawFlag()

        let nav = app.nav
        guard let route = nav.route else { return }
        switch nav.phase {
        case .preview:
            for (index, other) in nav.routes.enumerated() where index != nav.selected {
                map.addOverlay(RoutePath(other.line, role: .alternate), level: .aboveRoads)
            }
            map.addOverlay(RoutePath(route.line, role: .casing), level: .aboveRoads)
            map.addOverlay(RoutePath(route.line, role: .ahead), level: .aboveRoads)
            showWhole(route)
        case .active:
            for role in [RoutePath.Role.casing, .passed, .ahead] {
                map.addOverlay(RoutePath(route.line, role: role), level: .aboveRoads)
            }
            along = nav.along
            app.map.recenter()
        case .idle, .planning, .arrived: break
        }
    }

    private func drawFlag() {
        if let flag { map.removeAnnotation(flag) }
        flag = nil
        guard let destination = app.nav.destination else { return }
        let new = MKPointAnnotation()
        new.coordinate = destination.coordinate
        new.title = destination.name
        map.addAnnotation(new)
        flag = new
    }

    private func showWhole(_ route: PlannedRoute) {
        app.map.hold()
        let area = MKPolyline(points: route.line.points, count: route.line.points.count).boundingMapRect
        let margins: UIEdgeInsets =
            compact
            ? .init(top: 80, left: 50, bottom: 280, right: 70)
            : .init(top: 70, left: 400, bottom: 70, right: 100)
        map.setVisibleMapRect(area, edgePadding: margins, animated: true)
    }
}

// MARK: - Every frame

extension MapDriver {
    /// Redrawing the map is the most expensive thing the app does, so a hidden map only moves often enough to
    /// have the right streets loaded when it comes back.
    private static let hiddenInterval = 10.0

    private func frame(after dt: Double) {
        waited += dt
        if isVisible || waited >= Self.hiddenInterval { catchUp() }
    }

    private func catchUp() {
        let dt = waited
        waited = 0
        let isMoving = advance(by: dt)
        frames?.pace = isVisible && isMoving ? .smooth : .idle
    }

    /// Returns false when nothing on the map is moving.
    private func advance(by dt: Double) -> Bool {
        guard map.bounds.width > 10, let fix = app.hub.fix else { return false }
        moveCar(fix, dt)
        returnToCarIfForgotten()
        let cameraMoved = app.map.following && moveCamera(dt)
        turnCarSprite()
        marks.update(map, from: app.hazards, nav: app.nav)
        updateArrow()
        updateProgress()
        return cameraMoved || app.hub.speed > 0
    }

    /// Smoothing that behaves the same at any frame rate.
    private func ease(_ rate: Double, _ dt: Double) -> Double { 1 - exp(-dt * rate) }

    /// Predicts where the car is now from the last fix, then glides there.
    private func moveCar(_ fix: Fix, _ dt: Double) {
        let nav = app.nav
        let speed = app.hub.speed
        let age = min(1.6, max(0, Date.now.timeIntervalSince(fix.time)))
        var goalCourse = app.hub.heading
        var goalHeading = goalCourse

        if nav.active, let line = nav.route?.line {
            let goal = min(line.length, nav.along + speed * age)
            if abs(goal - along) > 80 {
                along = goal
            } else {
                along += speed * dt
                along += (goal - along) * ease(2.2, dt)
            }
            position = line.coordinate(at: along)
            // Parked, the car keeps its own direction while the map already faces the route.
            if speed >= 1 { goalCourse = line.bearing(at: along + min(6, speed * 0.4), window: 7) }
            goalHeading = line.bearing(from: along, reach: SmartCamera.headingReach(speed: speed))
        } else {
            let goal = Geo.move(fix.coordinate, meters: speed * age, bearing: fix.course)
            position = position.map { Geo.blend($0, goal, ease(5, dt)) } ?? goal
        }

        if camera == nil {
            course = goalCourse
            heading = goalHeading
        }
        course = Geo.norm(course + Geo.wrap(goalCourse - course) * ease(7, dt))
        heading = Geo.norm(heading + Geo.wrap(goalHeading - heading) * ease(2.2, dt))
        guard let position else { return }
        let shown = car.coordinate
        if shown.latitude != position.latitude || shown.longitude != position.longitude { car.coordinate = position }
    }

    /// Goes back to the car once the driver stops exploring the map.
    private func returnToCarIfForgotten() {
        guard !app.map.following, app.nav.active, app.hub.speed > 3 else { return }
        if Date.now.timeIntervalSince(app.map.freeSince) > 10 { app.map.recenter() }
    }

    /// Returns false when the camera has settled.
    private func moveCamera(_ dt: Double) -> Bool {
        guard let position else { return false }
        let nav = app.nav
        let goal = SmartCamera.target(
            for: .init(
                speed: app.hub.speed,
                toTurn: nav.active ? nav.toNext : nil,
                gapAfterTurn: nav.gapAfterNext,
                flat: app.map.flat,
                mapHeight: map.bounds.height,
                latitude: position.latitude
            )
        )
        var view = camera ?? goal
        view.ease(to: goal, amount: ease(1.15, dt))
        camera = view

        let next = MKMapCamera(
            lookingAtCenter: Geo.move(position, meters: view.lookAhead, bearing: heading),
            fromDistance: view.distance,
            pitch: view.pitch,
            heading: heading
        )
        guard map.camera.differsVisibly(from: next) else { return false }
        map.camera = next
        return true
    }

    private func turnCarSprite() {
        guard let sprites, let view = map.view(for: car) else { return }
        let angle = CarSprites.Angle(mapPitch: map.camera.pitch)
        let turn = Geo.norm(course - map.camera.heading) / 360
        let index = Int((turn * Double(CarSprites.count)).rounded()) % CarSprites.count
        guard angle != spriteShown?.angle || index != spriteShown?.index else { return }
        // Going between 2D and 3D, one view of the car fades into the other.
        if let spriteShown, spriteShown.angle != angle {
            let fade = CATransition()
            fade.duration = 0.3
            view.layer.add(fade, forKey: "angle")
        }
        spriteShown = (angle, index)
        view.image = sprites.images(from: angle)[index]
    }

    /// Shows the arrow for the next turn from about 300 m out.
    private func updateArrow() {
        let nav = app.nav
        let maneuver = nav.active ? nav.next : nil
        let near = maneuver.map { $0.kind != .arrive && $0.along - along < max(300, app.hub.speed * 14) } ?? false
        let wanted = near ? maneuver : nil
        guard wanted?.id != arrow?.maneuver else { return }
        if let arrow { map.removeOverlay(arrow.overlay) }
        arrow = nil
        guard let wanted, let line = nav.route?.line, let overlay = TurnArrow.through(wanted, on: line) else { return }
        map.addOverlay(overlay, level: .aboveLabels)
        arrow = (overlay, wanted.id)
    }

    /// Greys out the road already driven, a few metres at a time.
    private func updateProgress() {
        guard let length = app.nav.route?.length, length > 0, let aheadRenderer else { return }
        guard abs(along - drawnTo) > 5 else { return }
        drawnTo = along
        aheadRenderer.strokeStart = along / length
        aheadRenderer.setNeedsDisplay()
    }
}

extension MKMapCamera {
    /// Every new camera redraws the map, so changes too small to see are skipped.
    fileprivate func differsVisibly(from other: MKMapCamera) -> Bool {
        abs(centerCoordinateDistance - other.centerCoordinateDistance) > 0.3
            || abs(Geo.wrap(heading - other.heading)) > 0.05
            || abs(pitch - other.pitch) > 0.05
            || MKMapPoint(centerCoordinate).distance(to: MKMapPoint(other.centerCoordinate)) > 0.08
    }
}

// MARK: - Map delegate

extension MapDriver: MKMapViewDelegate, UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gesture: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool { true }

    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        if let arrow = overlay as? TurnArrow { return arrow.renderer() }
        guard let path = overlay as? RoutePath else { return MKOverlayRenderer(overlay: overlay) }
        let renderer = path.renderer(previewing: phase == .preview, night: night)
        if path.role == .ahead, phase == .active {
            aheadRenderer = renderer
            drawnTo = -1
        }
        return renderer
    }

    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        if annotation === car { return carView(for: annotation) }
        if let pin = annotation as? MarkLayer.Pin { return marks.view(for: pin, on: mapView) }
        if annotation is MKUserLocation { return nil }
        let view = MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: nil)
        view.markerTintColor = Theme.routeColor
        view.glyphImage = UIImage(systemName: "flag.fill")
        view.displayPriority = .required
        return view
    }

    private func carView(for annotation: MKAnnotation) -> MKAnnotationView {
        let view =
            map.dequeueReusableAnnotationView(withIdentifier: "car")
            ?? MKAnnotationView(annotation: annotation, reuseIdentifier: "car")
        view.annotation = annotation
        view.zPriority = .max
        view.displayPriority = .required
        view.collisionMode = .none
        view.isEnabled = false
        view.accessibilityLabel = "Your car"
        spriteShown = nil
        return view
    }
}
