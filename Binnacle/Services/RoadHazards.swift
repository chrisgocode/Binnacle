import CoreLocation
import MapKit

/// Keeps the signs and hazards for the area around the car, and says when a hazard is worth mentioning.
@MainActor @Observable final class RoadHazards {
    /// Countries where showing camera locations to a driver is against the law. Elsewhere it's the driver's to check.
    nonisolated static let withoutCameras: Set = ["CH", "CY", "DE", "FR", "KW", "LI", "MK", "TR"]

    private(set) var failed = false

    @ObservationIgnored private let settings: Settings
    @ObservationIgnored private var squares: [HazardClient.Square: HazardClient.Finds] = [:] {
        didSet { marksChanged() }
    }
    @ObservationIgnored private var recorded: HazardClient.Finds? { didSet { marksChanged() } }
    /// Goes up whenever `marks` may answer differently.
    @ObservationIgnored private(set) var marksVersion = 0
    /// Whether there is anything to draw, so that OpenStreetMap gets its credit.
    private(set) var hasMarks = false
    @ObservationIgnored private var watch = HazardWatch()
    @ObservationIgnored private var fetch: Task<Void, Never>?
    @ObservationIgnored private var retryAfter = Date.distantPast
    @ObservationIgnored private var retryDelay = 30.0

    /// Whether cameras may be shown here. Nil until the first answer, and false while the country is unknown.
    @ObservationIgnored private var camerasAllowed: Bool?
    @ObservationIgnored private var isCountryKnown = false
    @ObservationIgnored private var countryChecked: (place: CLLocationCoordinate2D, time: Date)?
    @ObservationIgnored private var countryCheck: Task<Void, Never>?
    @ObservationIgnored private let country: (CLLocationCoordinate2D) async -> String?

    init(
        settings: Settings,
        country: @escaping (CLLocationCoordinate2D) async -> String? = RoadHazards.lookUpCountry
    ) {
        self.settings = settings
        self.country = country
    }

    private var enabled: Bool { settings.prefs.roadHazards == true }
    private var wantsCameras: Bool { camerasAllowed == true && settings.prefs.style(of: .camera) != .off }

    func reset() {
        fetch?.cancel()
        fetch = nil
        squares = [:]
        recorded = nil
        watch = .init()
        failed = false
        retryAfter = .distantPast
        retryDelay = 30
    }

    /// Uses recorded finds, for the demo drive.
    func use(recorded finds: HazardClient.Finds) {
        reset()
        recorded = finds
    }

    func update(_ fix: Fix, on line: RouteLine?, along: Double) -> HazardWatch.News {
        guard fix.source == .demo ? recorded != nil : enabled else { return .init() }
        if fix.source != .demo {
            guard fix.accuracy < 60 else { return .init() }
            checkCountry(fix)
            // Asking before the country is known would mean asking twice.
            if camerasAllowed != nil || settings.prefs.style(of: .camera) == .off {
                fetchSquares(at: Self.places(around: fix, on: line, along: along))
            }
        }
        let known = (recorded?.hazards ?? squares.values.flatMap(\.hazards)).filter {
            settings.prefs.style(of: $0.kind.alert) != .off
        }
        return watch.update(
            HazardWatch.ahead(known, of: fix, on: line, along: along),
            speed: fix.speed,
            at: fix.time
        )
    }

    // MARK: Drawing

    /// What the map should draw, from the squares around a place.
    func marks(near place: CLLocationCoordinate2D) -> [RoadMark] {
        guard settings.prefs.mapSigns else { return [] }
        let middle = HazardClient.Square(containing: place)
        let near =
            recorded.map { [$0] }
            ?? squares.filter {
                abs($0.key.row - middle.row) <= 1 && abs($0.key.column - middle.column) <= 1
            }.map(\.value)
        // Off means off for cameras: in some countries even showing them is forbidden.
        let showsCameras = settings.prefs.style(of: .camera) != .off
        return near.flatMap { finds in
            finds.signs + finds.hazards.map(RoadMark.init).filter { showsCameras || $0.kind != .camera }
        }
    }

