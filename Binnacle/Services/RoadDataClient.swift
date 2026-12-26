import CoreLocation
import Foundation
import MapKit

/// Asks a Valhalla routing server what OpenStreetMap knows about a road we're already driving.
///
/// Apple plans the route but doesn't share limits or lanes. Valhalla's map matching takes the shape of that route,
/// finds the same streets in OpenStreetMap, and returns their posted limits and turn lanes.
struct RoadDataClient {
    static let publicServer = "https://valhalla1.openstreetmap.de"

    enum Failure: Error {
        case badServer
        case refused(Int)
        case noMatch
    }

    var server: String

    /// Fetches limits and lanes for part of a route.
    func guide(for line: RouteLine, range: ClosedRange<Double>) async throws -> RoadGuide {
        let shape = line.slice(range.lowerBound, range.upperBound).map(\.coordinate)
        let limits = try await post("trace_attributes", AttributesRequest(shape: shape))
        // The public server asks for no more than one request a second.
        try await Task.sleep(for: .seconds(1.1))
        let lanes = try await post("trace_route", LanesRequest(shape: shape))
        return try Self.guide(limits: limits, lanes: lanes, line: line, range: range)
    }

    /// The limit on the road a short trail of positions was driven on.
    func limit(alongTrail trail: [CLLocationCoordinate2D]) async throws -> Double? {
        let data = try await post("trace_attributes", AttributesRequest(shape: trail))
        return try JSONDecoder().decode(AttributesReply.self, from: data).edges.last?.metresPerSecond
    }

    private func post(_ path: String, _ body: some Encodable) async throws -> Data {
        guard let base = URL(string: server), base.scheme == "https", base.host() != nil else {
            throw Failure.badServer
        }
        var request = URLRequest(url: base.appending(path: path), timeoutInterval: 25)
        request.httpMethod = "POST"
        request.httpBody = try JSONEncoder().encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Binnacle/1.0", forHTTPHeaderField: "User-Agent")
        request.setValue("binnacle-ios", forHTTPHeaderField: "X-Client-Id")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Failure.refused(status) }
        return data
    }
}

// MARK: - Turning replies into a guide

extension RoadDataClient {
    static func guide(limits: Data, lanes: Data, line: RouteLine, range: ClosedRange<Double>) throws -> RoadGuide {
        let attributes = try JSONDecoder().decode(AttributesReply.self, from: limits)
        let matched = try JSONDecoder().decode(LanesReply.self, from: lanes)
        guard !attributes.edges.isEmpty else { throw Failure.noMatch }
        return guide(limits: attributes, lanes: matched, line: line, start: range.lowerBound)
    }

    static func guide(limits: AttributesReply, lanes: LanesReply, line: RouteLine, start: Double) -> RoadGuide {
        .init(
            limits: limitSpans(limits, line: line, start: start),
            laneSets: laneSets(lanes, line: line, start: start)
        )
    }

    private static func limitSpans(_ reply: AttributesReply, line: RouteLine, start: Double) -> [RoadGuide.LimitSpan] {
        let shape = Polyline6.decode(reply.shape ?? "")
        var spans: [RoadGuide.LimitSpan] = []
        var expected = start
        for edge in reply.edges {
            let metres = (edge.length ?? 0) * 1000
            defer { expected += metres }
            guard let limit = edge.metresPerSecond, let first = edge.beginShapeIndex, let last = edge.endShapeIndex,
                shape.indices.contains(first), shape.indices.contains(last),
                let from = place(shape[first], on: line, near: expected),
                let to = place(shape[last], on: line, near: expected + metres), to > from
            else { continue }
            expected = from
            if let previous = spans.last, previous.limit == limit, from - previous.range.upperBound < 5 {
                spans[spans.count - 1].range = previous.range.lowerBound..<max(previous.range.upperBound, to)
            } else {
                spans.append(.init(range: from..<to, limit: limit))
            }
        }
        return spans
    }

    private static func laneSets(_ reply: LanesReply, line: RouteLine, start: Double) -> [RoadGuide.LaneSet] {
        var sets: [RoadGuide.LaneSet] = []
        var expected = start
        for step in reply.matchings.flatMap(\.legs).flatMap(\.steps) {
            defer { expected += step.distance }
            var hint = expected
            for intersection in step.intersections {
                guard let lanes = intersection.lanes, intersection.location.count == 2 else { continue }
                let spot = CLLocationCoordinate2D(
                    latitude: intersection.location[1],
                    longitude: intersection.location[0]
                )
                guard let along = place(spot, on: line, near: hint, reach: step.distance + 200) else { continue }
                hint = along
                sets.append(.init(along: along, lanes: lanes.map(\.lane)))
            }
        }
        return sets
    }

    /// Metres along the route for a point on the matched road, or nil when the match strayed onto another street.
    private static func place(
        _ point: CLLocationCoordinate2D,
        on line: RouteLine,
        near expected: Double,
        reach: Double = 200
    ) -> Double? {
        guard let spot = line.project(point, within: (expected - 200)...(expected + reach)), spot.lateral < 30 else {
            return nil
        }
        return spot.along
    }
}

