import CoreLocation
import Foundation
import Observation

/// Accurate real-time weather fetcher using Open-Meteo (`is_day` aware) + real iPhone GPS location.
/// Never fakes another city's weather when GPS is unavailable; updates automatically when location moves >2km.
public struct WeatherSnapshot: Equatable, Sendable {
    public let temperatureC: Int
    public let descriptionVi: String
    public let symbolName: String
    public let placeName: String?
    public let fetchedAt: Date
}

@MainActor
@Observable
public final class HomeWeatherService {
    public private(set) var current: WeatherSnapshot?
    private var lastFetchAt: Date?
    private var lastCoordinate: CLLocationCoordinate2D?

    public init() {}

    public func refreshIfNeeded(coordinate: CLLocationCoordinate2D?, force: Bool = false) async {
        #if USTWO_PREVIEW
        self.current = WeatherSnapshot(
            temperatureC: 27,
            descriptionVi: "Dịu mát",
            symbolName: "cloud.sun.fill",
            placeName: "TP.HCM",
            fetchedAt: Date()
        )
        self.lastFetchAt = Date()
        return
        #else
        guard let coordinate else { return }

        let movedFar: Bool = {
            guard let prev = lastCoordinate else { return true }
            let a = CLLocation(latitude: prev.latitude, longitude: prev.longitude)
            let b = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            return a.distance(from: b) > 2000
        }()

        if !force, !movedFar, let last = lastFetchAt, Date().timeIntervalSince(last) < 10 * 60, current != nil {
            return
        }

        // Round to 2 decimals (~1.1 km) for privacy while keeping exact city-level accuracy
        let lat = (coordinate.latitude * 100).rounded() / 100
        let lon = (coordinate.longitude * 100).rounded() / 100
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,weather_code,is_day&timezone=auto") else {
            return
        }

        async let placeTask = reverseGeocodeCity(coordinate: coordinate)

        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = 8
            req.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return }
            struct APIRes: Decodable {
                struct Current: Decodable {
                    let temperature_2m: Double
                    let weather_code: Int
                    let is_day: Int?
                }
                let current: Current
            }
            let decoded = try JSONDecoder().decode(APIRes.self, from: data)
            let isDay = (decoded.current.is_day ?? 1) == 1
            let mapped = Self.mapWMO(decoded.current.weather_code, isDay: isDay)
            let place = await placeTask
            self.current = WeatherSnapshot(
                temperatureC: Int(decoded.current.temperature_2m.rounded()),
                descriptionVi: mapped.label,
                symbolName: mapped.symbol,
                placeName: place,
                fetchedAt: Date()
            )
            self.lastFetchAt = Date()
            self.lastCoordinate = coordinate
        } catch {
            // Keep cached weather on transient failure
        }
        #endif
    }

    private func reverseGeocodeCity(coordinate: CLLocationCoordinate2D) async -> String? {
        let geocoder = CLGeocoder()
        let loc = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let placemarks = try? await geocoder.reverseGeocodeLocation(loc),
              let p = placemarks.first else { return nil }
        return p.locality ?? p.subAdministrativeArea ?? p.administrativeArea
    }

    private static func mapWMO(_ code: Int, isDay: Bool) -> (label: String, symbol: String) {
        switch code {
        case 0:
            return isDay ? ("Trời nắng", "sun.max.fill") : ("Đêm quang", "moon.stars.fill")
        case 1, 2:
            return isDay ? ("Nắng nhẹ", "cloud.sun.fill") : ("Ít mây", "cloud.moon.fill")
        case 3:
            return ("Nhiều mây", "cloud.fill")
        case 45, 48:
            return ("Có sương", "cloud.fog.fill")
        case 51...57:
            return ("Mưa phùn", "cloud.drizzle.fill")
        case 61...67, 80...82:
            return ("Có mưa", "cloud.rain.fill")
        case 95...99:
            return ("Mưa giông", "cloud.bolt.rain.fill")
        default:
            return isDay ? ("Dịu mát", "cloud.sun.fill") : ("Mát mẻ", "cloud.moon.fill")
        }
    }
}
