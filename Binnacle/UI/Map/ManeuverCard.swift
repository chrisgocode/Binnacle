import SwiftUI

/// The next turn: how far, which way, which lanes, and what comes right after.
struct ManeuverCard: View {
    @Environment(AppModel.self) private var app
    var small = false

    var body: some View {
        if let next = app.nav.next {
            let lanes = app.lanes
            VStack(spacing: 0) {
                HStack(spacing: small ? 12 : 16) {
                    Image(systemName: next.kind.symbol)
                        .font(.system(size: small ? 24 : 38, weight: .bold))
                        .frame(width: small ? 32 : 50)
                    if app.nav.rerouting {
                        Text("Finding a new route").font(.headline)
                    } else {
                        instruction(next)
                    }
                    Spacer(minLength: 0)
                }
                .padding(small ? 12 : 18)
                if let lanes, !app.nav.rerouting {
                    LaneRow(lanes: lanes, small: small)
                }
                if !small, let following = app.nav.following, let gap = app.nav.gapAfterNext, gap < 400 {
                    thenRow(following)
                }
            }
            .foregroundStyle(.white)
            .clipShape(outline)
            .background(
                Theme.sign.shadow(.drop(color: .black.opacity(small ? 0 : 0.22), radius: 12, y: 4)),
                in: outline
            )
            .animation(.snappy(duration: 0.28), value: lanes)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken(next, lanes: lanes))
        }
    }

    private var outline: some Shape { .rect(cornerRadius: small ? 16 : 22, style: .continuous) }

    private func instruction(_ next: Maneuver) -> some View {
        let distance = app.units.distance(app.nav.toNext)
        return VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(distance.value).font(.dial(small ? 20 : 32, .semibold))
                Text(distance.unit).font(.system(size: small ? 14 : 18, weight: .semibold))
            }
            Text(next.kind == .arrive ? app.nav.destination?.name ?? "Destination" : next.road)
                .font(small ? .subheadline : .title3.weight(.medium))
                .lineLimit(small ? 1 : 2)
                .minimumScaleFactor(0.8)
                .opacity(0.9)
        }
    }

    private func thenRow(_ following: Maneuver) -> some View {
        HStack(spacing: 8) {
            Text("Then")
            Image(systemName: following.kind.symbol).fontWeight(.bold)
            Text(following.kind == .arrive ? "Arrive" : following.road).lineLimit(1)
            Spacer(minLength: 0)
        }
        .font(.subheadline)
        .padding(.horizontal, 20)
        .frame(height: 40)
        .background(.white.opacity(0.10))
    }

    private func spoken(_ next: Maneuver, lanes: [Lane]?) -> String {
        let advice = lanes.flatMap(RoadGuide.advice).map { " \($0)" } ?? ""
        return "In \(app.units.spokenDistance(app.nav.toNext)), \(next.text).\(advice)"
    }
}
