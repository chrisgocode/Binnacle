import AVFoundation
import CoreImage
import UIKit

/// Joins pieces of the loop into one video with the date, time and speed printed on it.
enum ClipMaker {
    enum Failure: Error { case nothingRecorded, exportFailed }

    /// Where one piece ended up in the finished clip.
    struct Placement {
        var piece: DashcamPiece
        /// Seconds into the clip.
        var at: Double
        /// Seconds cut off the front of the piece.
        var skipped: Double
        var length: Double
    }

    static func clip(
        from pieces: [DashcamPiece],
        in store: DashcamStore,
        seconds: Double,
        speedUnits: UnitSystem?
    ) async throws -> URL {
        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: 1) else {
            throw Failure.exportFailed
        }
        var sources: [(piece: DashcamPiece, track: AVAssetTrack, asset: AVURLAsset, length: Double)] = []
        for piece in pieces {
            let asset = AVURLAsset(url: store.video(piece))
            // A file cut off by a crash may not open. The rest still make a clip.
            guard let video = try? await asset.loadTracks(withMediaType: .video).first,
                let length = try? await asset.load(.duration).seconds, length > 0
            else { continue }
            sources.append((piece, video, asset, length))
        }
        var excess = max(0, sources.reduce(0) { $0 + $1.length } - seconds)
        var placements: [Placement] = []
        for source in sources {
            let skipped = min(excess, source.length)
            excess -= skipped
            guard source.length - skipped > 0.05 else { continue }
            let at = composition.duration
            let range = CMTimeRange(
                start: .init(seconds: skipped, preferredTimescale: 600),
                end: .init(seconds: source.length, preferredTimescale: 600)
            )
            try track.insertTimeRange(range, of: source.track, at: at)
            placements.append(
                .init(piece: source.piece, at: at.seconds, skipped: skipped, length: source.length - skipped)
            )
        }
        guard !placements.isEmpty else { throw Failure.nothingRecorded }

        let printer = StampPrinter()
        let printed = try await AVMutableVideoComposition.videoComposition(
            with: composition,
            applyingCIFiltersWithHandler: { [placements] request in
                let text = stamp(at: request.compositionTime.seconds, placements: placements, units: speedUnits)
                let picture = request.sourceImage
                request.finish(with: printer.print(text, on: picture), context: nil)
            }
        )
        let file = URL.temporaryDirectory.appending(path: "Dashcam \(UUID().uuidString).mov")
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHEVCHighestQuality)
        else { throw Failure.exportFailed }
        export.videoComposition = printed
        export.outputURL = file
        export.outputFileType = .mov
        await export.export()
        guard export.status == .completed else {
            try? FileManager.default.removeItem(at: file)
            throw export.error ?? Failure.exportFailed
        }
        return file
    }

    /// The words for one moment of the clip. The speed is left out when none was measured around then.
    static func stamp(at time: Double, placements: [Placement], units: UnitSystem?) -> String {
        guard let place = placements.last(where: { $0.at <= time + 0.001 }) ?? placements.first else { return "" }
        let inPiece = place.skipped + time - place.at
        let moment = (place.piece.start + inPiece).formatted(
            .verbatim(
                "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)  \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
                timeZone: .current,
                calendar: .init(identifier: .gregorian)
            )
        )
        guard let units, let speed = place.piece.speeds.last(where: { $0.time <= inPiece + 0.05 }),
            inPiece - speed.time < 3
        else { return moment }
        return "\(moment)   \(units.speedText(speed.value)) \(units.speedUnit)"
    }
}

/// Draws the stamp once a second and lays it over every frame.
private final class StampPrinter: @unchecked Sendable {
    private let lock = NSLock()
    private var last: (text: String, width: CGFloat, image: CIImage)?

    func print(_ text: String, on picture: CIImage) -> CIImage {
        let area = picture.extent
        let label = lock.withLock {
            if let last, last.text == text, last.width == area.width { return last.image }
            let new = Self.draw(text, for: area.size)
            last = (text, area.width, new)
            return new
        }
        let margin = area.width * 0.02
        return
            label
            .transformed(by: .init(translationX: area.minX + margin, y: area.minY + margin))
            .composited(over: picture)
            .cropped(to: area)
    }

    private static func draw(_ text: String, for size: CGSize) -> CIImage {
        let font = UIFont.monospacedDigitSystemFont(ofSize: max(size.width, size.height) * 0.021, weight: .semibold)
        let words = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: UIColor.white])
        let bounds = words.size()
        let padding = font.pointSize * 0.45
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let canvas = CGSize(width: ceil(bounds.width + 2 * padding), height: ceil(bounds.height + padding))
        let image = UIGraphicsImageRenderer(size: canvas, format: format).image { _ in
            UIColor.black.withAlphaComponent(0.55).setFill()
            UIBezierPath(roundedRect: .init(origin: .zero, size: canvas), cornerRadius: padding).fill()
            words.draw(at: .init(x: padding, y: padding / 2))
        }
        return CIImage(image: image) ?? .empty()
    }
}
