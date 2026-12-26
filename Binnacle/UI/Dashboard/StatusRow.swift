import SwiftUI

struct StatusRow: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 14) {
            Label(gps.title, systemImage: gps.symbol).foregroundStyle(
                app.hub.hasSignal || app.demo.running ? Theme.ink : Theme.alarm
            )
            if app.obd.live { Label("Car linked", systemImage: "cable.connector") }
            if app.sender.linked { Label("Sending GPS", systemImage: "dot.radiowaves.left.and.right") }
            Spacer(minLength: 0)
            if app.demo.running {
                Button {
                    app.stopDemo()
                } label: {
                    Text("End demo")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(Theme.accent, in: .capsule)
                        .contentShape(.rect.inset(by: -8))
                }.buttonStyle(PressStyle())
            }
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(Theme.ink)
        .lineLimit(1)
        .labelStyle(TightLabel())
    }

    private var gps: (title: String, symbol: String) {
        if app.demo.running { return ("Demo drive", "play.circle.fill") }
        if !app.hub.hasSignal { return (app.hub.auth == .denied ? "Location off" : "No GPS", "location.slash.fill") }
        return app.hub.source == .phone
            ? ("iPhone GPS", "iphone.radiowaves.left.and.right") : ("GPS", "location.fill")
    }
}

struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon
            configuration.title
        }
    }
}
