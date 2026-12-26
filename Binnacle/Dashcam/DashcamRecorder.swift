import AVFoundation

/// Writes camera frames into a loop of short files. Everything here runs on the camera's queue.
final class DashcamRecorder: @unchecked Sendable {
    private let store: DashcamStore
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var piece: DashcamPiece?
    private var startedAt = CMTime.zero
    private var lastFrameAt = CMTime.zero
    private var lastNoteAt = -Double.infinity

    var minutes = 2
    /// Metres per second, or nil when unknown.
    var speed: Double?
    /// Told whenever recording stops or starts being possible.
    var onFailure: (@Sendable (Bool) -> Void)?
    private var hasFailed = false {
        didSet { if hasFailed != oldValue { onFailure?(hasFailed) } }
    }
    private var retryAt = CMTime.zero

    init(store: DashcamStore) { self.store = store }

    func append(_ frame: CMSampleBuffer) {
        let time = CMSampleBufferGetPresentationTimeStamp(frame)
        if writer != nil {
            let age = (time - startedAt).seconds
            let gap = (time - lastFrameAt).seconds
            // A call or another app can take the camera away for a while.
            if age >= DashcamStore.pieceLength || gap > 1 || gap < 0 { finish() }
        }
        if writer == nil, !hasFailed || time > retryAt { begin(with: frame, at: time) }
        guard let writer, let input, writer.status == .writing else {
            if writer?.status == .failed { finish() }
            return
        }
        if input.isReadyForMoreMediaData { input.append(frame) }
        lastFrameAt = time
        note(at: (time - startedAt).seconds)
    }

    /// Closes the current file and hands it over once it's safely on disk.
    func finish(_ done: (@Sendable () -> Void)? = nil) {
        guard let writer, let input, var piece else {
            done?()
            return
        }
        self.writer = nil
        self.input = nil
        self.piece = nil
        piece.length = max(0, (lastFrameAt - startedAt).seconds)
        store.write(piece)
        guard writer.status == .writing else {
            done?()
            return
        }
        input.markAsFinished()
        writer.finishWriting { done?() }
    }

    private func begin(with frame: CMSampleBuffer, at time: CMTime) {
        hasFailed = true
        retryAt = time + CMTime(seconds: 10, preferredTimescale: 600)
        guard let format = CMSampleBufferGetFormatDescription(frame), (try? store.prepare()) != nil, store.hasRoom
        else {
            return
        }
        store.prune(keepingMinutes: minutes)
        let size = CMVideoFormatDescriptionGetDimensions(format)
        let piece = DashcamPiece(name: UUID().uuidString, start: .now)
        guard let writer = try? AVAssetWriter(outputURL: store.video(piece), fileType: .mov) else { return }
        // Keeps the file playable up to the last two seconds if the phone dies.
        writer.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.hevc,
                AVVideoWidthKey: Int(size.width),
                AVVideoHeightKey: Int(size.height),
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 5_000_000],
            ],
            sourceFormatHint: format
        )
        input.expectsMediaDataInRealTime = true
        guard writer.canAdd(input) else { return }
        writer.add(input)
        guard writer.startWriting() else { return }
        writer.startSession(atSourceTime: time)
        store.write(piece)
        self.writer = writer
        self.input = input
        self.piece = piece
        startedAt = time
        lastFrameAt = time
        lastNoteAt = -.infinity
        hasFailed = false
    }

    /// Once a second, so even a file cut short by a crash knows how fast the car was going.
    private func note(at time: Double) {
        guard time - lastNoteAt >= 1 else { return }
        lastNoteAt = time
        if let speed { piece?.speeds.append(.init(time: time, value: speed)) }
        piece?.length = time
        if let piece { store.write(piece) }
    }
}
