import Foundation
import CoreLocation

enum LocationProviderError: LocalizedError {
    case denied
    case restricted
    case timedOut
    case busy
    case unavailable(String)

    var errorDescription: String? {
        switch self {
        case .denied:
            return "Location access was denied. Allow MacWallpaper in System Settings > Privacy & Security > Location Services, or pick a city instead."
        case .restricted:
            return "Location access is restricted on this Mac. Pick a city instead."
        case .timedOut:
            return "Your location could not be determined in time. Pick a city instead."
        case .busy:
            return "A location request is already in progress."
        case .unavailable(let reason):
            return "Your location is unavailable (\(reason)). Pick a city instead."
        }
    }
}

/// One-shot CoreLocation lookup. Only call from an explicit user action (e.g. a "Use My Location" button).
@MainActor
final class LocationProvider: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var isLocating = false

    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<GeoLocation, Error>?
    private var awaitingAuthorization = false
    private var timeoutWork: DispatchWorkItem?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func requestOnce() async throws -> GeoLocation {
        if continuation != nil { throw LocationProviderError.busy }
        switch manager.authorizationStatus {
        case .denied: throw LocationProviderError.denied
        case .restricted: throw LocationProviderError.restricted
        default: break
        }
        isLocating = true
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<GeoLocation, Error>) in
            self.continuation = cont
            self.armTimeout()
            if self.manager.authorizationStatus == .notDetermined {
                self.awaitingAuthorization = true
                self.manager.requestWhenInUseAuthorization()
            } else {
                self.manager.requestLocation()
            }
        }
    }

    private func armTimeout() {
        timeoutWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.finish(.failure(LocationProviderError.timedOut)) }
        }
        timeoutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 45, execute: work)
    }

    private func finish(_ result: Result<GeoLocation, Error>) {
        timeoutWork?.cancel()
        timeoutWork = nil
        awaitingAuthorization = false
        isLocating = false
        guard let cont = continuation else { return }
        continuation = nil
        cont.resume(with: result)
    }

    private func handleAuthorization(_ status: CLAuthorizationStatus) {
        guard continuation != nil, awaitingAuthorization else { return }
        switch status {
        case .authorizedAlways, .authorizedWhenInUse:
            awaitingAuthorization = false
            manager.requestLocation()
        case .denied:
            finish(.failure(LocationProviderError.denied))
        case .restricted:
            finish(.failure(LocationProviderError.restricted))
        default:
            break
        }
    }

    private func handleLocation(latitude: Double, longitude: Double) {
        var name: String? = "Current Location"
        if let near = CityDatabase.nearest(latitude: latitude, longitude: longitude), near.kilometres < 150 {
            name = "Near \(near.city.name)"
        }
        finish(.success(GeoLocation(latitude: latitude, longitude: longitude, name: name)))
    }

    private func handleFailure(code: Int, message: String) {
        if code == CLError.denied.rawValue {
            finish(.failure(LocationProviderError.denied))
        } else {
            finish(.failure(LocationProviderError.unavailable(message)))
        }
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.handleAuthorization(status) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        let lat = loc.coordinate.latitude
        let lon = loc.coordinate.longitude
        Task { @MainActor in self.handleLocation(latitude: lat, longitude: lon) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let code = (error as NSError).code
        let message = error.localizedDescription
        Task { @MainActor in self.handleFailure(code: code, message: message) }
    }
}
