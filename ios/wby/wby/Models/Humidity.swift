import Foundation

enum DewPoint {
    /// Dew point in °C from air temperature (°C) and relative humidity (%),
    /// by the Magnus formula with Alduchov and Eskridge's coefficients.
    static func celsius(temperature: Double, humidity: Double) -> Double? {
        guard humidity > 0 else { return nil }
        let a = 17.625
        let b = 243.04
        let gamma = log(min(humidity, 100) / 100) + a * temperature / (b + temperature)
        return b * gamma / (a - gamma)
    }
}

extension HourlyForecast {
    var dewPoint: Double? {
        guard let temperature, let humidity else { return nil }
        return DewPoint.celsius(temperature: temperature, humidity: humidity)
    }
}
