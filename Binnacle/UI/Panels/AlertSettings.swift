import SwiftUI

struct AlertSettings: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        styleRow(.overLimit)
        Divider()
        Toggle(
            isOn: .init(get: { app.settings.prefs.roadHazards == true }, set: { app.setRoadHazards($0) })
        ) {
            note(
                "Road signs and warnings",
                "Stop signs and lights on the map, and warnings about cameras, bumps and rail crossings. From OpenStreetMap, so some are missing. Sends the map square you’re in, about 10 km wide, to a public server, and asks Apple which country you’re in."
            )
        }
        if app.settings.prefs.roadHazards == true {
            Toggle(
                "Show signs on the map",
                isOn: .init(get: { app.settings.prefs.mapSigns }, set: { app.setMapSigns($0) })
            )
            ForEach(AlertKind.onTheMap) { styleRow($0) }
            Text(
                "Camera warnings turn themselves off in countries known to forbid them, such as Germany, France and Switzerland. Rules change, so check them where you drive."
            )
            .font(.footnote)
            .foregroundStyle(Theme.dim)
            if app.hazards.failed {
                Text("The server isn’t answering. It tries again on its own.")
                    .font(.footnote)
                    .foregroundStyle(Theme.alarm)
            }
        }
        Divider()
        note(
            "While Road Vision is on",
            "The camera can be wrong. Always check the light and the road yourself before you move."
        )
        ForEach(AlertKind.fromTheCamera) { styleRow($0) }
    }

    private func note(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail)
                .font(.footnote)
                .foregroundStyle(Theme.dim)
        }
    }

    private func styleRow(_ kind: AlertKind) -> some View {
        HStack {
            Label(kind.title, systemImage: kind.symbol)
                .labelStyle(AlertLabel())
            Spacer(minLength: 12)
            Picker(
                kind.title,
                selection: .init(get: { app.settings.prefs.style(of: kind) }, set: { app.setStyle($0, of: kind) })
            ) {
                ForEach(AlertStyle.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
        }
        .frame(minHeight: 44)
    }
}

/// Keeps titles lined up whatever the width of their symbols.
private struct AlertLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.icon.foregroundStyle(Theme.dim).frame(width: 26)
            configuration.title
        }
    }
}
