import SwiftUI

/// A warning under the next turn: what it is, how far, and a camera's limit.
struct AlertCard: View {
    @Environment(AppModel.self) private var app
    var card: AlertCenter.Card
    var small = false

    var body: some View {
        HStack(spacing: small ? 10 : 14) {
            Image(systemName: card.kind.symbol)
                .font(.system(size: small ? 18 : 24, weight: .semibold))
                .foregroundStyle(card.isUrgent ? .white : tint)
                .frame(width: small ? 28 : 38)
            VStack(alignment: .leading, spacing: 1) {
                Text(card.title)
                    .font(small ? .subheadline.weight(.semibold) : .headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let distance = card.distance {
                    Text(app.units.distanceText(distance))
                        .font(.dial(small ? 14 : 17, .semibold))
                        .opacity(0.75)
                }
            }
            Spacer(minLength: 0)
            if let limit = card.limit { LimitPlate(limit: limit, units: app.units, size: small ? 36 : 44) }
        }
        .foregroundStyle(card.isUrgent ? .white : Theme.ink)
        .padding(.horizontal, small ? 12 : 18)
        .padding(.vertical, small ? 8 : 12)
        .background(
            (card.isUrgent ? Theme.alarmFill : Theme.panel).shadow(
                .drop(color: .black.opacity(0.16), radius: 12, y: 4)
            ),
            in: .rect(cornerRadius: small ? 16 : 20, style: .continuous)
        )
        .transition(.move(edge: .top).combined(with: .opacity))
        .accessibilityElement(children: .combine)
    }

    private var tint: Color {
        switch card.kind {
        case .greenLight, .trafficMoving: Theme.good
        case .overLimit, .tooClose: Theme.alarm
        case .camera, .crossing, .bump: Theme.accent
        }
    }
}

/// Saves the last few minutes of road video in one tap.
struct SaveClipButton: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let saving = app.dashcam.saving
        RoundButton(symbol: symbol(saving), label: label(saving), on: saving == .working) { app.dashcam.save() }
    }

    private func symbol(_ saving: Dashcam.Saving) -> String {
        switch saving {
        case .idle: "record.circle"
        case .working: "ellipsis"
        case .saved: "checkmark"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    private func label(_ saving: Dashcam.Saving) -> String {
        switch saving {
        case .idle: "Save dashcam clip"
        case .working: "Saving dashcam clip"
        case .saved: "Saved to Photos"
        case .failed(let reason): "Saving failed. \(reason)"
        }
    }
}
