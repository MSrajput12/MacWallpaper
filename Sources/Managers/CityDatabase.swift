import Foundation

struct City: Identifiable, Hashable {
    var id: String
    var name: String
    var country: String
    var latitude: Double
    var longitude: Double
    var timeZoneID: String
}

/// Built-in list of cities used for sunrise/sunset without any network or location permission.
enum CityDatabase {
    private static let table: [(String, String, Double, Double, String)] = [
        // India
        ("Mumbai", "India", 19.0760, 72.8777, "Asia/Kolkata"),
        ("Surat", "India", 21.1702, 72.8311, "Asia/Kolkata"),
        ("Delhi", "India", 28.6139, 77.2090, "Asia/Kolkata"),
        ("Bengaluru", "India", 12.9716, 77.5946, "Asia/Kolkata"),
        ("Ahmedabad", "India", 23.0225, 72.5714, "Asia/Kolkata"),
        ("Kolkata", "India", 22.5726, 88.3639, "Asia/Kolkata"),
        ("Chennai", "India", 13.0827, 80.2707, "Asia/Kolkata"),
        ("Hyderabad", "India", 17.3850, 78.4867, "Asia/Kolkata"),
        ("Pune", "India", 18.5204, 73.8567, "Asia/Kolkata"),
        ("Jaipur", "India", 26.9124, 75.7873, "Asia/Kolkata"),
        ("Lucknow", "India", 26.8467, 80.9462, "Asia/Kolkata"),
        ("Kochi", "India", 9.9312, 76.2673, "Asia/Kolkata"),
        // Rest of Asia
        ("Karachi", "Pakistan", 24.8607, 67.0011, "Asia/Karachi"),
        ("Lahore", "Pakistan", 31.5204, 74.3587, "Asia/Karachi"),
        ("Dhaka", "Bangladesh", 23.8103, 90.4125, "Asia/Dhaka"),
        ("Kathmandu", "Nepal", 27.7172, 85.3240, "Asia/Kathmandu"),
        ("Colombo", "Sri Lanka", 6.9271, 79.8612, "Asia/Colombo"),
        ("Kabul", "Afghanistan", 34.5553, 69.2075, "Asia/Kabul"),
        ("Tashkent", "Uzbekistan", 41.2995, 69.2401, "Asia/Tashkent"),
        ("Almaty", "Kazakhstan", 43.2220, 76.8512, "Asia/Almaty"),
        ("Bangkok", "Thailand", 13.7563, 100.5018, "Asia/Bangkok"),
        ("Singapore", "Singapore", 1.3521, 103.8198, "Asia/Singapore"),
        ("Kuala Lumpur", "Malaysia", 3.1390, 101.6869, "Asia/Kuala_Lumpur"),
        ("Jakarta", "Indonesia", -6.2088, 106.8456, "Asia/Jakarta"),
        ("Manila", "Philippines", 14.5995, 120.9842, "Asia/Manila"),
        ("Hong Kong", "China", 22.3193, 114.1694, "Asia/Hong_Kong"),
        ("Shanghai", "China", 31.2304, 121.4737, "Asia/Shanghai"),
        ("Beijing", "China", 39.9042, 116.4074, "Asia/Shanghai"),
        ("Tokyo", "Japan", 35.6762, 139.6503, "Asia/Tokyo"),
        ("Seoul", "South Korea", 37.5665, 126.9780, "Asia/Seoul"),
        // Middle East
        ("Dubai", "United Arab Emirates", 25.2048, 55.2708, "Asia/Dubai"),
        ("Riyadh", "Saudi Arabia", 24.7136, 46.6753, "Asia/Riyadh"),
        ("Tehran", "Iran", 35.6892, 51.3890, "Asia/Tehran"),
        ("Tel Aviv", "Israel", 32.0853, 34.7818, "Asia/Jerusalem"),
        ("Istanbul", "Turkey", 41.0082, 28.9784, "Europe/Istanbul"),
        // Europe
        ("London", "United Kingdom", 51.5074, -0.1278, "Europe/London"),
        ("Dublin", "Ireland", 53.3498, -6.2603, "Europe/Dublin"),
        ("Lisbon", "Portugal", 38.7223, -9.1393, "Europe/Lisbon"),
        ("Madrid", "Spain", 40.4168, -3.7038, "Europe/Madrid"),
        ("Paris", "France", 48.8566, 2.3522, "Europe/Paris"),
        ("Amsterdam", "Netherlands", 52.3676, 4.9041, "Europe/Amsterdam"),
        ("Berlin", "Germany", 52.5200, 13.4050, "Europe/Berlin"),
        ("Rome", "Italy", 41.9028, 12.4964, "Europe/Rome"),
        ("Stockholm", "Sweden", 59.3293, 18.0686, "Europe/Stockholm"),
        ("Athens", "Greece", 37.9838, 23.7275, "Europe/Athens"),
        ("Moscow", "Russia", 55.7558, 37.6173, "Europe/Moscow"),
        ("Reykjavik", "Iceland", 64.1466, -21.9426, "Atlantic/Reykjavik"),
        // Africa
        ("Cairo", "Egypt", 30.0444, 31.2357, "Africa/Cairo"),
        ("Lagos", "Nigeria", 6.5244, 3.3792, "Africa/Lagos"),
        ("Accra", "Ghana", 5.6037, -0.1870, "Africa/Accra"),
        ("Nairobi", "Kenya", -1.2921, 36.8219, "Africa/Nairobi"),
        ("Addis Ababa", "Ethiopia", 9.0320, 38.7469, "Africa/Addis_Ababa"),
        ("Johannesburg", "South Africa", -26.2041, 28.0473, "Africa/Johannesburg"),
        // Oceania
        ("Sydney", "Australia", -33.8688, 151.2093, "Australia/Sydney"),
        ("Melbourne", "Australia", -37.8136, 144.9631, "Australia/Melbourne"),
        ("Perth", "Australia", -31.9505, 115.8605, "Australia/Perth"),
        ("Auckland", "New Zealand", -36.8509, 174.7645, "Pacific/Auckland"),
        ("Honolulu", "United States", 21.3069, -157.8583, "Pacific/Honolulu"),
        // Americas
        ("Anchorage", "United States", 61.2181, -149.9003, "America/Anchorage"),
        ("Los Angeles", "United States", 34.0522, -118.2437, "America/Los_Angeles"),
        ("San Francisco", "United States", 37.7749, -122.4194, "America/Los_Angeles"),
        ("Seattle", "United States", 47.6062, -122.3321, "America/Los_Angeles"),
        ("Denver", "United States", 39.7392, -104.9903, "America/Denver"),
        ("Phoenix", "United States", 33.4484, -112.0740, "America/Phoenix"),
        ("Chicago", "United States", 41.8781, -87.6298, "America/Chicago"),
        ("Houston", "United States", 29.7604, -95.3698, "America/Chicago"),
        ("New York", "United States", 40.7128, -74.0060, "America/New_York"),
        ("Miami", "United States", 25.7617, -80.1918, "America/New_York"),
        ("Toronto", "Canada", 43.6532, -79.3832, "America/Toronto"),
        ("Vancouver", "Canada", 49.2827, -123.1207, "America/Vancouver"),
        ("Halifax", "Canada", 44.6488, -63.5752, "America/Halifax"),
        ("Mexico City", "Mexico", 19.4326, -99.1332, "America/Mexico_City"),
        ("Bogota", "Colombia", 4.7110, -74.0721, "America/Bogota"),
        ("Lima", "Peru", -12.0464, -77.0428, "America/Lima"),
        ("Santiago", "Chile", -33.4489, -70.6693, "America/Santiago"),
        ("Buenos Aires", "Argentina", -34.6037, -58.3816, "America/Argentina/Buenos_Aires"),
        ("Sao Paulo", "Brazil", -23.5505, -46.6333, "America/Sao_Paulo")
    ]