    /// Also for when a setting changes what `marks` answers.
    func marksChanged() {
        marksVersion += 1
        let has = settings.prefs.mapSigns && (recorded != nil || !squares.isEmpty)
        if has != hasMarks { hasMarks = has }
    }

    // MARK: Fetching

    /// The car, 3 km ahead, and the corners around the car, so that near an edge no neighbour is missing.
    static func places(around fix: Fix, on line: RouteLine?, along: Double) -> [CLLocationCoordinate2D] {
        let ahead =
            line?.coordinate(at: along + 3000)
            ?? Geo.move(fix.coordinate, meters: 3000, bearing: max(0, fix.course))
        let corners = [45.0, 135, 225, 315].map { Geo.move(fix.coordinate, meters: 1500, bearing: $0) }
        return [fix.coordinate, ahead] + corners
    }

    private func fetchSquares(at places: [CLLocationCoordinate2D]) {
        guard fetch == nil, Date.now > retryAfter else { return }
        let needed = places.map(HazardClient.Square.init(containing:))
        guard let square = needed.first(where: { squares[$0] == nil }) else { return }
        let cameras = wantsCameras
        fetch = Task {
            do {
                let found = try await HazardCache.finds(in: square, cameras: cameras)
                guard !Task.isCancelled else { return }
                // Keep the neighbours, and drop whatever is far behind.
                squares = squares.filter {
                    abs($0.key.row - square.row) <= 1 && abs($0.key.column - square.column) <= 1
                }
                squares[square] = found
                failed = false
                retryDelay = 30
                retryAfter = .now.addingTimeInterval(3)
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
                retryAfter = .now.addingTimeInterval(retryDelay)
                retryDelay = min(900, retryDelay * 2)
            }
            fetch = nil
        }
    }

    // MARK: Country

    /// Looks again every couple of kilometres, because borders don't announce themselves.
    private func checkCountry(_ fix: Fix) {
        guard countryCheck == nil, settings.prefs.style(of: .camera) != .off else { return }
        if let countryChecked {
            let moved = MKMapPoint(countryChecked.place).distance(to: MKMapPoint(fix.coordinate))
            guard fix.time.timeIntervalSince(countryChecked.time) > 60, moved > 2000 || !isCountryKnown else {
                return
            }
        }
        countryChecked = (fix.coordinate, fix.time)
        countryCheck = Task {
            let code = await country(fix.coordinate)
            countryCheck = nil
            isCountryKnown = code != nil
            // Without an answer, the last one stands.
            let isAllowed = code.map { !Self.withoutCameras.contains($0) } ?? camerasAllowed ?? false
            if let camerasAllowed, camerasAllowed != isAllowed { reset() }
            camerasAllowed = isAllowed
        }
    }

    /// From Apple, which already gets the position for the map.
    nonisolated static func lookUpCountry(_ place: CLLocationCoordinate2D) async -> String? {
        let location = CLLocation(latitude: place.latitude, longitude: place.longitude)
        return try? await CLGeocoder().reverseGeocodeLocation(location).first?.isoCountryCode
    }
}

/// Keeps replies for two weeks, so a daily commute asks the shared server once.
private enum HazardCache {
    private static let lifetime = 14.0 * 24 * 3600

    static func finds(in square: HazardClient.Square, cameras: Bool) async throws -> HazardClient.Finds {
        let folder = URL.cachesDirectory.appending(path: "Hazards")
        let file = folder.appending(path: "\(square.row)_\(square.column)\(cameras ? "_cameras" : "").json")
        if let saved = await Task.detached(operation: { read(file) }).value { return saved }
        let found = try await HazardClient().finds(in: square, cameras: cameras)
        Task.detached {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? JSONEncoder().encode(found).write(to: file, options: .atomic)
        }
        return found
    }

    private static func read(_ file: URL) -> HazardClient.Finds? {
        guard let changed = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
            Date.now.timeIntervalSince(changed) < lifetime, let data = try? Data(contentsOf: file)
        else { return nil }
        return try? JSONDecoder().decode(HazardClient.Finds.self, from: data)
    }
}
