import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/planner/presentation/chart/plan_profile_chart.dart';
import 'package:submersion/features/planner/presentation/chart/plan_rmv_legend.dart';
import 'package:submersion/shared/widgets/shell_chrome_scope.dart';

/// Distraction-free chart view for phones (and anyone who wants it):
/// pushed from the chart's expand button.
///
/// Full screen means the chart owns the display (#5966): while the page is
/// settled on top, and no page covers it, the shell hides its navigation (the hide request the media
/// viewer uses, #1087), and while it is open the system bars go immersive, as
/// on the dive log's full-screen profile (#811). In landscape, where height
/// is what a deco schedule runs short of, the app bar goes too and a back
/// button sits in a narrow column beside the chart rather than over its depth
/// axis.
class PlanChartFullscreenPage extends StatefulWidget {
  const PlanChartFullscreenPage({super.key});

  @override
  State<PlanChartFullscreenPage> createState() =>
      _PlanChartFullscreenPageState();
}

class _PlanChartFullscreenPageState extends State<PlanChartFullscreenPage> {
  /// Cached because dispose cannot look up ancestors. Null when the page sits
  /// outside the shell, where there is no shell chrome to hide.
  ShellChromeController? _shellChrome;

  /// The route's transition, followed so that the shell's chrome is hidden
  /// only while the push has landed and no pop is under way.
  Animation<double>? _routeAnimation;

  /// False while a page pushed above the planner on an outer navigator (the
  /// import wizard a shared file opens, say) covers the chart: its route
  /// stays settled, but that page needs the shell's navigation and insets.
  bool _onstage = true;

  @override
  void initState() {
    super.initState();
    // A no-op on desktop platforms; the page is only reached from the phone
    // layout anyway.
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.immersiveSticky,
      overlays: [],
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shellChrome = ShellChromeScope.maybeOf(context);
    if (!identical(shellChrome, _shellChrome)) {
      _shellChrome?.releaseHidden(this);
      _shellChrome = shellChrome;
    }
    final animation = ModalRoute.of(context)?.animation;
    if (!identical(animation, _routeAnimation)) {
      _routeAnimation?.removeStatusListener(_syncShellChrome);
      _routeAnimation = animation?..addStatusListener(_syncShellChrome);
    }
    // An overlay builds a covered route with tickers off, through every
    // navigator above this one.
    _onstage = TickerMode.valuesOf(context).enabled;
    _syncShellChrome(_routeAnimation?.status ?? AnimationStatus.completed);
  }

  /// Hides the shell's chrome once the push has landed, and gives it back as
  /// soon as a pop or a back swipe starts. Held across the transitions, the
  /// request would lay the canvas beneath out at the chromeless size while it
  /// is still on screen: its bottom bar gone under the incoming chart and
  /// back only after the pop, and on a landscape phone with a rail the canvas
  /// flipped into its wide layout and back. Settled, the chart covers the
  /// canvas, which is then not laid out at all.
  void _syncShellChrome(AnimationStatus status) {
    if (status == AnimationStatus.completed && _onstage) {
      _shellChrome?.requestHidden(this);
    } else {
      _shellChrome?.releaseHidden(this);
    }
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_syncShellChrome);
    _shellChrome?.releaseHidden(this);
    // edgeToEdge alone does nothing below Android 10 (API 29), which would
    // leave Android 8 and 9 in sticky immersive mode for the rest of the
    // app. Showing both overlays first brings their bars back, and
    // edgeToEdge then has the last word wherever it is supported.
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: SystemUiOverlay.values,
    );
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    // One tree shape in both orientations, the chart keyed in its row, so
    // turning the phone keeps the chart's state: a pinned worst-case card,
    // a drag under way, focus.
    return Scaffold(
      appBar: landscape ? null : AppBar(),
      // The hidden shell drops its SafeArea. In portrait the app bar keeps
      // the top clear; the gesture area at the foot still needs keeping free.
      body: SafeArea(
        top: landscape,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (landscape)
              Padding(
                // Directional: right to left, the column sits on the right
                // and its inset belongs between the button and that edge.
                padding: const EdgeInsetsDirectional.only(
                  start: Spacing.s4,
                  top: Spacing.s4,
                ),
                child: IconButton.filledTonal(
                  icon: const BackButtonIcon(),
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  onPressed: () => Navigator.maybePop(context),
                ),
              ),
            const Expanded(
              key: ValueKey('planChartFullscreenChart'),
              child: Padding(
                padding: EdgeInsets.all(Spacing.s8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: PlanProfileChart()),
                    // What the bailout line's colours mean; nothing outside
                    // Bailout.
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        Spacing.s8,
                        Spacing.s4,
                        Spacing.s8,
                        0,
                      ),
                      child: PlanRmvLegend(),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
