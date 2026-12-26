import SwiftUI

struct WeatherPanel: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let units = app.units
        PanelScroll {
            PanelHeader(title: app.weather.place.isEmpty ? "Weather" : app.weather.place) {
                if let fix = app.hub.fix {
                    Button("Refresh") { app.weather.refresh(at: fix.coordinate, force: true) }
                        .font(.headline)
                        .frame(minHeight: 44)
                }
            }
            if let forecast = app.weather.forecast {
                HStack(spacing: 20) {
                    Image(systemName: Forecast.symbol(forecast.code, day: forecast.isDay))
                        .font(.system(size: 60))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 90)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(units.temperature(forecast.temp)).font(.dial(62))
                        Text(Forecast.words(forecast.code))
                            .font(.title3)
                            .foregroundStyle(Theme.dim)
                    }
                    Spacer(minLength: 0)
                }.card()
                HStack {
                    Stat(label: "Feels like", value: units.temperature(forecast.feels))
                    Stat(label: "Wind", value: units.speedText(forecast.wind), unit: units.speedUnit)
                    Stat(label: "Humidity", value: "\(forecast.humidity)", unit: "%")
                }.card()
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(forecast.hours) { hour in
                            VStack(spacing: 9) {
                                Text(hour.time.formatted(.dateTime.hour()))
                                    .font(.footnote)
                                    .foregroundStyle(Theme.dim)
                                Image(systemName: Forecast.symbol(hour.code, day: hour.day))
                                    .font(.title3)
                                    .frame(height: 26)
                                Text(units.temperature(hour.temp))
                                    .font(.headline)
                                    .monospacedDigit()
                                Text(hour.rain > 9 ? "\(hour.rain)%" : " ")
                                    .font(.caption)
                                    .foregroundStyle(Theme.dim)
                            }.frame(width: 62)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .card(14)
                let coldest = forecast.days.map(\.low).min() ?? 0
                let warmest = forecast.days.map(\.high).max() ?? 1
                VStack(spacing: 0) {
                    ForEach(forecast.days) { day in
                        HStack(spacing: 12) {
                            Text(
                                Calendar.current.isDateInToday(day.date)
                                    ? "Today" : day.date.formatted(.dateTime.weekday(.abbreviated))
                            )
                            .font(.headline)
                            .frame(width: 58, alignment: .leading)
                            Image(systemName: Forecast.symbol(day.code)).frame(width: 30)
                            Text(units.temperature(day.low))
                                .foregroundStyle(Theme.dim)
                                .monospacedDigit()
                                .frame(width: 40, alignment: .trailing)
                            GeometryReader { area in
                                let pointsPerDegree = area.size.width / max(1, warmest - coldest)
                                Capsule()
                                    .fill(Theme.line)
                                    .overlay(alignment: .leading) {
                                        Capsule()
                                            .fill(Theme.accent)
                                            .frame(width: max(6, (day.high - day.low) * pointsPerDegree))
                                            .offset(x: (day.low - coldest) * pointsPerDegree)
                                    }
                            }.frame(height: 6)
                            Text(units.temperature(day.high))
                                .monospacedDigit()
                                .frame(width: 40, alignment: .trailing)
                        }
                        .frame(height: 48)
                        .accessibilityElement(children: .combine)
                    }
                }.card()
                Link("Weather data by Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!)
                    .font(.footnote)
                    .foregroundStyle(Theme.dim)
            } else {
                EmptyNote(
                    symbol: "cloud",
                    title: app.weather.failed ? "Weather isn’t loading" : "Waiting for a location",
                    detail: app.weather.failed
                        ? "Check your internet connection. It tries again on its own."
                        : "The forecast appears once GPS finds you."
                )
            }
        }
    }
}
