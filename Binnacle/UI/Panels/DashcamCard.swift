import SwiftUI

/// The dashcam's switch and choices, below the Road Vision picture.
struct DashcamCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var settings = app.settings
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: .init(get: { settings.prefs.dashcam }, set: { app.dashcam.setOn($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dashcam").font(.headline)
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(app.vision.recordingFailed ? Theme.alarm : Theme.dim)
                }
            }
            if settings.prefs.dashcam {
                Divider()
                HStack {
                    Text("Keep the last")
                    Spacer(minLength: 24)
                    Picker("Keep the last", selection: $settings.prefs.dashcamMinutes) {
                        ForEach([1, 2, 5, 10], id: \.self) { Text("\($0) min").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 330)
                }
                Toggle("Print speed on the video", isOn: $settings.prefs.dashcamShowsSpeed)
                Button(saveTitle) { app.dashcam.save() }
                    .buttonStyle(BigButton())
                    .disabled(app.dashcam.saving == .working)
                if case .failed(let reason) = app.dashcam.saving {
                    Text(reason)
                        .font(.footnote)
                        .foregroundStyle(Theme.alarm)
                }
            }
        }
        .tint(Theme.accent)
        .card()
        .onChange(of: settings.prefs.dashcamMinutes) { app.dashcam.apply() }
    }

    private var status: String {
        if !app.settings.prefs.dashcam {
            return "Keeps the last few minutes of video, so you can save what just happened."
        }
        if app.vision.recordingFailed { return "Can’t record. Check that there’s at least 1 GB of free space." }
        if app.dashcam.recording { return "Recording, without sound. The date and time are printed on saved clips." }
        return "Records while the camera is on, without sound."
    }

    private var saveTitle: String {
        switch app.dashcam.saving {
        case .working: "Saving"
        case .saved: "Saved to Photos"
        case .idle, .failed: "Save the last \(app.settings.prefs.dashcamMinutes) min to Photos"
        }
    }
}
