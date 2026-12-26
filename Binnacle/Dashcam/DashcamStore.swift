import Foundation

/// One short file of the dashcam's loop, with the speeds driven during it.
struct DashcamPiece: Codable, Equatable {
    struct Speed: Codable, Equatable {
        /// Seconds from the start of the piece.
        var time: Double
        /// Metres per second.
        var value: Double
    }

    var name: String
    var start: Date
    /// Seconds.
    var length = 0.0
    var speeds: [Speed] = []

    var end: Date { start + length }
}

/// The dashcam's files. They stay on this device, out of its backups, until newer ones replace them.
struct DashcamStore {
    static let pieceLength = 30.0

    let folder: URL

    init(folder: URL = .applicationSupportDirectory.appending(path: "Dashcam")) { self.folder = folder }

    func video(_ piece: DashcamPiece) -> URL { folder.appending(path: piece.name + ".mov") }
    private func notes(_ piece: DashcamPiece) -> URL { folder.appending(path: piece.name + ".json") }

    func prepare() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var folder = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }

    /// Oldest first.
    func pieces() -> [DashcamPiece] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return
            files
            .filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(DashcamPiece.self, from: Data(contentsOf: $0)) }
            .filter { FileManager.default.fileExists(atPath: video($0).path) }
            .sorted { $0.start < $1.start }
    }

    func write(_ piece: DashcamPiece) { try? JSONEncoder().encode(piece).write(to: notes(piece), options: .atomic) }

    /// Keeps the newest few. A clip being saved still needs the ones just past the end, so two extra stay.
    func prune(keepingMinutes minutes: Int) {
        let limit = Int((Double(minutes) * 60 / Self.pieceLength).rounded(.up)) + 3
        for piece in pieces().dropLast(limit) { remove(piece) }
    }

    func removeAll() { for piece in pieces() { remove(piece) } }

    private func remove(_ piece: DashcamPiece) {
        try? FileManager.default.removeItem(at: video(piece))
        try? FileManager.default.removeItem(at: notes(piece))
    }

    /// The newest pieces that follow each other without a break, enough for `seconds`.
    static func latest(_ seconds: Double, of pieces: [DashcamPiece]) -> [DashcamPiece] {
        var chosen: [DashcamPiece] = []
        var total = 0.0
        for piece in pieces.reversed() {
            if let next = chosen.first, next.start.timeIntervalSince(piece.end) > 3 { break }
            chosen.insert(piece, at: 0)
            total += piece.length
            if total >= seconds { break }
        }
        return chosen
    }

    var hasRoom: Bool {
        let values = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return (values?.volumeAvailableCapacityForImportantUsage ?? .max) > 1_000_000_000
    }
}
