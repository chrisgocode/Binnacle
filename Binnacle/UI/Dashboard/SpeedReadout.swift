import SwiftUI

struct SpeedReadout: View {
    @Environment(AppModel.self) private var app
    var size: CGFloat = 104

    var body: some View {
        VStack(spacing: 0) {
            Text(app.units.speedText(app.hub.speed))
                .font(.dial(size))
                .foregroundStyle(app.overLimit ? Theme.alarm : Theme.ink)
                .contentTransition(.numericText(value: app.hub.speed))
                .animation(.snappy(duration: 0.18), value: app.units.speedText(app.hub.speed))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                // Rolling digits are blurred as they move, which is slow unless the GPU does it. The padding leaves
                // room for the blur.
                .padding(8)
                .drawingGroup()
                .padding(-8)
            Text(app.units.speedUnit)
                .font(.system(size: max(13, size * 0.17), weight: .medium))
                .foregroundStyle(Theme.dim)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Speed")
        .accessibilityValue("\(app.units.speedText(app.hub.speed)) \(app.units.speedUnit)")
    }
}
