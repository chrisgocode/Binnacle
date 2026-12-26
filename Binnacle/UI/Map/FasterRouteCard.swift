import SwiftUI

/// Offers a quicker way. It goes away by itself once the turn for it has passed.
struct FasterRouteCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if app.nav.active, let faster = app.nav.fasterRoute {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Saves \(Fmt.duration(faster.saving))").font(.headline)
                    Text("via \(faster.route.name)" + (faster.addsTolls ? ", tolls" : ""))
                        .font(.footnote)
                        .foregroundStyle(Theme.dim)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Faster route")
                Spacer(minLength: 0)
                Button {
                    app.nav.declineFasterRoute()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 48, height: 48)
                        .contentShape(.rect)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Keep my route")
                Button {
                    app.nav.takeFasterRoute()
                } label: {
                    Text("Switch")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 84, height: 48)
                        .background(Theme.accent, in: .rect(cornerRadius: 15, style: .continuous))
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Switch to the faster route")
            }
            .foregroundStyle(Theme.ink)
            .padding(.leading, 18)
            .padding(9)
            .floating(20)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}
