import Photos
import SwiftUI

/// Keeps the last few minutes of road video and saves them to Photos when asked.
@MainActor @Observable final class Dashcam {
    enum Saving: Equatable {
        case idle
        case working
        case saved
        case failed(String)
    }

    private(set) var saving: Saving = .idle

    @ObservationIgnored private let settings: Settings
    @ObservationIgnored private let vision: RoadVision
    @ObservationIgnored private let store: DashcamStore

    init(settings: Settings, vision: RoadVision, store: DashcamStore = .init()) {
        self.settings = settings
        self.vision = vision
        self.store = store
        apply()
    }

    var recording: Bool { settings.prefs.dashcam && vision.state == .running }

    /// Call after changing a dashcam setting. A file already being written isn't affected.
    func apply() { vision.record(into: settings.prefs.dashcam ? store : nil, minutes: settings.prefs.dashcamMinutes) }

    func setOn(_ isOn: Bool) {
        settings.prefs.dashcam = isOn
        apply()
        // Turning it off means not wanting the videos around, either.
        if !isOn { vision.afterRecording { [store] in store.removeAll() } }
    }

    func save() {
        guard saving != .working else { return }
        saving = .working
        Task {
            do {
                guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else {
                    saving = .failed("Allow Binnacle to add to Photos in Settings, then save again.")
                    return
                }
                await vision.closeRecording()
                let file = try await makeClip()
                defer { try? FileManager.default.removeItem(at: file) }
                try await Self.addToPhotos(file)
                saving = .saved
                try? await Task.sleep(for: .seconds(4))
                if saving == .saved { saving = .idle }
            } catch ClipMaker.Failure.nothingRecorded {
                saving = .failed("There’s nothing recorded yet.")
            } catch {
                saving = .failed("The clip couldn’t be saved. \(error.localizedDescription)")
            }
        }
    }

    private func makeClip() async throws -> URL {
        let seconds = Double(settings.prefs.dashcamMinutes) * 60
        return try await ClipMaker.clip(
            from: DashcamStore.latest(seconds, of: store.pieces()),
            in: store,
            seconds: seconds,
            speedUnits: settings.prefs.dashcamShowsSpeed ? settings.prefs.units : nil
        )
    }

    nonisolated private static func addToPhotos(_ file: URL) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: file)
        }
    }
}
