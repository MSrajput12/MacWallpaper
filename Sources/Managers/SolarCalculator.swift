import Foundation

/// Sunrise / sunset using the NOAA solar position equations. Pure and offline.
enum SolarCalculator {
    /// Official zenith for sunrise/sunset (includes refraction and the solar radius).
    private static let zenithDegrees = 90.833

    /// Sunrise and sunset as absolute dates for the calendar day containing `date` in `timeZone`.
    /// Either value is nil during polar day or polar night.
    static func sunTimes(on date: Date, latitude: Double, longitude: Double, timeZone: TimeZone) -> (sunrise: Date?, sunset: Date?) {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = timeZone
        let comps = local.dateComponents([.year, .month, .day], from: date)
        guard let year = comps.year, let month = comps.month, let day = comps.day else { return (nil, nil) }
        guard abs(latitude) <= 90, abs(longitude) <= 180 else { return (nil, nil) }

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0) ?? TimeZone.current
        guard let utcMidnight = utc.date(from: DateComponents(year: year, month: month, day: day, hour: 0, minute: 0, second: 0)) else {
            return (nil, nil)
        }

        let jd0 = julianDay(year: year, month: month, day: day)

        func eventMinutes(rising: Bool) -> Double? {
            var minutes = 720.0
            for _ in 0..<3 {
                let t = julianCentury(jd0 + minutes / 1440.0)
                guard let ha = hourAngleDegrees(t: t, latitude: latitude) else { return nil }
                let eq = equationOfTime(t: t)
                let offset = rising ? ha : -ha
                minutes = 720.0 - 4.0 * (longitude + offset) - eq
            }
            return minutes
        }

        var sunrise: Date?
        var sunset: Date?
        if let m = eventMinutes(rising: true) { sunrise = utcMidnight.addingTimeInterval(m * 60) }
        if let m = eventMinutes(rising: false) { sunset = utcMidnight.addingTimeInterval(m * 60) }
        return (sunrise, sunset)
    }

    // MARK: NOAA helpers

    /// Julian day number at 0h UT of the given Gregorian date.
    private static func julianDay(year: Int, month: Int, day: Int) -> Double {
        var y = year
        var m = month
        if m <= 2 { y -= 1; m += 12 }
        let a = floor(Double(y) / 100.0)
        let b = 2.0 - a + floor(a / 4.0)
        return floor(365.25 * Double(y + 4716)) + floor(30.6001 * Double(m + 1)) + Double(day) + b - 1524.5
    }

    private static func julianCentury(_ jd: Double) -> Double { (jd - 2451545.0) / 36525.0 }

    private static func rad(_ d: Double) -> Double { d * Double.pi / 180.0 }
    private static func deg(_ r: Double) -> Double { r * 180.0 / Double.pi }

    private static func geomMeanLongitude(_ t: Double) -> Double {
        var l = 280.46646 + t * (36000.76983 + t * 0.0003032)
        l = l.truncatingRemainder(dividingBy: 360.0)
        if l < 0 { l += 360.0 }
        return l
    }

    private static func geomMeanAnomaly(_ t: Double) -> Double {
        357.52911 + t * (35999.05029 - 0.0001537 * t)
    }

    private static func eccentricity(_ t: Double) -> Double {
        0.016708634 - t * (0.000042037 + 0.0000001267 * t)
    }

    private static func equationOfCenter(_ t: Double) -> Double {
        let m = rad(geomMeanAnomaly(t))
        return sin(m) * (1.914602 - t * (0.004817 + 0.000014 * t))
            + sin(2 * m) * (0.019993 - 0.000101 * t)
            + sin(3 * m) * 0.000289
    }

    private static func apparentLongitude(_ t: Double) -> Double {
        let trueLong = geomMeanLongitude(t) + equationOfCenter(t)
        let omega = 125.04 - 1934.136 * t
        return trueLong - 0.00569 - 0.00478 * sin(rad(omega))
    }

    private static func obliquityCorrected(_ t: Double) -> Double {
        let seconds = 21.448 - t * (46.8150 + t * (0.00059 - t * 0.001813))
        let e0 = 23.0 + (26.0 + seconds / 60.0) / 60.0
        let omega = 125.04 - 1934.136 * t
        return e0 + 0.00256 * cos(rad(omega))
    }

    private static func declination(_ t: Double) -> Double {
        let e = rad(obliquityCorrected(t))
        let lambda = rad(apparentLongitude(t))
        return asin(sin(e) * sin(lambda))   // radians
    }

    /// Equation of time in minutes.
    private static func equationOfTime(t: Double) -> Double {
        let eps = rad(obliquityCorrected(t))
        let l0 = rad(geomMeanLongitude(t))
        let e = eccentricity(t)
        let m = rad(geomMeanAnomaly(t))
        var y = tan(eps / 2.0)
        y *= y
        let value = y * sin(2.0 * l0)
            - 2.0 * e * sin(m)
            + 4.0 * e * y * sin(m) * cos(2.0 * l0)
            - 0.5 * y * y * sin(4.0 * l0)
            - 1.25 * e * e * sin(2.0 * m)
        return 4.0 * deg(value)
    }

    /// Half-day hour angle in degrees, or nil when the sun never rises or sets.
    private static func hourAngleDegrees(t: Double, latitude: Double) -> Double? {
        let lat = rad(latitude)
        let decl = declination(t)
        let denominator = cos(lat) * cos(decl)
        if abs(denominator) < 1e-9 { return nil }
        let arg = cos(rad(zenithDegrees)) / denominator - tan(lat) * tan(decl)
        if arg > 1.0 || arg < -1.0 { return nil }
        return deg(acos(arg))
    }
}
