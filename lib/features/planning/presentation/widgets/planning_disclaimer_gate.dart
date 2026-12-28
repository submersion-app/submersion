import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/problem_report/presentation/open_problem_report.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Wraps every route under /planning (installed by a ShellRoute in
/// app_router.dart, so a deep link straight to a leaf tool is covered too),
/// and every planning tool opened as a nav shortcut (installed by
/// `navShortcutRoute` in nav_shortcut_pages.dart, #2936) or by a tap on the
/// iOS widget (the 'noFlyLink' route, #5255), so that each diver
/// confirms the planning safety disclaimer once before using any tool there
/// (issue #3120). Non-dismissible: there is no way to
/// reach the tools without confirming.
///
/// The confirmation is stored per diver in
/// [AppSettings.hasAcceptedPlanningDisclaimer].
class PlanningDisclaimerGate extends ConsumerStatefulWidget {
  const PlanningDisclaimerGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<PlanningDisclaimerGate> createState() =>
      _PlanningDisclaimerGateState();
}

class _PlanningDisclaimerGateState
    extends ConsumerState<PlanningDisclaimerGate> {
  // Guards against showing the dialog a second time while one check is
  // already in flight or its dialog is already up. Not a one-shot latch:
  // cleared once that dialog resolves, so a later diver switch (the
  // switcher opens over this gate rather than replacing it, so this State
  // survives it) can still raise the dialog again for a diver who has not
  // confirmed it.
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _checkDisclaimer();
  }

  @override
  Widget build(BuildContext context) {
    // The diver switcher opens over Planning/Gas Calculators rather than
    // replacing them, so this State survives a switch; re-check whenever
    // the active diver changes instead of only once at mount.
    ref.listen(currentDiverIdProvider, (_, _) => _checkDisclaimer());
    return widget.child;
  }

  /// Waits for the active diver's settings to load before deciding: at
  /// startup, or right after a diver switch, [settingsProvider] briefly
  /// holds the previous or placeholder defaults
  /// (hasAcceptedPlanningDisclaimer: false), and showing the dialog on that
  /// would flash it for a diver who already confirmed it.
  Future<void> _checkDisclaimer() async {
    if (_checking) return;
    _checking = true;
    try {
      await ref.read(settingsProvider.notifier).settingsLoaded;
    } catch (_) {
      // Already logged by the notifier; proceed on whatever state holds.
    }
    if (!mounted) return;
    if (ref.read(settingsProvider).hasAcceptedPlanningDisclaimer) {
      _checking = false;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted) await _showDialog();
      _checking = false;
    });
  }

  Future<void> _showDialog() {
    // Read up front: the dialog sits on the root navigator and can outlive
    // this gate (a deep link replacing /planning while it is up), and a
    // disposed gate's ref throws, which would leave this non-dismissible
    // dialog on screen for good.
    final settings = ref.read(settingsProvider.notifier);
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        // Non-dismissible: the system back gesture must not be a way around
        // confirming, same as tapping the barrier is not.
        canPop: false,
        child: AlertDialog(
          // Without a cap the dialog sizes to its text, so on a wide window
          // the body ran into very long lines (#3392). Phones are already
          // narrower than this; 280 keeps the stock minimum.
          constraints: const BoxConstraints(minWidth: 280, maxWidth: 480),
          title: Text(context.l10n.planning_disclaimer_dialog_title),
          content: Text(context.l10n.planning_disclaimer_dialog_body),
          actions: [
            // Its own ref, because this dialog can outlive the gate.
            Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => openProblemReport(context, ref),
                child: Text(watchReportProblemLabel(context, ref)),
              ),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(context).pop();
                settings.acceptPlanningDisclaimer();
              },
              child: Text(context.l10n.planning_disclaimer_dialog_confirm),
            ),
          ],
        ),
      ),
    );
  }
}
