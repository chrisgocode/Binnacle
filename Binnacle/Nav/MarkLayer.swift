import MapKit
import UIKit

/// Keeps the signs near the middle of the map drawn on it.
@MainActor final class MarkLayer {
    final class Pin: MKPointAnnotation {
        let kind: RoadMark.Kind
        let standsOut: Bool

        init(_ mark: RoadMark, standsOut: Bool) {
            kind = mark.kind
            self.standsOut = standsOut
            super.init()
            coordinate = mark.coordinate
        }
    }

    private struct Moment {
        var center: MKMapPoint
        var cameraDistance: Double
        var version: Int
        /// Nil without a route.
        var route: Int?
    }

    private var pins: [RoadMark: Pin] = [:]
    private var last: Moment?

    /// Cheap to call every frame: it only looks again once the map has moved a fair bit or the signs have changed.
    func update(_ map: MKMapView, from hazards: RoadHazards, nav: Navigator) {
        let center = map.centerCoordinate
        let now = Moment(
            center: .init(center),
            cameraDistance: map.camera.centerCoordinateDistance,
            version: hazards.marksVersion,
            route: nav.active ? nav.revision : nil
        )
        if let last, last.version == now.version, last.route == now.route,
            last.center.distance(to: now.center) < now.cameraDistance * 0.05,
            abs(last.cameraDistance / now.cameraDistance - 1) < 0.05
        {
            return
        }
        last = now

        let wanted = RoadMark.visible(
            hazards.marks(near: center),
            around: center,
            cameraDistance: now.cameraDistance,
            route: nav.active ? nav.route.map { .init(line: $0.line, along: nav.along) } : nil,
            shown: Set(pins.keys)
        )
        let gone = pins.keys.filter { wanted[$0] != pins[$0]?.standsOut }
        map.removeAnnotations(gone.compactMap { pins.removeValue(forKey: $0) })
        let new = wanted.filter { pins[$0.key] == nil }.map { ($0.key, Pin($0.key, standsOut: $0.value)) }
        for (mark, pin) in new { pins[mark] = pin }
        map.addAnnotations(new.map(\.1))
    }

    func view(for pin: Pin, on map: MKMapView) -> MKAnnotationView {
        let name = "mark"
        let view =
            map.dequeueReusableAnnotationView(withIdentifier: name)
            ?? MKAnnotationView(annotation: pin, reuseIdentifier: name)
        view.annotation = pin
        view.image = MarkArt.image(of: pin.kind, faded: !pin.standsOut)
        view.isEnabled = false
        view.collisionMode = .circle
        view.displayPriority = Self.priority(of: pin)
        view.accessibilityLabel = pin.kind.title
        return view
    }

    /// Where two would overlap, the map keeps the one that matters more.
    private static func priority(of pin: Pin) -> MKFeatureDisplayPriority {
        guard pin.standsOut else { return .defaultHigh }
        return switch pin.kind {
        case .camera, .crossing: .init(rawValue: 990)
        case .stop: .init(rawValue: 900)
        case .light: .init(rawValue: 850)
        case .bump: .init(rawValue: 800)
        case .yield: .init(rawValue: 750)
        }
    }
}

/// Small drawings of the signs, made once.
@MainActor private enum MarkArt {
    private static var made: [RoadMark.Kind: UIImage] = [:]
    private static var madeFaded: [RoadMark.Kind: UIImage] = [:]

    private static let red = UIColor(red: 0.78, green: 0.07, blue: 0.12, alpha: 1)
    private static let amber = UIColor(red: 1, green: 0.76, blue: 0.03, alpha: 1)
    private static let green = UIColor(red: 0.16, green: 0.75, blue: 0.36, alpha: 1)
    private static let housing = UIColor(white: 0.09, alpha: 1)

    static func image(of kind: RoadMark.Kind, faded: Bool) -> UIImage {
        if let image = faded ? madeFaded[kind] : made[kind] { return image }
        let full = draw(kind)
        made[kind] = full
        let small = picture(full.size.width * 0.7, full.size.height * 0.7) {
            full.draw(in: $0, blendMode: .normal, alpha: 0.5)
        }
        madeFaded[kind] = small
        return faded ? small : full
    }

