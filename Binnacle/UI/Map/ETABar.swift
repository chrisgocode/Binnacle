import SwiftUI

struct ETABar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Fmt.clock(app.nav.eta))
                    .font(.system(size: 21, weight: .semibold))
                    .monospacedDigit()
                Text("Arrival")
                    .font(.footnote)
                    .foregroundStyle(Theme.dim)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(Fmt.duration(app.nav.remainingTime))
                    .font(.system(size: 21, weight: .semibold))
                    .monospacedDigit()
                Text(app.units.distanceText(app.nav.remaining))
                    .font(.footnote)
                    .foregroundStyle(Theme.dim)
            }
            Button {
                app.endRoute()
            } label: {
                Text("End")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 70, height: 48)
                    .background(
                        Color(red: 0.78, green: 0.06, blue: 0.18),
                        in: .rect(cornerRadius: 15, style: .continuous)
                    )
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("End navigation")
        }
        .lineLimit(1)
        .fixedSize()
        .foregroundStyle(Theme.ink)
        .padding(.leading, 18)
        .padding(9)
        .floating(22)
    }
}
