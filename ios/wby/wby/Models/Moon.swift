import Foundation

/// The moon's phase, distance, and rise and set times, from the full Meeus
/// chapter 47 lunar series.
enum Moon {
    struct Snapshot {
        let date: Date
        /// 0 = new moon, 0.25 = first quarter, 0.5 = full moon.
        let phase: Double
        let distanceKm: Double

        var illumination: Double { (1.0 - cos(phase * 2.0 * .pi)) / 2.0 }
        var phaseName: String { Moon.phaseInfo(for: phase).name }
        var symbolName: String { Moon.phaseInfo(for: phase).symbol }
    }

    /// How the disc sits in the sky, both angles in radians counterclockwise.
    struct Orientation {
        /// Direction of the sun from lunar north, as seen on the disc.
        let sunAngle: Double
        /// Lunar north from celestial north.
        let rotation: Double
    }

    struct Event: Identifiable {
        enum Kind { case rise, set }

        let kind: Kind
        let time: Date

        var id: Date { time }
    }

    static func snapshot(at date: Date) -> Snapshot {
        let jd = julianDay(date)
        return Snapshot(date: date, phase: moonPhaseFraction(jd: jd), distanceKm: moonEclipticFull(jd: jd).delta)
    }

    /// The bright limb (Meeus 48.5) and the axis position angle (Meeus 53,
    /// optical libration only), with celestial north up.
    static func orientation(at date: Date) -> Orientation {
        let jd = julianDay(date)
        let T = (jd - 2451545.0) / 36525.0
        let eps = obliquity(T: T)
        let (lambdaDeg, betaDeg, _) = moonEclipticFull(jd: jd)
        let (ra, dec, _) = moonEquatorialCoords(jd: jd)

        let sunLon = deg2rad(sunEclipticLongitudeDeg(jd: jd))
        let sunRA = atan2(sin(sunLon) * cos(eps), cos(sunLon))
        let sunDec = asin(sin(sunLon) * sin(eps))
        let chi = atan2(cos(sunDec) * sin(sunRA - ra),
                        sin(sunDec) * cos(dec) - cos(sunDec) * sin(dec) * cos(sunRA - ra))

        let inclination = deg2rad(1.54242)
        let node = deg2rad(normDeg(125.0445479 - 1934.1362891 * T + 0.0020754 * T * T
                                   + T * T * T / 467441.0 - T * T * T * T / 60616000.0))
        let beta = deg2rad(betaDeg)
        let w = deg2rad(lambdaDeg) - node
        let bPrime = asin(max(-1.0, min(1.0, -sin(w) * cos(beta) * sin(inclination) - sin(beta) * cos(inclination))))
        let x = sin(inclination) * sin(node)
        let y = sin(inclination) * cos(node) * cos(eps) - cos(inclination) * sin(eps)
        let omega = atan2(x, y)
        let axis = asin(max(-1.0, min(1.0, sqrt(x * x + y * y) * cos(ra - omega) / cos(bPrime))))

        return Orientation(sunAngle: chi - axis, rotation: axis)
    }

    /// The first full moon after `date`, refined from the mean synodic month.
    static func nextFullMoon(after date: Date) -> Date {
        let phase = snapshot(at: date).phase
        var time = date.addingTimeInterval((phase < 0.5 ? 0.5 - phase : 1.5 - phase) * synodicSeconds)
        for _ in 0..<4 {
            var error = 0.5 - snapshot(at: time).phase
            if error > 0.5 { error -= 1 }
            if error < -0.5 { error += 1 }
            time = time.addingTimeInterval(error * synodicSeconds)
        }
        return time
    }

    /// Moonrises and moonsets during the local calendar day containing `date`.
    static func events(onDayOf date: Date, latitude: Double, longitude: Double, timeZone: TimeZone) -> [Event] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let start = calendar.startOfDay(for: date)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        let horizon = horizonDeg(jd: julianDay(start))
        let step: TimeInterval = 600

