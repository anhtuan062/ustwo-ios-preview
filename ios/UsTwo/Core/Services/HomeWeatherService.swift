import CoreLocation
import Foundation
import Observation

/// Lightweight, zero-API-key weather fetcher powered by Open-Meteo for the Home header.
/// Never sends GPS coordinates to third-party trackers beyond rounded 2-decimal (~1.1 km) public weather lookup.
public struct WeatherSnapshot: Equatable, Sendable {
    public let temperatureC: Int
    public let descriptionVi: String
    public let symbolName: String
    public let fetchedAt: Date
}

@MainActor
@Observable
public final class HomeWeatherService {
    public private(set) var current: WeatherSnapshot?
    private var lastFetchAt: Date?

    public init() {}

    public func refreshIfNeeded(coordinate: CLLocationCoordinate2D?) async {
        if let last = lastFetchAt, Date().timeIntervalSince(last) < 20 * 60, current != nil {
            return
        }
        #if USTWO_PREVIEW
        self.current = WeatherSnapshot(
            temperatureC: 28,
            descriptionVi: "Nắng nhẹ",
            symbolName: "sun.max.fill",
            fetchedAt: Date()
        )
        self.lastFetchAt = Date()
        return
        #else
        // Round to 2 decimals (~1.1 km) so exact home GPS is never sent to weather API
        let lat = ((coordinate?.latitude ?? 10.78) * 100).rounded() / 100
        let lon = ((coordinate?.longitude ?? 106.70) * 100).rounded() / 100
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,weather_code&timezone=auto") else {
            return
        }
        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = 8
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return }
            struct APIRes: Decodable {
                struct Current: Decodable {
                    let temperature_2m: Double
                    let weather_code: Int
                }
                let current: Current
            }
            let decoded = try JSONDecoder().decode(APIRes.self, from: data)
            let mapped = Self.mapWMO(decoded.current.weather_code)
            self.current = WeatherSnapshot(
                temperatureC: Int(decoded.current.temperature_2m.rounded()),
                descriptionVi: mapped.label,
                symbolName: mapped.symbol,
                fetchedAt: Date()
            )
            self.lastFetchAt = Date()
        } catch {
            // Silently keep cached weather or hide chip when offline
        }
        #endif
    }

    private static func mapWMO(_ code: Int) -> (label: String, symbol: String) {
        switch code {
        case 0: return ("Trời quang", "sun.max.fill")
        case 1, 2: return ("Nắng nhẹ", "cloud.sun.fill")
        case 3: return ("Nhiều mây", "cloud.fill")
        case 45, 48: return ("Có sương", "cloud.fog.fill")
        case 51...57: return ("Mưa phùn", "cloud.drizzle.fill")
        case 61...67, 80...82: return ("Có mưa", "cloud.rain.fill")
        case 95...99: return ("Mưa giông", "cloud.bolt.rain.fill")
        default: return ("Dịu mát", "cloud.sun.fill")
        }
    }
}
