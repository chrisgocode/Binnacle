import SwiftUI

/// The bar along the bottom of the iPad.
struct Dock: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 8) {
            Text(app.now, style: .time)
                .font(.system(size: 19, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .frame(width: 104, alignment: .leading)
            Spacer(minLength: 0)
            ForEach(PanelTab.allCases) { TabButton(tab: $0).frame(maxWidth: 124) }
            Spacer(minLength: 0)
            Button {
                app.panel = .weather
            } label: {
                HStack(spacing: 6) {
                    if let forecast = app.weather.forecast {
                        Image(systemName: Forecast.symbol(forecast.code, day: forecast.isDay))
                        Text(app.units.temperature(forecast.temp))
                    }
                }
                .font(.system(size: 19, weight: .semibold))
                .frame(width: 104, height: 52, alignment: .trailing)
                .contentShape(.rect)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Weather")
        }
        .padding(.horizontal, 22)
        .frame(height: 76)
    }
}

struct TabButton: View {
    @Environment(AppModel.self) private var app
    var tab: PanelTab

    var body: some View {
        let isOn = app.panel.tab == tab
        Button {
            app.open(tab)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 22, weight: .medium))
                    .frame(height: 26)
                Text(tab.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(isOn ? Theme.accent : Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(isOn ? Theme.panel : .clear, in: .rect(cornerRadius: 16, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Switches between the pages about the car.
struct CarSections: View {
    /// With the space above it.
    static let height: CGFloat = 66

    @Environment(AppModel.self) private var app
    @Namespace private var marker

    var body: some View {
        HStack(spacing: 4) {
            ForEach(PanelTab.car.panels) { panel in
                let isOn = app.panel == panel
                Button {
                    app.panel = panel
                } label: {
                    Text(panel == .car ? "Overview" : panel.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(isOn ? Theme.ink : Theme.dim)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if isOn {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Theme.panel)
                                    .matchedGeometryEffect(id: "marker", in: marker)
                            }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(PressStyle())
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Theme.raised, in: .rect(cornerRadius: 16, style: .continuous))
        .animation(.snappy(duration: 0.22), value: app.panel)
        .frame(maxWidth: 940)
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .frame(maxWidth: .infinity)
    }
}
