import CoreLocation
import Foundation

/// The watch's GPS and compass, as the screens need them.
@MainActor
final class LocationProvider: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    /// The newest usable GPS fix. GPS does not work underwater, so this is
    /// from the surface.
    @Published private(set) var fix: Fix?

    /// The newest compass reading, or nil when the watch has none.
    @Published private(set) var heading: HeadingReading?

    /// How far magnetic north lies east of true north here, when the watch
    /// knows both.
    @Published private(set) var declination: Double?

    private let manager = CLLocationManager()

    /// A fix older than this is not offered as "where the watch is".
    static let freshFor: TimeInterval = 120

    /// A fix less sure than this is ignored.
    static let worstAccuracyMeters = 100.0

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.headingFilter = 1
    }

    func start() {
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() {
            manager.startUpdatingHeading()
        }
    }

    /// The current fix if it is recent enough to stand for now.
    func freshFix(now: Date = Date()) -> Fix? {
        guard let fix, now.timeIntervalSince(fix.at) <= Self.freshFor else { return nil }
        return fix
    }

    /// Waits for a fix taken after [after], for at most [timeout] seconds: a
    /// receiver needs time after being underwater.
    func fix(after: Date, timeout: TimeInterval) async -> Fix? {
        // No fix can come without leave to use location: do not wait.
        switch manager.authorizationStatus {
        case .denied, .restricted: return nil
        default: break
        }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let fix, fix.at >= after { return fix }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        return nil
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard
            let location = locations.last,
            location.horizontalAccuracy >= 0,
            location.horizontalAccuracy <= Self.worstAccuracyMeters
        else { return }
        fix = Fix(
            point: GeoPoint(
                lat: location.coordinate.latitude, lon: location.coordinate.longitude),
            accuracyMeters: location.horizontalAccuracy, at: location.timestamp)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let field =
            (newHeading.x * newHeading.x + newHeading.y * newHeading.y
            + newHeading.z * newHeading.z).squareRoot()
        heading = HeadingReading(
            magnetic: newHeading.magneticHeading, accuracyDegrees: newHeading.headingAccuracy,
            fieldMicrotesla: field > 0 ? field : nil)
        // A negative true heading means the watch has no position to work
        // the difference out from.
        declination =
            newHeading.trueHeading >= 0
            ? Bearings.offCourse(heading: newHeading.trueHeading, bearing: newHeading.magneticHeading)
            : declination
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            manager.startUpdatingLocation()
            if CLLocationManager.headingAvailable() { manager.startUpdatingHeading() }
        default:
            break
        }
    }

    #if DEBUG
        func seedForDemo(fix: Fix?, heading: HeadingReading?, declination: Double?) {
            manager.stopUpdatingLocation()
            manager.stopUpdatingHeading()
            self.fix = fix
            self.heading = heading
            self.declination = declination
        }
    #endif
}
