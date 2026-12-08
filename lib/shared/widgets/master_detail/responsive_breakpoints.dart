import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Centralized responsive breakpoint constants and helpers for the app.
///
/// Breakpoint hierarchy:
/// - 800px: Desktop mode (NavigationRail replaces bottom nav on all platforms)
/// - 1100px: Master-detail layouts activate (split view with list + detail)
/// - 1200px: Extended NavigationRail with labels
class ResponsiveBreakpoints {
  ResponsiveBreakpoints._();

  /// Width at which the desktop layout activates.
  static const double desktop = 800.0;

  /// Minimum width and height for a navigation rail in an iOS window.
  /// This gives the iPhone Duo's inner display a rail in either orientation
  /// while its outer display keeps the phone layout.
  static const double _iosRailMinExtent = 600.0;

  /// Width at which master-detail layouts activate (split view)
  /// Higher than desktop to ensure detail panes have adequate width
  static const double masterDetail = 1100.0;

  /// Width at which extended mode activates (NavigationRail with labels)
  static const double desktopExtended = 1200.0;

  /// Check if the current screen is desktop width (>=800px).
  static bool isDesktop(BuildContext context) {
    return MediaQuery.of(context).size.width >= desktop;
  }

  /// Whether the shell shows a navigation rail. Also used by its settings.
  static bool usesNavigationRail(BuildContext context, {bool? systemVertical}) {
    if (systemVertical != null) return systemVertical;
    final size = MediaQuery.sizeOf(context);
    return size.width >= desktop ||
        (!kIsWeb &&
            defaultTargetPlatform == TargetPlatform.iOS &&
            size.shortestSide >= _iosRailMinExtent);
  }

  /// Check if the current screen is wide enough for master-detail (>=1100px)
  /// Use for split-view layouts (list + detail pane)
  static bool isMasterDetail(BuildContext context) {
    return MediaQuery.of(context).size.width >= masterDetail;
  }

  /// [isMasterDetail] read once, without making [context] depend on
  /// MediaQuery: for code that decides once rather than builds, such as a
  /// route redirect.
  ///
  /// A redirect runs in the Router's context, and the Router parses its
  /// route again whenever something that context depends on changes. Read
  /// with [isMasterDetail], every change to the window parsed it again, the
  /// on-screen keyboard opening or closing included, and go_router took the
  /// page pushed on top for one being left: an editor asked to discard its
  /// changes, or closed (#5497).
  static bool isMasterDetailOnce(BuildContext context) {
    final media = context.getInheritedWidgetOfExactType<MediaQuery>();
    return (media?.data.size.width ?? 0) >= masterDetail;
  }

  /// Check if the current screen is extended desktop width (>=1200px)
  static bool isDesktopExtended(BuildContext context) {
    return MediaQuery.of(context).size.width >= desktopExtended;
  }

  /// Check if the current screen is mobile width (<800px)
  static bool isMobile(BuildContext context) {
    return MediaQuery.of(context).size.width < desktop;
  }

  /// Get the screen width
  static double screenWidth(BuildContext context) {
    return MediaQuery.of(context).size.width;
  }
}
