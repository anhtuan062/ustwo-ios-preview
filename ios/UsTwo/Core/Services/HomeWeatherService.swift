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
    public let latitude: Double?
    public let longitude: Double?
}

@MainActor
@Observable
public final class HomeWeatherService {
    public private(set) var current: WeatherSnapshot?
    public private(set) var partnerCurrent: WeatherSnapshot?

    private var lastFetchAt: Date?
    private var lastCoordinate: CLLocationCoordinate2D?
    private var lastPartnerFetchAt: Date?
    private var lastPartnerCoordinate: CLLocationCoordinate2D?
    private var ownRequestID = UUID()
    private var partnerRequestID = UUID()
    private var ownPendingCoordinate: CLLocationCoordinate2D?
    private var partnerPendingCoordinate: CLLocationCoordinate2D?

    public init() {}

    public func refreshIfNeeded(coordinate: CLLocationCoordinate2D?, force: Bool = false) async {
        #if USTWO_PREVIEW
        self.current = WeatherSnapshot(
            temperatureC: 27,
            descriptionVi: "Nắng nhẹ",
            symbolName: "cloud.sun.fill",
            placeName: "TP.HCM",
            fetchedAt: Date(),
            latitude: nil,
            longitude: nil
        )
        self.lastFetchAt = Date()
        return
        #else
        guard let coordinate,
              coordinate.latitude.isFinite, coordinate.longitude.isFinite,
              (-90...90).contains(coordinate.latitude), (-180...180).contains(coordinate.longitude) else { return }
        if let pending = ownPendingCoordinate, !force,
           CLLocation(latitude: pending.latitude, longitude: pending.longitude)
            .distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)) < 500 {
            return
        }
        guard shouldFetch(newCoordinate: coordinate, prevCoordinate: lastCoordinate, lastFetch: lastFetchAt, hasValue: current != nil, force: force) else {
            return
        }
        let requestID = UUID()
        ownRequestID = requestID
        ownPendingCoordinate = coordinate
        if let snap = await fetchSnapshot(for: coordinate, fallbackPlaceName: nil) {
            guard ownRequestID == requestID else { return }
            self.current = snap
            self.lastFetchAt = Date()
            self.lastCoordinate = coordinate
        }
        if ownRequestID == requestID { ownPendingCoordinate = nil }
        #endif
    }

    public func refreshPartnerIfNeeded(
        coordinate: CLLocationCoordinate2D?,
        fallbackPlaceName: String? = nil,
        force: Bool = false
    ) async {
        #if USTWO_PREVIEW
        self.partnerCurrent = WeatherSnapshot(
            temperatureC: 23,
            descriptionVi: "Dịu mát",
            symbolName: "cloud.fill",
            placeName: fallbackPlaceName ?? "Hà Nội",
            fetchedAt: Date(),
            latitude: coordinate?.latitude,
            longitude: coordinate?.longitude
        )
        self.lastPartnerFetchAt = Date()
        return
        #else
        guard let coordinate else {
            // Privacy-safe: clear partner weather immediately if partner location is not shared/available
            self.partnerCurrent = nil
            self.lastPartnerCoordinate = nil
            self.lastPartnerFetchAt = nil
            self.partnerRequestID = UUID()
            self.partnerPendingCoordinate = nil
            return
        }
        guard coordinate.latitude.isFinite, coordinate.longitude.isFinite,
              (-90...90).contains(coordinate.latitude), (-180...180).contains(coordinate.longitude) else { return }
        if let pending = partnerPendingCoordinate, !force,
           CLLocation(latitude: pending.latitude, longitude: pending.longitude)
            .distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)) < 500 {
            return
        }
        guard shouldFetch(newCoordinate: coordinate, prevCoordinate: lastPartnerCoordinate, lastFetch: lastPartnerFetchAt, hasValue: partnerCurrent != nil, force: force) else {
            return
        }
        let requestID = UUID()
        partnerRequestID = requestID
        partnerPendingCoordinate = coordinate
        if let snap = await fetchSnapshot(for: coordinate, fallbackPlaceName: fallbackPlaceName) {
            guard partnerRequestID == requestID else { return }
            self.partnerCurrent = snap
            self.lastPartnerFetchAt = Date()
            self.lastPartnerCoordinate = coordinate
        }
        if partnerRequestID == requestID { partnerPendingCoordinate = nil }
        #endif
    }

    private func shouldFetch(
        newCoordinate: CLLocationCoordinate2D,
        prevCoordinate: CLLocationCoordinate2D?,
        lastFetch: Date?,
        hasValue: Bool,
        force: Bool
    ) -> Bool {
        if force || !hasValue { return true }
        let movedFar: Bool = {
            guard let prev = prevCoordinate else { return true }
            let a = CLLocation(latitude: prev.latitude, longitude: prev.longitude)
            let b = CLLocation(latitude: newCoordinate.latitude, longitude: newCoordinate.longitude)
            return a.distance(from: b) > 500
        }()
        if movedFar { return true }
        if let last = lastFetch, Date().timeIntervalSince(last) >= 10 * 60 { return true }
        return false
    }

    private func fetchSnapshot(for coordinate: CLLocationCoordinate2D, fallbackPlaceName: String?) async -> WeatherSnapshot? {
        // Use exact 4-decimal GPS coordinate (~11m precision) — never fake or hardcode any city/weather
        let latStr = String(format: "%.4f", coordinate.latitude)
        let lonStr = String(format: "%.4f", coordinate.longitude)
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(latStr)&longitude=\(lonStr)&current=temperature_2m,weather_code,is_day&timezone=auto") else {
            return nil
        }

        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = 8
            req.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return nil }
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
            let geocodedPlace = await reverseGeocodeCity(coordinate: coordinate)
            let cleanFallback = fallbackPlaceName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedPlace = (geocodedPlace?.isEmpty == false) ? geocodedPlace : (cleanFallback?.isEmpty == false ? cleanFallback : nil)
            return WeatherSnapshot(
                temperatureC: Int(decoded.current.temperature_2m.rounded()),
                descriptionVi: mapped.label,
                symbolName: mapped.symbol,
                placeName: resolvedPlace,
                fetchedAt: Date(),
                latitude: coordinate.latitude,
                longitude: coordinate.longitude
            )
        } catch {
            return nil
        }
    }

    private func reverseGeocodeCity(coordinate: CLLocationCoordinate2D) async -> String? {
        let geocoder = CLGeocoder()
        let loc = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let viLocale = Locale(identifier: "vi_VN")
        guard let placemarks = try? await geocoder.reverseGeocodeLocation(loc, preferredLocale: viLocale),
              let p = placemarks.first else { return nil }
        let district = p.subAdministrativeArea ?? p.subLocality
        let city = p.locality ?? p.administrativeArea
        if let d = district, let c = city, !d.isEmpty, !c.isEmpty, d.lowercased() != c.lowercased() {
            return "\(d), \(c)"
        }
        return city ?? district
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
