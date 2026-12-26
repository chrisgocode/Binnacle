@preconcurrency import AVFoundation
import SwiftUI
import Vision

/// Runs the back camera and turns its frames into tracked sightings.
@MainActor @Observable final class RoadVision: NSObject {
    enum State: Equatable {
        case off
        case starting
        case running
        case denied
        case unavailable
    }

    private(set) var state: State = .off
    private(set) var sightings: [Sighting] = []
    private(set) var fps = 0.0
    /// The dashcam should be recording but can't, most likely for lack of space.
    private(set) var recordingFailed = false

    @ObservationIgnored nonisolated(unsafe) let session = AVCaptureSession()
    @ObservationIgnored var onSightings: (([Sighting]) -> Void)?
    @ObservationIgnored private var tracker = SightingTracker()
    @ObservationIgnored private var lastFrame = Date.now
    @ObservationIgnored private var rotation: AVCaptureDevice.RotationCoordinator?

    /// Runs the camera and the dashcam. Detection has its own queue, so a slow look never drops a recorded frame.
    @ObservationIgnored private let queue = DispatchQueue(label: "camera", qos: .userInitiated)
    @ObservationIgnored private let looking = DispatchQueue(label: "vision", qos: .userInitiated)

    // Touched only on `queue`.
    @ObservationIgnored nonisolated(unsafe) private var detector: RoadDetector?
    @ObservationIgnored nonisolated(unsafe) private var isLooking = false
    @ObservationIgnored nonisolated(unsafe) private var recorder: DashcamRecorder?
    @ObservationIgnored nonisolated(unsafe) private var lastRun = 0.0
    @ObservationIgnored nonisolated(unsafe) private var lensFOV = 65.0
    @ObservationIgnored nonisolated(unsafe) private var output: AVCaptureVideoDataOutput?

    /// About ten looks a second keeps the phone cool, and five let it recover.
    private nonisolated static var shortestInterval: Double { ProcessInfo.processInfo.isStrained ? 0.19 : 0.09 }

    var active: Bool { state == .running || state == .starting }

    func start() {
        guard !active else { return }
        state = .starting
        Task {
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                state = .denied
                return
            }
            guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                let input = try? AVCaptureDeviceInput(device: camera)
            else {
                state = .unavailable
                return
            }
            let rotation = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: nil)
            self.rotation = rotation
            let angle = rotation.videoRotationAngleForHorizonLevelCapture
            let fov = Double(camera.activeFormat.videoFieldOfView)

            let started = await withCheckedContinuation { continuation in
                queue.async { [self] in
                    lensFOV = fov
                    continuation.resume(returning: startSession(input: input, angle: angle))
                }
            }
            // It may have been turned off in the meantime.
            if state == .starting { state = started ? .running : .unavailable }
        }
    }

    func stop() {
        state = .off
        sightings = []
        onSightings?([])
        tracker = .init()
        let session = session
        queue.async { [self] in
            session.stopRunning()
            recorder?.finish()
        }
    }

    // MARK: Recording

    /// Records every frame while the camera runs, or stops doing so.
    func record(into store: DashcamStore?, minutes: Int) {
        recordingFailed = false
        queue.async { [self] in
            guard let store else {
                recorder?.finish()
                recorder = nil
                return
            }
            if recorder == nil {
                let new = DashcamRecorder(store: store)
                new.onFailure = { failed in Task { @MainActor in self.recordingFailed = failed } }
                recorder = new
            }
            recorder?.minutes = minutes
        }
    }

    /// The speed to print on the video.
    func noteSpeed(_ speed: Double?) { queue.async { [self] in recorder?.speed = speed } }

    /// Puts everything so far on disk. Recording carries on in a new file.
    func closeRecording() async {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                guard let recorder else { return continuation.resume() }
                recorder.finish { continuation.resume() }
            }
        }
    }

    func afterRecording(_ work: @escaping @Sendable () -> Void) { queue.async(execute: work) }

    /// Returns false when the detector can't load.
    private nonisolated func startSession(input: AVCaptureDeviceInput, angle: CGFloat) -> Bool {
        if detector == nil { detector = try? RoadDetector() }
        session.beginConfiguration()
        session.sessionPreset = .hd1280x720
        if session.inputs.isEmpty, session.canAddInput(input) { session.addInput(input) }
        if session.outputs.isEmpty {
            let frames = AVCaptureVideoDataOutput()
            frames.alwaysDiscardsLateVideoFrames = true
            frames.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
            ]
            frames.setSampleBufferDelegate(self, queue: queue)
            if session.canAddOutput(frames) {
                session.addOutput(frames)
                output = frames
            }
        }
        if let connection = output?.connection(with: .video), connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
        session.commitConfiguration()
        session.startRunning()
        return detector != nil
    }

    private func publish(_ found: [Sighting]) {
        guard state == .running else { return }
        let now = Date.now
        fps += (1 / max(0.01, now.timeIntervalSince(lastFrame)) - fps) * 0.1
        lastFrame = now
        sightings = tracker.update(found)
        onSightings?(sightings)
    }
}

extension RoadVision: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput frame: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        recorder?.append(frame)
        let now = CACurrentMediaTime()
        guard !isLooking, now - lastRun > Self.shortestInterval, let detector,
            let pixels = CMSampleBufferGetImageBuffer(frame)
        else { return }
        lastRun = now
        isLooking = true
        let lensFOV = lensFOV
        nonisolated(unsafe) let picture = pixels
        looking.async { [self] in
            let found = Self.look(at: picture, with: detector, lensFOV: lensFOV)
            queue.async { [self] in isLooking = false }
            Task { @MainActor in publish(found) }
        }
    }

    private nonisolated static func look(
        at pixels: CVPixelBuffer,
        with detector: RoadDetector,
        lensFOV: Double
    ) -> [Sighting] {

        let width = Double(CVPixelBufferGetWidth(pixels))
        let height = Double(CVPixelBufferGetHeight(pixels))
        // The lens FOV is quoted along the long side, whichever way up the phone is.
        let halfLens = lensFOV / 2 * .pi / 180
        let verticalFOV = 2 * atan(tan(halfLens) * height / max(width, height)) * 180 / .pi
        var found = detector.detect(.init(cvPixelBuffer: pixels), verticalFOV: verticalFOV, aspect: width / height)
        for index in found.indices where found[index].kind == .light {
            found[index].colour = LightColour.read(pixels, box: found[index].box)
        }
        return found
    }
}
