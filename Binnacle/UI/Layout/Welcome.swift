import SwiftUI

struct Welcome: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var settings = app.settings
        ScrollView {
            VStack(spacing: 22) {
                CarStage(
                    style: settings.prefs.body,
                    paint: settings.prefs.paint,
                    night: app.night
                )
                .containerRelativeFrame(.vertical) { height, _ in height * 0.36 }
                .frame(maxWidth: 700)
                VStack(spacing: 8) {
                    Text("Set up your car").font(.system(size: 34, weight: .semibold))
                    Text("Pick the shape and color closest to yours. You can change it any time.")
                        .foregroundStyle(Theme.dim)
                        .multilineTextAlignment(.center)
                }
                CarPicker().frame(maxWidth: 560)
                Text("Set your route before you drive, and keep your eyes on the road. \(Navigator.riskNotice)")
                    .font(.footnote)
                    .foregroundStyle(Theme.dim)
                    .multilineTextAlignment(.center)
                VStack(spacing: 10) {
                    Button("Continue") {
                        settings.prefs.onboarded = true
                        app.activate()
                    }.buttonStyle(BigButton())
                    Button("Watch a demo drive first") { app.startDemo() }.buttonStyle(BigButton(filled: false))
                }.frame(maxWidth: 420)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }.scrollBounceBehavior(.basedOnSize)
    }
}
