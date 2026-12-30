import SwiftUI

/// Places and headings to steer for: the entry point, then the nearest
/// sites with their bearing to shore and map points. Surface only, since
/// GPS does not work underwater.
struct TargetsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var location: LocationProvider

    var body: some View {
        NavigationStack {
            Group {
                if let here = location.freshFix()?.point {
                    let targets = model.targets(from: here)
                    if targets.isEmpty {
                        message(L.noTargets, L.noTargetsBody, icon: "mappin.slash")
                    } else {
                        List(targets) { target in
                            NavigationLink {
                                TargetDetailView(target: target)
                            } label: {
                                TargetRow(target: target, here: here)
                            }
                        }
                    }
                } else {
                    message(L.noPosition, L.noPositionBody, icon: "location.slash")
                }
            }
            .navigationTitle(L.targets)
        }
    }

    private func message(_ title: String, _ body: String, icon: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
                .multilineTextAlignment(.center)
            Text(body)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 4)
    }
}

extension Target {
    /// What the target is called on the watch.
    var title: String {
        switch kind {
        case .entryPoint: return L.entryPoint
        case .site, .shoreBearing: return name
        case .feature: return name.isEmpty ? L.feature(type: featureType ?? "") : name
        }
    }

    var icon: String {
        switch kind {
        case .entryPoint: return "figure.open.water.swim"
        case .site: return "mappin"
        case .shoreBearing: return "beach.umbrella"
        case .feature: return "smallcircle.filled.circle"
        }
    }
}

/// One target: its name, and how far and which way it is.
struct TargetRow: View {
    @EnvironmentObject private var model: AppModel
    let target: Target
    let here: GeoPoint

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: target.icon)
                .foregroundStyle(.secondary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 0) {
                Text(target.title)
                    .lineLimit(2)
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var detail: String {
        // No bearing to a place while the declination is unknown: the
        // distance is then shown alone.
        let bearing = model.magneticBearing(to: target, from: here).map(L.degrees)
        guard let point = target.point else {
            return [L.toShore, bearing].compactMap { $0 }.joined(separator: " ")
        }
        let distance = DistanceDisplay.text(
            meters: Bearings.distanceMeters(from: here, to: point), unit: model.distanceUnit)
        let far = "\(distance.value) \(L.unit(distance.unit))"
        return [far, bearing].compactMap { $0 }.joined(separator: "  ")
    }
}
