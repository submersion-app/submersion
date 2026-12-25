import SwiftUI
import WidgetKit

@main
struct SurfaceWidgetsBundle: WidgetBundle {
  var body: some Widget {
    SurfaceStatusWidget()
    SurfaceLiveActivity()
  }
}
