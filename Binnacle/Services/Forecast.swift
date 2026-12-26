import Foundation

/// Temperatures in Celsius, wind in m/s, rain as a percentage chance. `code` is a WMO weather code.
struct Forecast: Equatable {
    struct Hour: Identifiable, Equatable {
        var id: Date { time }
        let time: Date
        let temp: Double
        let code: Int
        let rain: Int
        let day: Bool
    }

    struct Day: Identifiable, Equatable {
        var id: Date { date }
        let date: Date
        let low: Double
        let high: Double
        let code: Int
        let rain: Int
    }

    var temp: Double
    var feels: Double
    var wind: Double
    var humidity: Int
    var code: Int
    var isDay: Bool
    var hours: [Hour]
    var days: [Day]
    var sunrise: Date?
    var sunset: Date?

    static func symbol(_ code: Int, day: Bool = true) -> String {
        switch code {
        case 0: day ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 61...67, 80...82: "cloud.rain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }

    static func words(_ code: Int) -> String {
        switch code {
        case 0: "Clear"
        case 1: "Mostly clear"
        case 2: "Partly cloudy"
        case 3: "Overcast"
        case 45, 48: "Fog"
        case 51...57: "Drizzle"
        case 61...67: "Rain"
        case 80...82: "Showers"
        case 71...77, 85, 86: "Snow"
        case 95...99: "Thunderstorms"
        default: "Cloudy"
        }
    }
}

/// Open-Meteo's reply. It gives each hour and day as parallel lists.
struct OpenMeteoReply: Decodable {
    struct Current: Decodable {
        let temperature: Double
        let feelsLike: Double
        let wind: Double
        let humidity: Int
        let code: Int
        let isDay: Int

        enum CodingKeys: String, CodingKey {
            case temperature = "temperature_2m"
            case feelsLike = "apparent_temperature"
            case wind = "wind_speed_10m"
            case humidity = "relative_humidity_2m"
            case code = "weather_code"
            case isDay = "is_day"
        }
    }

    struct Hourly: Decodable {
        let time: [Double]
        let temperature: [Double]
        let code: [Int]
        let rain: [Int?]
        let isDay: [Int]

        enum CodingKeys: String, CodingKey {
            case time
            case temperature = "temperature_2m"
            case code = "weather_code"
            case rain = "precipitation_probability"
            case isDay = "is_day"
        }
    }

    struct Daily: Decodable {
        let time: [Double]
        let high: [Double]
        let low: [Double]
        let code: [Int]
        let rain: [Int?]
        let sunrise: [Double]
        let sunset: [Double]

        enum CodingKeys: String, CodingKey {
            case time
            case high = "temperature_2m_max"
            case low = "temperature_2m_min"
            case code = "weather_code"
            case rain = "precipitation_probability_max"
            case sunrise
            case sunset
        }
    }

    let current: Current
    let hourly: Hourly
    let daily: Daily

    static func url(latitude: Double, longitude: Double) -> URL {
        let hourly: [Hourly.CodingKeys] = [.temperature, .code, .rain, .isDay]
        let current: [Current.CodingKeys] = [.temperature, .feelsLike, .humidity, .wind, .code, .isDay]
        let daily: [Daily.CodingKeys] = [.code, .high, .low, .rain, .sunrise, .sunset]
        var address = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        address.queryItems = [
            // Two decimals is about a kilometre: enough for weather, and no more than it needs to know.
            .init(name: "latitude", value: String(format: "%.2f", latitude)),
            .init(name: "longitude", value: String(format: "%.2f", longitude)),
            .init(name: "current", value: current.map(\.rawValue).joined(separator: ",")),
            .init(name: "hourly", value: hourly.map(\.rawValue).joined(separator: ",")),
            .init(name: "daily", value: daily.map(\.rawValue).joined(separator: ",")),
            .init(name: "timeformat", value: "unixtime"),
            .init(name: "timezone", value: "auto"),
            .init(name: "forecast_days", value: "7"),
        ]
        return address.url!
    }

    /// The next 24 hours and 7 days.
    var forecast: Forecast {
        let hours = hourly.time.indices.map { index in
            Forecast.Hour(
                time: Date(timeIntervalSince1970: hourly.time[index]),
                temp: hourly.temperature[index],
                code: hourly.code[index],
                rain: hourly.rain[index] ?? 0,
                day: hourly.isDay[index] == 1
            )
        }
        let days = daily.time.indices.map { index in
            Forecast.Day(
                date: Date(timeIntervalSince1970: daily.time[index]),
                low: daily.low[index],
                high: daily.high[index],
                code: daily.code[index],
                rain: daily.rain[index] ?? 0
            )
        }
        let hourAgo = Date.now.addingTimeInterval(-3600)
        return Forecast(
            temp: current.temperature,
            feels: current.feelsLike,
            wind: current.wind / 3.6,
            humidity: current.humidity,
            code: current.code,
            isDay: current.isDay == 1,
            hours: Array(hours.filter { $0.time > hourAgo }.prefix(24)),
            days: days,
            sunrise: daily.sunrise.first.map { Date(timeIntervalSince1970: $0) },
            sunset: daily.sunset.first.map { Date(timeIntervalSince1970: $0) }
        )
    }
}