        var events: [Event] = []
        var t0 = start
        var a0 = moonAltitudeDeg(jd: julianDay(t0), latitudeDeg: latitude, longitudeDeg: longitude) - horizon
        while t0 < end {
            let t1 = min(t0.addingTimeInterval(step), end)
            let a1 = moonAltitudeDeg(jd: julianDay(t1), latitudeDeg: latitude, longitudeDeg: longitude) - horizon
            if (a0 > 0) != (a1 > 0) {
                let frac = a0 / (a0 - a1)
                events.append(Event(kind: a1 > 0 ? .rise : .set, time: t0.addingTimeInterval(frac * t1.timeIntervalSince(t0))))
            }
            t0 = t1
            a0 = a1
        }
        return events
    }

    /// The next moonset within 48 hours of `date`, or nil when the moon
    /// stays up or down (polar regions).
    static func nextMoonset(after date: Date, latitude: Double, longitude: Double) -> Date? {
        let startJD = julianDay(date)
        let horizon = horizonDeg(jd: startJD)
        let step = 5.0 / (24.0 * 60.0)

        var prevAlt = moonAltitudeDeg(jd: startJD, latitudeDeg: latitude, longitudeDeg: longitude)
        for i in 1...576 {
            let jd = startJD + Double(i) * step
            let alt = moonAltitudeDeg(jd: jd, latitudeDeg: latitude, longitudeDeg: longitude)
            if prevAlt > horizon && alt <= horizon {
                let frac = (prevAlt - horizon) / (prevAlt - alt)
                return Date(timeIntervalSince1970: (startJD + (Double(i - 1) + frac) * step - unixEpochJD) * 86400.0)
            }
            prevAlt = alt
        }
        return nil
    }

    // MARK: - Phase

    private static let synodicSeconds = 29.530588853 * 86400.0

    private static func julianDay(_ date: Date) -> Double {
        date.timeIntervalSince1970 / 86400.0 + unixEpochJD
    }

    /// Horizon altitude for rise and set: parallax minus refraction (34′)
    /// minus semi-diameter, from the moon's actual distance.
    private static func horizonDeg(jd: Double) -> Double {
        let delta = moonEclipticFull(jd: jd).delta
        return rad2deg(asin(6378.14 / delta)) - 34.0 / 60.0 - rad2deg(asin(1737.4 / delta))
    }

    private static func phaseInfo(for fraction: Double) -> (name: String, symbol: String) {
        switch fraction {
        case 0.0..<0.025, 0.975...: return ("New Moon", "moonphase.new.moon")
        case 0.025..<0.225:         return ("Waxing Crescent", "moonphase.waxing.crescent")
        case 0.225..<0.275:         return ("First Quarter", "moonphase.first.quarter")
        case 0.275..<0.475:         return ("Waxing Gibbous", "moonphase.waxing.gibbous")
        case 0.475..<0.525:         return ("Full Moon", "moonphase.full.moon")
        case 0.525..<0.725:         return ("Waning Gibbous", "moonphase.waning.gibbous")
        case 0.725..<0.775:         return ("Last Quarter", "moonphase.last.quarter")
        default:                    return ("Waning Crescent", "moonphase.waning.crescent")
        }
    }

    /// Phase fraction [0,1) derived from the actual Sun–Moon elongation angle.
    /// 0 = new moon, 0.5 = full moon. More accurate than dividing elapsed time
    /// by the mean synodic period, which ignores orbital eccentricity (±6 h variation).
    private static func moonPhaseFraction(jd: Double) -> Double {
        let moonLon = moonEclipticLongitudeDeg(jd: jd)
        let sunLon  = sunEclipticLongitudeDeg(jd: jd)
        return normDeg(moonLon - sunLon) / 360.0
    }

    private static func moonEclipticLongitudeDeg(jd: Double) -> Double {
        moonEclipticFull(jd: jd).lambda
    }

    private static func sunEclipticLongitudeDeg(jd: Double) -> Double {
        let T  = (jd - 2451545.0) / 36525.0
        let Ls = normDeg(280.46646 + 36000.76983 * T)
        let Ms = normDeg(357.52911 + 35999.05029 * T - 0.0001537 * T * T)
        let C  = (1.914602 - 0.004817 * T - 0.000014 * T * T) * sin(deg2rad(Ms))
               + (0.019993 - 0.000101 * T) * sin(deg2rad(2 * Ms))
               + 0.000289 * sin(deg2rad(3 * Ms))
        return normDeg(Ls + C)
    }

    // MARK: - Moon position

    /// Moon's geocentric altitude above the horizon in degrees at the given JD, lat, lon.
    private static func moonAltitudeDeg(jd: Double, latitudeDeg: Double, longitudeDeg: Double) -> Double {
        let (ra, dec, _) = moonEquatorialCoords(jd: jd)
        let lha  = greenwichSiderealRad(jd: jd) + deg2rad(longitudeDeg) - ra
        let latRad = deg2rad(latitudeDeg)
        let sinAlt = sin(dec) * sin(latRad) + cos(dec) * cos(latRad) * cos(lha)
        return rad2deg(asin(max(-1.0, min(1.0, sinAlt))))
    }

    /// Geocentric equatorial coordinates (RA in radians, Dec in radians, distance in km).
    /// Uses the full Meeus Chapter 47 series.
    private static func moonEquatorialCoords(jd: Double) -> (ra: Double, dec: Double, delta: Double) {
        let (lambdaDeg, betaDeg, delta) = moonEclipticFull(jd: jd)
        let lambda = deg2rad(lambdaDeg)
        let beta   = deg2rad(betaDeg)
        let eps    = obliquity(T: (jd - 2451545.0) / 36525.0)
        let ra  = atan2(sin(lambda) * cos(eps) - tan(beta) * sin(eps), cos(lambda))
        let dec = asin(max(-1.0, min(1.0, sin(beta) * cos(eps) + cos(beta) * sin(eps) * sin(lambda))))
        return (ra, dec, delta)
    }

    private static func greenwichSiderealRad(jd: Double) -> Double {
        let T = (jd - 2451545.0) / 36525.0
        return deg2rad(normDeg(280.46061837 + 360.98564736629 * (jd - 2451545.0) + 0.000387933 * T * T))
    }

    /// Mean obliquity of the ecliptic (Meeus, accurate to 0.001″).
    private static func obliquity(T: Double) -> Double {
        deg2rad(23.4392911 - 0.013004167 * T - 0.000000164 * T * T + 0.000000504 * T * T * T)
    }

    // Table 47.A — longitude (Σl × 10⁻⁶ °) and distance (Σr × 10⁻³ km)
    // Columns: D  M  M′  F  Σl  Σr
    private static let lrTerms: [(Int8, Int8, Int8, Int8, Int32, Int32)] = [
        ( 0,  0,  1,  0,  6288774, -20905355),
        ( 2,  0, -1,  0,  1274027,  -3699111),
        ( 2,  0,  0,  0,   658314,  -2955968),
        ( 0,  0,  2,  0,   213618,   -569925),
        ( 0,  1,  0,  0,  -185116,     48888),
        ( 0,  0,  0,  2,  -114332,     -3149),
        ( 2,  0, -2,  0,    58793,    246158),
        ( 2, -1, -1,  0,    57066,   -152138),
        ( 2,  0,  1,  0,    53322,   -170733),
        ( 2, -1,  0,  0,    45758,   -204586),
        ( 0,  1, -1,  0,   -40923,   -129620),
        ( 1,  0,  0,  0,   -34720,    108743),
        ( 0,  1,  1,  0,   -30383,    104755),
        ( 2,  0,  0, -2,    15327,     10321),
        ( 0,  0,  1,  2,   -12528,         0),
        ( 0,  0,  1, -2,    10980,     79661),
        ( 4,  0, -1,  0,    10675,    -34782),
        ( 0,  0,  3,  0,    10034,    -23210),
        ( 4,  0, -2,  0,     8548,    -21636),
        ( 2,  1, -1,  0,    -7888,     24208),
        ( 2,  1,  0,  0,    -6766,     30824),
        ( 1,  0, -1,  0,    -5163,     -8379),
        ( 1,  1,  0,  0,     4987,    -16675),
        ( 2, -1,  1,  0,     4036,    -12831),
        ( 2,  0,  2,  0,     3994,    -10445),
        ( 4,  0,  0,  0,     3861,    -11650),
        ( 2,  0, -3,  0,     3665,     14403),
        ( 0,  1, -2,  0,    -2689,     -7003),
        ( 2,  0, -1,  2,    -2602,         0),
        ( 2, -1, -2,  0,     2390,     10056),
        ( 1,  0,  1,  0,    -2348,      6322),
        ( 2, -2,  0,  0,     2236,     -9884),
        ( 0,  1,  2,  0,    -2120,      5751),
        ( 0,  2,  0,  0,    -2069,         0),
        ( 2, -2, -1,  0,     2048,     -4950),
        ( 2,  0,  1, -2,    -1773,      4130),
        ( 2,  0,  0,  2,    -1595,         0),
        ( 4, -1, -1,  0,     1215,     -3958),
        ( 0,  0,  2,  2,    -1110,         0),
        ( 3,  0, -1,  0,     -892,      3258),
        ( 2,  1,  1,  0,     -810,      2616),
        ( 4, -1, -2,  0,      759,     -1897),
        ( 0,  2, -1,  0,     -713,     -2117),
        ( 2,  2, -1,  0,     -700,      2354),
        ( 2,  1, -2,  0,      691,         0),
        ( 2, -1,  0, -2,      596,         0),
        ( 4,  0,  1,  0,      549,     -1423),
        ( 0,  0,  4,  0,      537,     -1117),
        ( 4, -1,  0,  0,      520,     -1571),
        ( 1,  0, -2,  0,     -487,     -1739),
        ( 2,  1,  0, -2,     -399,         0),
        ( 0,  0,  2, -2,     -381,     -4421),
        ( 1,  1,  1,  0,      351,         0),
        ( 3,  0, -2,  0,     -340,         0),
        ( 4,  0, -3,  0,      330,         0),
        ( 2, -1,  2,  0,      327,         0),
        ( 0,  2,  1,  0,     -323,      1165),
        ( 1,  1, -1,  0,      299,         0),
        ( 2,  0,  3,  0,      294,         0),
        ( 2,  0, -1, -2,        0,      8752),
    ]

    // Table 47.B — latitude (Σb × 10⁻⁶ °)
    // Columns: D  M  M′  F  Σb
    private static let bTerms: [(Int8, Int8, Int8, Int8, Int32)] = [
        ( 0,  0,  0,  1,  5128122),
        ( 0,  0,  1,  1,   280602),
        ( 0,  0,  1, -1,   277693),
        ( 2,  0,  0, -1,   173237),
        ( 2,  0, -1,  1,    55413),
        ( 2,  0, -1, -1,    46271),
        ( 2,  0,  0,  1,    32573),
        ( 0,  0,  2,  1,    17198),
        ( 2,  0,  1, -1,     9266),
        ( 0,  0,  2, -1,     8822),
        ( 2, -1,  0, -1,     8216),
        ( 2,  0, -2, -1,     4324),
        ( 2,  0,  1,  1,     4200),
        ( 2,  1,  0, -1,    -3359),
        ( 2, -1, -1,  1,     2463),
        ( 2, -1,  0,  1,     2211),
        ( 2, -1, -1, -1,     2065),
        ( 0,  1, -1, -1,    -1870),
        ( 4,  0, -1, -1,     1828),
        ( 0,  1,  0,  1,    -1794),
        ( 0,  0,  0,  3,    -1749),
        ( 0,  1, -1,  1,    -1565),
        ( 1,  0,  0,  1,    -1491),
        ( 0,  1,  1,  1,    -1475),
        ( 0,  1,  1, -1,    -1410),
        ( 0,  1,  0, -1,    -1344),
        ( 1,  0,  0, -1,    -1335),
        ( 0,  0,  3,  1,     1107),
        ( 4,  0,  0, -1,     1021),
        ( 4,  0, -1,  1,      833),
        ( 0,  0,  1, -3,      777),
        ( 4,  0, -2,  1,      671),
        ( 2,  0,  0, -3,      607),
        ( 2,  0,  2, -1,      596),
        ( 2, -1,  1, -1,      491),
        ( 2,  0, -2,  1,     -451),
        ( 0,  0,  3, -1,      439),
        ( 2,  0,  2,  1,      422),
        ( 2,  0, -3, -1,      421),
        ( 2,  1, -1,  1,     -366),
        ( 2,  1,  0,  1,     -351),
        ( 4,  0,  0,  1,      331),
        ( 2, -1,  1,  1,      315),
        ( 2, -2,  0, -1,      302),
        ( 0,  0,  1,  3,     -283),
        ( 2,  1,  1, -1,     -229),
        ( 1,  1,  0, -1,      223),
        ( 1,  1,  0,  1,      223),
        ( 0,  1, -2, -1,     -220),
        ( 2,  1, -1, -1,     -220),
        ( 1,  0,  1,  1,     -185),
        ( 2, -1, -2, -1,      181),
        ( 0,  1,  2,  1,     -177),
        ( 4,  0, -2, -1,      176),
        ( 4, -1, -1, -1,      166),
        ( 1,  0,  1, -1,     -164),
        ( 4,  0,  1, -1,      132),
        ( 1,  0, -1, -1,     -119),
        ( 4, -1,  0, -1,      115),
        ( 2, -2,  0,  1,      107),
    ]

    /// Full Meeus Chapter 47 Moon position.
    /// Returns ecliptic longitude λ (degrees), latitude β (degrees), and distance Δ (km).
    private static func moonEclipticFull(jd: Double) -> (lambda: Double, beta: Double, delta: Double) {
        let T = (jd - 2451545.0) / 36525.0

        // Fundamental arguments (Meeus p. 338)
        let Lp = normDeg(218.3164477  + 481267.88123421 * T - 0.0015786 * T*T + T*T*T / 538841.0  - T*T*T*T / 65194000.0)
        let D  = normDeg(297.8501921  + 445267.1114034  * T - 0.0018819 * T*T + T*T*T / 545868.0  - T*T*T*T / 113065000.0)
        let M  = normDeg(357.5291092  +  35999.0502909  * T - 0.0001536 * T*T + T*T*T / 24490000.0)
        let Mp = normDeg(134.9633964  + 477198.8675055  * T + 0.0087414 * T*T + T*T*T / 69699.0   - T*T*T*T / 14712000.0)
        let F  = normDeg( 93.2720950  + 483202.0175233  * T - 0.0036539 * T*T - T*T*T / 3526000.0 + T*T*T*T / 863310000.0)
        let A1 = normDeg(119.75 + 131.849    * T)
        let A2 = normDeg( 53.09 + 479264.290 * T)
        let A3 = normDeg(313.45 + 481266.484 * T)
        let E  = 1.0 - 0.002516 * T - 0.0000074 * T * T

        var sigmaL: Double = 0
        var sigmaR: Double = 0
        for (dM, mM, mpM, fM, lC, rC) in Self.lrTerms {
            let arg = Double(dM) * D + Double(mM) * M + Double(mpM) * Mp + Double(fM) * F
            let eF: Double = abs(mM) == 1 ? E : (abs(mM) == 2 ? E * E : 1.0)
            sigmaL += Double(lC) * eF * sin(deg2rad(arg))
            sigmaR += Double(rC) * eF * cos(deg2rad(arg))
        }

        var sigmaB: Double = 0
        for (dM, mM, mpM, fM, bC) in Self.bTerms {
            let arg = Double(dM) * D + Double(mM) * M + Double(mpM) * Mp + Double(fM) * F
            let eF: Double = abs(mM) == 1 ? E : (abs(mM) == 2 ? E * E : 1.0)
            sigmaB += Double(bC) * eF * sin(deg2rad(arg))
        }

        // Additional corrections (Meeus p. 342)
        sigmaL +=  3958 * sin(deg2rad(A1))
                +  1962 * sin(deg2rad(Lp - F))
                +   318 * sin(deg2rad(A2))
        sigmaB += -2235 * sin(deg2rad(Lp))
                +   382 * sin(deg2rad(A3))
                +   175 * sin(deg2rad(A1 - F))
                +   175 * sin(deg2rad(A1 + F))
                +   127 * sin(deg2rad(Lp - Mp))
                -   115 * sin(deg2rad(Lp + Mp))

        let lambda = normDeg(Lp + sigmaL / 1_000_000.0)
        let beta   = sigmaB / 1_000_000.0
        let delta  = 385000.56 + sigmaR / 1000.0
        return (lambda, beta, delta)
    }

    // MARK: - Constants & helpers

    private static let unixEpochJD  = 2440587.5

    private static func deg2rad(_ d: Double) -> Double { d * .pi / 180.0 }
    private static func rad2deg(_ r: Double) -> Double { r * 180.0 / .pi }
    private static func normDeg(_ d: Double) -> Double {
        let n = d.truncatingRemainder(dividingBy: 360.0)
        return n < 0 ? n + 360.0 : n
    }
}

/// Shared text for the moon card and sheet.
enum MoonFormat {
    static func illumination(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded())) %"
    }

    static func daysUntil(_ date: Date, from reference: Date) -> String {
        let days = Int((date.timeIntervalSince(reference) / 86400).rounded())
        if days == 0 { return "TODAY" }
        return "\(days) \(days == 1 ? "DAY" : "DAYS")"
    }

    static func distance(_ km: Double) -> String {
        "\(Int(km.rounded()).formatted(.number.locale(Locale(identifier: "en_US")))) km"
    }

    static func time(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = timeFormatter
        formatter.timeZone = timeZone
        return formatter.string(from: date)
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "H.mm"
        return f
    }()
}
