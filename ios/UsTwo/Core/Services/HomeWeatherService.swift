import Combine
import CoreLocation
import Foundation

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
public final class HomeWeatherService: ObservableObject {
    @Published public private(set) var current: WeatherSnapshot?
    @Published public private(set) var partnerCurrent: WeatherSnapshot?

    private var lastFetchAt: Date?
    private var lastCoordinate: CLLocationCoordinate2D?
    private var lastPartnerFetchAt: Date?
    private var lastPartnerCoordinate: CLLocationCoordinate2D?
    private var ownRequestID = UUID()
    private var partnerRequestID = UUID()
    private var ownPendingCoordinate: CLLocationCoordinate2D?
    private var partnerPendingCoordinate: CLLocationCoordinate2D?

    public init() {}

    public func reset() {
        current = nil
        partnerCurrent = nil
        lastFetchAt = nil
        lastCoordinate = nil
        lastPartnerFetchAt = nil
        lastPartnerCoordinate = nil
        ownRequestID = UUID()
        partnerRequestID = UUID()
        ownPendingCoordinate = nil
        partnerPendingCoordinate = nil
    }

    public func refreshIfNeeded(coordinate: CLLocationCoordinate2D?, force: Bool = false) async {
        guard let coordinate else {
            current = nil
            lastCoordinate = nil
            lastFetchAt = nil
            ownRequestID = UUID()
            ownPendingCoordinate = nil
            return
        }
        guard coordinate.latitude.isFinite, coordinate.longitude.isFinite,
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
    }

    public func refreshPartnerIfNeeded(
        coordinate: CLLocationCoordinate2D?,
        fallbackPlaceName: String? = nil,
        force: Bool = false
    ) async {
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
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(latStr)&longitude=\(lonStr)&current=temperature_2m,weather_code,is_day&daily=sunrise,sunset&forecast_days=1&timezone=auto") else {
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
                    let time: String?
                }
                struct Daily: Decodable {
                    let sunrise: [String]?
                    let sunset: [String]?
                }
                let current: Current
                let daily: Daily?
            }
            let decoded = try JSONDecoder().decode(APIRes.self, from: data)
            let isDay = (decoded.current.is_day ?? 1) == 1
            let mapped = Self.weatherPresentation(
                for: decoded.current.weather_code,
                isDay: isDay,
                localMinutes: Self.localMinutes(fromProviderTime: decoded.current.time),
                sunriseMinutes: Self.localMinutes(fromProviderTime: decoded.daily?.sunrise?.first),
                sunsetMinutes: Self.localMinutes(fromProviderTime: decoded.daily?.sunset?.first)
            )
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

    private enum LightPhase: Equatable {
        case dawn
        case day
        case dusk
        case night
    }

    private static func localMinutes(fromProviderTime value: String?) -> Int? {
        guard let value, let separator = value.lastIndex(of: "T") else { return nil }
        let time = value[value.index(after: separator)...]
        let components = time.split(separator: ":")
        guard components.count >= 2,
              let hour = Int(components[0]), (0..<24).contains(hour),
              let minute = Int(components[1]), (0..<60).contains(minute) else { return nil }
        return hour * 60 + minute
    }

    private static func weatherPresentation(
        for code: Int,
        isDay: Bool,
        localMinutes: Int?,
        sunriseMinutes: Int?,
        sunsetMinutes: Int?
    ) -> (label: String, symbol: String) {
        // Use Open-Meteo's local sunrise/sunset values when available. A short twilight
        // window keeps late-afternoon clear weather from becoming "night" at sunset.
        let phase: LightPhase = {
            guard let localMinutes, let sunriseMinutes, let sunsetMinutes, sunriseMinutes < sunsetMinutes else {
                return isDay ? .day : .night
            }
            if localMinutes < sunriseMinutes - 30 { return .night }
            if localMinutes < sunriseMinutes + 30 { return .dawn }
            if localMinutes <= sunsetMinutes - 30 { return .day }
            if localMinutes <= sunsetMinutes + 60 { return .dusk }
            return .night
        }()
        let clearSymbol: String = {
            switch phase {
            case .dawn: return "sunrise.fill"
            case .day: return "sun.max.fill"
            case .dusk: return "sunset.fill"
            case .night: return "moon.stars.fill"
            }
        }()
        let partlyCloudySymbol: String = phase == .night ? "cloud.moon.fill" : "cloud.sun.fill"

        switch code {
        case 0:
            return ("Trời quang", clearSymbol)
        case 1:
            return ("Ít mây", partlyCloudySymbol)
        case 2:
            return ("Mây rải rác", partlyCloudySymbol)
        case 3:
            return ("Nhiều mây", "cloud.fill")
        case 45, 48:
            return ("Có sương", "cloud.fog.fill")
        case 51...57:
            return ("Mưa phùn", "cloud.drizzle.fill")
        case 61...65, 80...82:
            return ("Có mưa", "cloud.rain.fill")
        case 66...67:
            return ("Mưa lạnh", "cloud.sleet.fill")
        case 71...77, 85...86:
            return ("Có tuyết", "cloud.snow.fill")
        case 95...99:
            return ("Mưa giông", "cloud.bolt.rain.fill")
        default:
            return ("Chưa rõ", "questionmark.circle")
        }
    }
}
