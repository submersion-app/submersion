import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/planner/presentation/chart/plan_profile_chart.dart';
import 'package:submersion/shared/widgets/shell_chrome_scope.dart';

/// Distraction-free chart view for phones (and anyone who wants it):
/// pushed from the chart's expand button.
///
/// Full screen means the chart owns the display (#5966): while the page is
/// open the shell hides its navigation (the hide request the media viewer
/// uses, #1087) and the system bars go immersive, as on the dive log's
/// full-screen profile (#811). In landscape, where height is what a deco
/// schedule runs short of, the app bar goes too and a back button sits in a
/// narrow column beside the chart rather than over its depth axis.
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
      _shellChrome = shellChrome?..requestHidden(this);
    }
  }

  @override
  void dispose() {
    _shellChrome?.releaseHidden(this);
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.edgeToEdge,
      overlays: SystemUiOverlay.values,
    );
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
                padding: const EdgeInsets.only(
                  left: Spacing.s4,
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
                child: PlanProfileChart(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