    private static func draw(_ kind: RoadMark.Kind) -> UIImage {
        switch kind {
        case .stop: stop()
        case .yield: yield()
        case .light: light()
        case .camera: badge("camera.fill", on: UIColor(red: 0.11, green: 0.33, blue: 0.75, alpha: 1), ink: .white)
        case .crossing: badge("tram.fill", on: amber, ink: .black)
        case .bump: bump()
        }
    }

    private static func picture(_ width: CGFloat, _ height: CGFloat, _ draw: (CGRect) -> Void) -> UIImage {
        let size = CGSize(width: width, height: height)
        return UIGraphicsImageRenderer(size: size).image { _ in draw(.init(origin: .zero, size: size)) }
    }

    private static func fill(_ path: UIBezierPath, _ color: UIColor) {
        color.setFill()
        path.fill()
    }

    private static func polygon(_ points: [CGPoint]) -> UIBezierPath {
        let path = UIBezierPath()
        path.move(to: points[0])
        for point in points.dropFirst() { path.addLine(to: point) }
        path.close()
        path.lineJoinStyle = .round
        return path
    }

    private static func octagon(center: CGPoint, radius: CGFloat) -> UIBezierPath {
        polygon(
            (0..<8).map {
                let angle = (CGFloat($0) + 0.5) * .pi / 4
                return .init(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
            }
        )
    }

    private static func stop() -> UIImage {
        picture(26, 26) { area in
            let center = CGPoint(x: area.midX, y: area.midY)
            fill(octagon(center: center, radius: 13.5), .white)
            fill(octagon(center: center, radius: 12), red)
            let text = NSAttributedString(
                string: "STOP",
                attributes: [
                    .font: UIFont.systemFont(ofSize: 7.5, weight: .heavy, width: .condensed),
                    .foregroundColor: UIColor.white,
                ]
            )
            let size = text.size()
            text.draw(at: .init(x: center.x - size.width / 2, y: center.y - size.height / 2))
        }
    }

    private static func yield() -> UIImage {
        picture(24, 22) { _ in
            let outline = polygon([.init(x: 2, y: 2), .init(x: 22, y: 2), .init(x: 12, y: 19.5)])
            outline.lineWidth = 3.5
            fill(outline, .white)
            red.setStroke()
            outline.stroke()
        }
    }

    private static func light() -> UIImage {
        picture(14, 28) { area in
            fill(.init(roundedRect: area, cornerRadius: 5), .white)
            fill(.init(roundedRect: area.insetBy(dx: 1.2, dy: 1.2), cornerRadius: 4), housing)
            for (index, color) in [red, amber, green].enumerated() {
                let middle = area.midY + CGFloat(index - 1) * 7.6
                fill(.init(ovalIn: .init(x: area.midX - 3, y: middle - 3, width: 6, height: 6)), color)
            }
        }
    }

    private static func badge(_ symbol: String, on color: UIColor, ink: UIColor) -> UIImage {
        picture(28, 28) { area in
            fill(.init(ovalIn: area), .white)
            fill(.init(ovalIn: area.insetBy(dx: 1.5, dy: 1.5)), color)
            let style = UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)
            guard
                let image = UIImage(systemName: symbol, withConfiguration: style)?
                    .withTintColor(ink, renderingMode: .alwaysOriginal)
            else { return }
            image.draw(at: .init(x: area.midX - image.size.width / 2, y: area.midY - image.size.height / 2))
        }
    }

    /// The yellow diamond with a hump on it.
    private static func bump() -> UIImage {
        picture(28, 28) { area in
            @MainActor func diamond(_ radius: CGFloat) -> UIBezierPath {
                polygon([
                    .init(x: area.midX, y: area.midY - radius), .init(x: area.midX + radius, y: area.midY),
                    .init(x: area.midX, y: area.midY + radius), .init(x: area.midX - radius, y: area.midY),
                ])
            }
            fill(diamond(14), housing)
            fill(diamond(12.3), amber)
            let hump = UIBezierPath()
            hump.move(to: .init(x: 7, y: 17))
            hump.addCurve(
                to: .init(x: 21, y: 17),
                controlPoint1: .init(x: 11, y: 8.5),
                controlPoint2: .init(x: 17, y: 8.5)
            )
            hump.close()
            fill(hump, housing)
        }
    }
}
