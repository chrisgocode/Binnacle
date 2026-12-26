import CoreLocation
import Foundation
import MapKit

/// Asks an Overpass server for the signs, lights, cameras, bumps and rail crossings OpenStreetMap has in one square of the map.
///
/// Only the square is sent, never a position or a route.
struct HazardClient {
    static let server = URL(string: "https://overpass-api.de/api/interpreter")!

    struct Refused: Error {
        var status: Int
    }

    /// Everything found in one square.
    struct Finds: Codable {
        var hazards: [Hazard]
        /// Stop signs, yield signs and lights, only to draw.
        var signs: [RoadMark]
    }

    /// A tenth of a degree each way, about 11 km north to south.
    struct Square: Hashable {
        var row: Int
        var column: Int

        init(containing place: CLLocationCoordinate2D) {
            row = Int((place.latitude * 10).rounded(.down))
            column = Int((place.longitude * 10).rounded(.down))
        }

        /// South, west, north, east.
        var bounds: String {
            [row, column, row + 1, column + 1].map { String(format: "%.1f", Double($0) / 10) }.joined(separator: ",")
        }
    }

    func finds(in square: Square, cameras: Bool) async throws -> Finds {
        var request = URLRequest(url: Self.server, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.httpBody = Data("data=\(Self.escaped(Self.query(square, cameras: cameras)))".utf8)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("Binnacle/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Refused(status: status) }
        return try await Task.detached { try Self.read(data) }.value
    }

    private static func escaped(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    }

    static func query(_ square: Square, cameras: Bool) -> String {
        let cameraNodes = """
            node[highway=speed_camera]->.cameras;
            rel[type=enforcement][enforcement~"^(maxspeed|average_speed|traffic_signals)$"]->.checks;
            node(r.checks)->.ends;
            .checks out body;
            (.points;.cameras;.ends;)->.points;
            """
        return """
            [out:json][timeout:50][bbox:\(square.bounds)];
            node[traffic_calming~"^(bump|hump|table|cushion|mini_bumps)$"]->.bumps;
            node[railway=level_crossing]->.crossings;
            (.bumps;.crossings;)->.points;
            \(cameras ? cameraNodes : "")
            .points out body qt;
            way(bn.crossings)[railway];
            out body;
            way(bn.points)[highway~"^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street|service)"];
            out skel geom;
            node[highway~"^(stop|give_way|traffic_signals)$"];
            out body qt;
            """
    }
}

// MARK: - Reading the reply

extension HazardClient {
    private struct Reply: Decodable {
        struct Element: Decodable {
            struct Member: Decodable {
                var type: String
                var ref: Int64
                var role: String
            }
            struct Point: Decodable {
                var lat: Double
                var lon: Double
            }

            var type: String
            var id: Int64
            var lat: Double?
            var lon: Double?
            var tags: [String: String]?
            var nodes: [Int64]?
            var geometry: [Point?]?
            var members: [Member]?
        }

        var elements: [Element]
        /// Set when the server gave up halfway.
        var remark: String?
    }

    struct Incomplete: Error {}

    static func read(_ data: Data) throws -> Finds {
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        if reply.remark?.contains("error") == true { throw Incomplete() }
        let nodes = Dictionary(
            reply.elements.filter { $0.type == "node" }.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let axes = roadAxes(reply.elements)
        let trains = trainNodes(reply.elements)

        var found: [Int64: Hazard] = [:]
        for node in nodes.values {
            guard let lat = node.lat, let lon = node.lon, let tags = node.tags else { continue }
            var hazard = Hazard(id: node.id, kind: .bump, lat: lat, lon: lon, axes: axes[node.id] ?? [])
            if tags["highway"] == "speed_camera" {
                hazard.kind = .speedCamera
                hazard.limit = speed(tags["maxspeed"])
                // The tag may mean the way the lens looks or the way cars go, so it only settles the line.
                if let direction = degrees(tags["direction"]) { hazard.axes = [direction] }
            } else if hazard.axes.isEmpty {
                continue  // on a footpath, or a road cars can't use
            } else if tags["railway"] == "level_crossing" {
                let hasBarrier = tags["crossing:barrier"].map { $0 != "no" } ?? false
                // Trams share whole streets, and a warning at every junction would be noise.
                guard hasBarrier || trains.contains(node.id) else { continue }
                hazard.kind = .crossing
            } else if tags["traffic_calming"] == nil {
                continue
            }
            found[node.id] = hazard
        }
        for relation in reply.elements where relation.type == "relation" {
            for camera in cameras(relation, nodes: nodes, axes: axes) { found[camera.id] = camera }
        }
        return .init(hazards: found.values.sorted { $0.id < $1.id }, signs: signs(Array(nodes.values)))
    }

    private static func signs(_ nodes: [Reply.Element]) -> [RoadMark] {
        let marks = nodes.compactMap { node -> RoadMark? in
            guard let lat = node.lat, let lon = node.lon, let tags = node.tags else { return nil }
            let kind: RoadMark.Kind
            switch tags["highway"] {
            case "stop": kind = .stop
            case "give_way": kind = .yield
            // Warning flashers and lights for buses or fire stations only don't stop anyone else.
            case "traffic_signals" where !otherLights.contains(tags["traffic_signals"] ?? ""): kind = .light
            default: return nil
            }
            return .init(id: node.id, kind: kind, lat: lat, lon: lon)
        }
        return RoadMark.joiningLights(marks.sorted { $0.id < $1.id })
    }

    private static let otherLights: Set = ["blinker", "bus_priority", "emergency"]

    /// An enforcement relation says which way the checked traffic goes, which a lone camera can't.
    private static func cameras(
        _ relation: Reply.Element,
        nodes: [Int64: Reply.Element],
        axes: [Int64: [Double]]
    ) -> [Hazard] {
        let members = relation.members ?? []
        func places(_ role: String) -> [Reply.Element] {
            members.filter { $0.type == "node" && $0.role == role }.compactMap { nodes[$0.ref] }
        }
        func point(_ node: Reply.Element) -> MKMapPoint {
            .init(.init(latitude: node.lat ?? 0, longitude: node.lon ?? 0))
        }
        let kind: Hazard.Kind =
            switch relation.tags?["enforcement"] {
            case "average_speed": .averageSpeedCamera
            case "traffic_signals": .redLightCamera
            default: .speedCamera
            }
        let from = places("from").first.map(point)
        let to = places("to").first.map(point)
        return places("device").map { device in
            let spot = point(device)
            var hazard = Hazard(id: device.id, kind: kind, lat: device.lat ?? 0, lon: device.lon ?? 0)
            hazard.limit = speed(relation.tags?["maxspeed"]) ?? speed(device.tags?["maxspeed"])
            // Points too close together say nothing about direction.
            if let from, let to, from.distance(to: to) > 8 {
                hazard.heading = Geo.bearing(from, to)
            } else if let from, from.distance(to: spot) > 8 {
                hazard.heading = Geo.bearing(from, spot)
            }
            hazard.axes = degrees(device.tags?["direction"]).map { [$0] } ?? axes[device.id] ?? []
            return hazard
        }
    }

    /// The direction of the road at each node on it.
    private static func roadAxes(_ elements: [Reply.Element]) -> [Int64: [Double]] {
        var axes: [Int64: [Double]] = [:]
        for way in elements where way.type == "way" {
            guard let nodes = way.nodes, let shape = way.geometry, nodes.count == shape.count else { continue }
            let points = shape.map { $0.map { MKMapPoint(.init(latitude: $0.lat, longitude: $0.lon)) } }
            for index in nodes.indices {
                let before = index > 0 ? points[index - 1] : points[index]
                let after = index < nodes.count - 1 ? points[index + 1] : points[index]
                if let before, let after, before.x != after.x || before.y != after.y {
                    axes[nodes[index], default: []].append(Geo.bearing(before, after).rounded())
                }
            }
        }
        return axes
    }

    private static func trainNodes(_ elements: [Reply.Element]) -> Set<Int64> {
        let lines = elements.filter {
            $0.type == "way" && ["rail", "narrow_gauge", "preserved"].contains($0.tags?["railway"])
        }
        return Set(lines.flatMap { $0.nodes ?? [] })
    }

    /// "30 mph" or "50", in metres per second.
    static func speed(_ tag: String?) -> Double? {
        guard let tag, let number = tag.split(separator: " ").first.flatMap({ Double($0) }), number > 0 else {
            return nil
        }
        return number * (tag.contains("mph") ? 0.44704 : 1 / 3.6)
    }

    /// "135" or "SE".
    static func degrees(_ tag: String?) -> Double? {
        guard let tag else { return nil }
        if let number = Double(tag) { return Geo.norm(number) }
        let names = [
            "N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW",
        ]
        return names.firstIndex(of: tag.uppercased()).map { Double($0) * 22.5 }
    }
}
