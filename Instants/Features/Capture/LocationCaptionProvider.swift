import CoreLocation
import InstantsKit

/// One-shot "where am I" for the Location caption: asks for when-in-use
/// permission the first time, takes a single coarse fix, and turns it into
/// a short place name ("Kadıköy, İstanbul"). Only that text is ever
/// posted — never coordinates.
@MainActor
final class LocationCaptionProvider: NSObject, CLLocationManagerDelegate {
    enum Failure: Error {
        case denied
        case unavailable
    }

    private let manager = CLLocationManager()
    private var authorizationContinuation: CheckedContinuation<CLAuthorizationStatus, Never>?
    private var locationContinuation: CheckedContinuation<CLLocation?, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func currentPlaceName() async throws -> String {
        var status = manager.authorizationStatus
        if status == .notDetermined {
            status = await withCheckedContinuation { continuation in
                authorizationContinuation = continuation
                manager.requestWhenInUseAuthorization()
            }
        }
        guard status == .authorizedWhenInUse || status == .authorizedAlways else { throw Failure.denied }

        let location = await withCheckedContinuation { continuation in
            locationContinuation = continuation
            manager.requestLocation()
        }
        guard let location,
              let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first else {
            throw Failure.unavailable
        }
        // Neighbourhood + city when both exist and differ, else whichever
        // is available.
        var parts: [String] = []
        for part in [placemark.subLocality ?? placemark.name, placemark.locality] {
            if let part, !part.isEmpty, !parts.contains(part) { parts.append(part) }
        }
        let name = parts.prefix(2).joined(separator: ", ")
        guard !name.isEmpty else { throw Failure.unavailable }
        return Instant.clampedCaption(name)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        guard status != .notDetermined else { return }
        Task { @MainActor in
            authorizationContinuation?.resume(returning: status)
            authorizationContinuation = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let location = locations.last
        Task { @MainActor in
            locationContinuation?.resume(returning: location)
            locationContinuation = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            locationContinuation?.resume(returning: nil)
            locationContinuation = nil
        }
    }
}
