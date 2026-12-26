import SwiftUI

/// Route choices for a destination, and the button to go.
struct RoutePreview: View {
    @Environment(AppModel.self) private var app
    @State private var sent = false
    @State private var askingAboutRoadData = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            VStack(spacing: 6) {
                ForEach(Array(app.nav.routes.enumerated()), id: \.element.id) { index, route in
                    choice(route, selected: index == app.nav.selected) { app.nav.select(index) }
                }
            }
            Button("Start", action: start).buttonStyle(BigButton())
            if app.sender.linked, let destination = app.nav.destination {
                Button(sent ? "Sent to dashboard" : "Send to dashboard") {
                    app.sender.send(.destination(destination.saved))
                    sent = true
                }
                .buttonStyle(BigButton(filled: false))
                .disabled(sent)
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(16)
        .floating(24)
        .alert("Show limits, lanes, signs and road alerts?", isPresented: $askingAboutRoadData) {
            Button("Turn on") { start(withRoadData: true) }
            Button("Not now", role: .cancel) { start(withRoadData: false) }
        } message: {
            Text(
                "Sends the shape of your route to a public OpenStreetMap server, without its first and last 100 meters. Another one gets the map area you’re in, to show stop signs and lights and warn you about cameras, speed bumps and rail crossings. You can change both in Settings."
            )
        }
    }

    /// Asks once, before the first route, because it shares the route with a server that isn't Apple's.
    private func start() {
        if app.settings.prefs.roadData == nil { askingAboutRoadData = true } else { app.startRoute() }
    }

    private func start(withRoadData on: Bool) {
        app.setRoadData(on)
        app.setRoadHazards(on)
        app.startRoute()
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(app.nav.destination?.name ?? "")
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
                Text(app.nav.destination?.subtitle ?? "")
                    .font(.footnote)
                    .foregroundStyle(Theme.dim)
                    .lineLimit(1)
            }
            Spacer()
            Menu {
                Button("Save as Home", systemImage: "house") { app.settings.prefs.home = app.nav.destination?.saved }
                Button("Save as Work", systemImage: "briefcase") {
                    app.settings.prefs.work = app.nav.destination?.saved
                }
            } label: {
                Image(systemName: "bookmark").frame(width: 40, height: 40)
            }
            .accessibilityLabel("Save place")
            Button {
                app.endRoute()
            } label: {
                Image(systemName: "xmark").frame(width: 40, height: 40)
            }
            .accessibilityLabel("Cancel")
        }
    }

    private func choice(_ route: PlannedRoute, selected: Bool, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(Fmt.duration(route.duration)).font(.headline)
                    Text("via \(route.name)" + (route.hasTolls ? ", tolls" : ""))
                        .font(.footnote)
                        .foregroundStyle(Theme.dim)
                        .lineLimit(1)
                }
                Spacer()
                Text(app.units.distanceText(route.length))
                    .font(.subheadline)
                    .monospacedDigit()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Theme.accent : Theme.line)
                    .font(.title3)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 56)
            .background(selected ? Theme.raised : .clear, in: .rect(cornerRadius: 14, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