// MARK: - Valhalla's request and reply formats

extension RoadDataClient {
    private struct AttributesRequest: Encodable {
        struct Filters: Encodable {
            var action = "include"
            var attributes = [
                "edge.speed_limit", "edge.length", "edge.begin_shape_index", "edge.end_shape_index", "shape",
            ]
        }
        var encodedPolyline: String
        var costing = "auto"
        var shapeMatch = "map_snap"
        var filters = Filters()

        enum CodingKeys: String, CodingKey {
            case encodedPolyline = "encoded_polyline"
            case costing
            case shapeMatch = "shape_match"
            case filters
        }

        init(shape: [CLLocationCoordinate2D]) { encodedPolyline = Polyline6.encode(shape) }
    }

    private struct LanesRequest: Encodable {
        var encodedPolyline: String
        var costing = "auto"
        var shapeMatch = "map_snap"
        var format = "osrm"
        var turnLanes = true

        enum CodingKeys: String, CodingKey {
            case encodedPolyline = "encoded_polyline"
            case costing
            case shapeMatch = "shape_match"
            case format
            case turnLanes = "turn_lanes"
        }

        init(shape: [CLLocationCoordinate2D]) { encodedPolyline = Polyline6.encode(shape) }
    }

    struct AttributesReply: Decodable {
        struct Edge: Decodable {
            enum CodingKeys: String, CodingKey {
                case speedLimit = "speed_limit"
                case length
                case beginShapeIndex = "begin_shape_index"
                case endShapeIndex = "end_shape_index"
            }

            /// Kilometres per hour. Missing where nobody has mapped it, or where there is no limit.
            var speedLimit: Double?
            /// Kilometres.
            var length: Double?
            var beginShapeIndex: Int?
            var endShapeIndex: Int?

            init(from decoder: Decoder) throws {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                // The limit can be the word "unlimited", which isn’t a number.
                speedLimit = try? values.decode(Double.self, forKey: .speedLimit)
                length = try? values.decode(Double.self, forKey: .length)
                beginShapeIndex = try? values.decode(Int.self, forKey: .beginShapeIndex)
                endShapeIndex = try? values.decode(Int.self, forKey: .endShapeIndex)
            }

            var metresPerSecond: Double? { speedLimit.flatMap { 5...160 ~= $0 ? $0 / 3.6 : nil } }
        }
        var edges: [Edge]
        var shape: String?
    }

    struct LanesReply: Decodable {
        struct Matching: Decodable { var legs: [Leg] }
        struct Leg: Decodable { var steps: [Step] }
        struct Step: Decodable {
            var distance: Double
            var intersections: [Intersection]
        }
        struct Intersection: Decodable {
            /// Longitude, then latitude.
            var location: [Double]
            var lanes: [MarkedLane]?
        }
        struct MarkedLane: Decodable {
            var indications: [String]
            var valid: Bool
            /// The way this route goes, when the lane allows several.
            var validIndication: String?

            enum CodingKeys: String, CodingKey {
                case indications
                case valid
                case validIndication = "valid_indication"
            }

            var lane: Lane {
                let directions = indications.compactMap(Lane.Direction.init)
                let follow =
                    valid ? validIndication.flatMap(Lane.Direction.init) ?? directions.first ?? .straight : nil
                return .init(directions: directions.isEmpty ? [.straight] : directions, follow: follow)
            }
        }
        var matchings: [Matching]
    }
}

/// Google's encoded polyline format at six decimal places, which Valhalla uses.
enum Polyline6 {
    static func encode(_ points: [CLLocationCoordinate2D]) -> String {
        var out = ""
        var last = (lat: 0, lon: 0)
        for point in points {
            let lat = Int((point.latitude * 1e6).rounded())
            let lon = Int((point.longitude * 1e6).rounded())
            for delta in [lat - last.lat, lon - last.lon] {
                var value = delta < 0 ? ~(delta << 1) : delta << 1
                while value >= 0x20 {
                    out.unicodeScalars.append(UnicodeScalar(UInt8((value & 0x1F) | 0x20) + 63))
                    value >>= 5
                }
                out.unicodeScalars.append(UnicodeScalar(UInt8(value) + 63))
            }
            last = (lat, lon)
        }
        return out
    }

    static func decode(_ text: String) -> [CLLocationCoordinate2D] {
        var points: [CLLocationCoordinate2D] = []
        var totals = [0, 0]
        var axis = 0
        var value = 0
        var shift = 0
        for byte in text.utf8 {
            let chunk = Int(byte) - 63
            guard chunk >= 0, shift < 60 else { return points }
            value |= (chunk & 0x1F) << shift
            shift += 5
            if chunk & 0x20 != 0 { continue }
            totals[axis] += value & 1 == 1 ? ~(value >> 1) : value >> 1
            value = 0
            shift = 0
            axis = 1 - axis
            if axis == 0 { points.append(.init(latitude: Double(totals[0]) / 1e6, longitude: Double(totals[1]) / 1e6)) }
        }
        return points
    }
}
