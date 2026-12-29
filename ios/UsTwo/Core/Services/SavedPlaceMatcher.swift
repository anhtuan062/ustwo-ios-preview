import CoreLocation
import Foundation

/// Matches only a user's own, current, precise location against that user's saved places.
/// Partner matching belongs on the authorized `read_partner_location` RPC.
public enum SavedPlaceMatcher {
    public static func match(
        latitude: Double,
        longitude: Double,
        accuracyMeters: Double?,
        measuredAt: Date?,
        precisionLevel: LocationPrecision?,
        now: Date,
        places: [SavedPlaceItem]
    ) -> String? {
        matchInternal(
            latitude: latitude,
            longitude: longitude,
            accuracyMeters: accuracyMeters,
            measuredAt: measuredAt,
            precisionLevel: precisionLevel,
            now: now,
            places: places,
            requireFresh: true,
            requireEntireAccuracyCircleInsideRadius: true
        )
    }

    /// Indoor-friendly and last-known-safe matcher for Map/publish display:
    /// allows real indoor Wi-Fi GPS fixes (up to 300m accuracy) whose reported coordinate
    /// falls inside the saved place's radius, and preserves the label on last-known fixes.
    public static func matchForDisplay(
        latitude: Double,
        longitude: Double,
        accuracyMeters: Double?,
        measuredAt: Date?,
        precisionLevel: LocationPrecision?,
        now: Date,
        places: [SavedPlaceItem],
        requireFresh: Bool = false
    ) -> String? {
        matchInternal(
            latitude: latitude,
            longitude: longitude,
            accuracyMeters: accuracyMeters,
            measuredAt: measuredAt,
            precisionLevel: precisionLevel,
            now: now,
            places: places,
            requireFresh: requireFresh,
            requireEntireAccuracyCircleInsideRadius: false
        )
    }

    private static func matchInternal(
        latitude: Double,
        longitude: Double,
        accuracyMeters: Double?,
        measuredAt: Date?,
        precisionLevel: LocationPrecision?,
        now: Date,
        places: [SavedPlaceItem],
        requireFresh: Bool,
        requireEntireAccuracyCircleInsideRadius: Bool
    ) -> String? {
        guard latitude.isFinite, (-90...90).contains(latitude),
              longitude.isFinite, (-180...180).contains(longitude),
              let accuracyMeters, accuracyMeters.isFinite, (0...300).contains(accuracyMeters),
              let measuredAt else { return nil }
        let age = now.timeIntervalSince(measuredAt)
        guard age >= -60, (!requireFresh || age <= 30 * 60), precisionLevel == .precise else { return nil }

        let current = CLLocation(latitude: latitude, longitude: longitude)
        let candidates = places.compactMap { place -> (place: SavedPlaceItem, distance: Double)? in
            guard place.latitude.isFinite, (-90...90).contains(place.latitude),
                  place.longitude.isFinite, (-180...180).contains(place.longitude),
                  place.radiusMeters.isFinite, (50...1000).contains(place.radiusMeters),
                  !place.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let center = CLLocation(latitude: place.latitude, longitude: place.longitude)
            let distance = current.distance(from: center)
            let inside = requireEntireAccuracyCircleInsideRadius
                ? (distance + accuracyMeters <= place.radiusMeters)
                : (distance <= place.radiusMeters)
            guard distance.isFinite, inside else { return nil }
            return (place, distance)
        }
        .sorted { lhs, rhs in
            if abs(lhs.distance - rhs.distance) > 0.001 { return lhs.distance < rhs.distance }
            if lhs.place.radiusMeters != rhs.place.radiusMeters { return lhs.place.radiusMeters < rhs.place.radiusMeters }
            return lhs.place.id.uuidString < rhs.place.id.uuidString
        }

        return candidates.first?.place.name
    }
}