    private static let aliases: [String: String] = [
        "Asia/Calcutta": "Asia/Kolkata",
        "Asia/Katmandu": "Asia/Kathmandu",
        "Asia/Saigon": "Asia/Bangkok",
        "Asia/Macau": "Asia/Hong_Kong",
        "America/Buenos_Aires": "America/Argentina/Buenos_Aires",
        "Europe/Kiev": "Europe/Athens"
    ]

    static let cities: [City] = table.map { row in
        let slug = (row.0 + "-" + row.1).lowercased().replacingOccurrences(of: " ", with: "-")
        return City(id: slug, name: row.0, country: row.1, latitude: row.2, longitude: row.3, timeZoneID: row.4)
    }

    static func city(withID id: String) -> City? { cities.first { $0.id == id } }

    /// Best city for a time zone: same identifier first, otherwise the closest UTC offset.
    static func guess(for tz: TimeZone) -> City? {
        guard !cities.isEmpty else { return nil }
        let identifier = aliases[tz.identifier] ?? tz.identifier
        if let exact = cities.first(where: { $0.timeZoneID == identifier }) { return exact }
        let target = tz.secondsFromGMT()
        var best: City?
        var bestDiff = Int.max
        for city in cities {
            let offset = TimeZone(identifier: city.timeZoneID)?.secondsFromGMT() ?? 0
            let diff = abs(offset - target)
            if diff < bestDiff { bestDiff = diff; best = city }
        }
        return best
    }

    /// Closest city by great-circle distance, with the distance in kilometres.
    static func nearest(latitude: Double, longitude: Double) -> (city: City, kilometres: Double)? {
        var best: City?
        var bestDistance = Double.greatestFiniteMagnitude
        for city in cities {
            let d = distanceKm(latitude, longitude, city.latitude, city.longitude)
            if d < bestDistance { bestDistance = d; best = city }
        }
        guard let found = best else { return nil }
        return (found, bestDistance)
    }

    private static func distanceKm(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = 6371.0
        let p1 = lat1 * Double.pi / 180, p2 = lat2 * Double.pi / 180
        let dp = (lat2 - lat1) * Double.pi / 180
        let dl = (lon2 - lon1) * Double.pi / 180
        let a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * r * asin(min(1, sqrt(a)))
    }
}
