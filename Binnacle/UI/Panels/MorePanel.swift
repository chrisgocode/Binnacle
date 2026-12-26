import SwiftUI

struct MorePanel: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        PanelScroll {
            PanelHeader(title: "More")
            LazyVGrid(columns: Array(repeating: .init(spacing: 12), count: 2), spacing: 12) {
                ForEach(PanelTab.more.panels.filter { $0 != .more }) { panel in
                    Button {
                        app.panel = panel
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Image(systemName: panel.symbol)
                                .font(.system(size: 26, weight: .medium))
                                .foregroundStyle(Theme.accent)
                                .frame(height: 30)
                                .padding(.bottom, 16)
                            Text(panel.title)
                                .font(.headline)
                                .foregroundStyle(Theme.ink)
                            Text(detail(of: panel))
                                .font(.subheadline)
                                .foregroundStyle(Theme.dim)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                    }.buttonStyle(PressStyle())
                }
            }
        }
    }

    private func detail(of panel: Panel) -> String {
        switch panel {
        case .web: app.locked ? "Music sites only" : "Browser"
        case .vision: app.vision.active ? "Camera on" : "Camera off"
        case .weather:
            app.weather.forecast.map { "\(app.units.temperature($0.temp)), \(Forecast.words($0.code))" } ?? "Forecast"
        default: "Link, alerts, display"
        }
    }
}
