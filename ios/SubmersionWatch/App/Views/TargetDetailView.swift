import SwiftUI

/// One target: an arrow that points at it as the diver turns, its bearing
/// and distance, and the button that sets its bearing on the compass.
struct TargetDetailView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var location: LocationProvider
    @Environment(\.dismiss) private var dismiss
    let target: Target

    var body: some View {
        let here = location.freshFix()?.point
        let bearing = here.flatMap { model.magneticBearing(to: target, from: $0) }
            ?? target.magneticBearing
        VStack(spacing: 4) {
            if let bearing {
                // The arrow needs a heading the compass trusts. Without one
                // it would point straight ahead, or somewhere a magnet near
                // the watch chose; the bearing below is still good.
                if let turn = Targets.arrowTurn(toward: bearing, heading: location.heading) {
                    Image(systemName: "location.north.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(.teal)
                        .rotationEffect(.degrees(turn))
                } else {
                    Label(
                        location.heading == nil ? L.noHeading : L.compassUnreliable,
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.caption2)
                    .foregroundStyle(.yellow)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
                Text(L.degrees(bearing))
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(distanceText(from: here))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button(L.holdThisBearing) {
                    model.setBearing = Bearings.wholeDegrees(bearing)
                    dismiss()
                }
                .buttonStyle(ActionButtonStyle())
            } else if here != nil, target.point != nil {
                // The place is known but the declination is not, so there
                // is no magnetic bearing to it: the distance alone.
                Text(distanceText(from: here))
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(L.noHeading)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text(L.noPosition)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(target.title)
    }

    private func distanceText(from here: GeoPoint?) -> String {
        guard let here, let point = target.point else { return L.toShore }
        let distance = DistanceDisplay.text(
            meters: Bearings.distanceMeters(from: here, to: point), unit: model.distanceUnit)
        return "\(distance.value) \(L.unit(distance.unit))"
    }
}
