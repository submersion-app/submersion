import ActivityKit

/// The Live Activity after a dive (issue #5255). Nothing about it is fixed:
/// a download can move the dive's end, and a new dive replaces it.
@available(iOS 16.2, *)
struct SurfaceActivityAttributes: ActivityAttributes {
  typealias ContentState = SurfacePayload
}
