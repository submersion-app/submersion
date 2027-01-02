import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/screen_awake.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_day/domain/dive_day_dives.dart';
import 'package:submersion/features/dive_day/domain/dive_day_step.dart';
import 'package:submersion/features/dive_day/presentation/debrief/debrief_answers.dart';
import 'package:submersion/features/dive_day/presentation/debrief/dive_debrief_view.dart';
import 'package:submersion/features/dive_day/presentation/manual_pressure_capture.dart';
import 'package:submersion/features/dive_day/presentation/providers/dive_day_providers.dart';
import 'package:submersion/features/dive_day/presentation/save_spot_as_site.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_dives_list.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_step_views.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_tap_guard.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_draft_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/gps_log/presentation/gps_recording_actions.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_log_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The widest the page's content grows: on a tablet or a phone on its side
/// the big buttons stay a reachable size, centred (issue #6052).
const double kDiveDayMaxContentWidth = 560;

/// How long after the last touch the page keeps the screen on. A diver who
/// goes in without tapping Entered water leaves the page on Between dives:
/// without a limit the screen would stay on in the dry bag for the whole
/// dive.
const Duration kDiveDayScreenHold = Duration(minutes: 5);

/// Dive day (issue #6052): one screen for the day at the site, with one big
/// button for the next thing to do.
///
/// The page stores nothing. Its step comes from the recorder, the draft
/// open on this device and the debrief in hand ([diveDayStepProvider]), so
/// a mark made on the lock screen, the Tracks page or another device shows
/// here as if made here.
class DiveDayPage extends ConsumerStatefulWidget {
  const DiveDayPage({super.key});

  @override
  ConsumerState<DiveDayPage> createState() => _DiveDayPageState();
}

class _DiveDayPageState extends ConsumerState<DiveDayPage> {
  final _log = LoggerService.forClass(DiveDayPage);

  /// Why the recording did not start, shown until a start works.
  GpsStartOutcome? _startProblem;

  /// The screen held on, while the step calls for it and the page was
  /// touched in the last [kDiveDayScreenHold].
  ScreenAwakeHold? _screenHold;
  Timer? _untouched;
  bool _touchedLately = true;

  /// Whether the page is the one in view, not under a page it opened (a
  /// dive, the dive computers, the new site).
  bool _showing = true;

  @override
  void initState() {
    super.initState();
    // Both feed the same question, and either may settle last: the dives
    // table ticks both at once after a lock screen Surfaced.
    ref.listenManual(
      diveDayDivesProvider,
      (_, _) => _afterBuild(_openOwedDebrief),
      fireImmediately: true,
    );
    ref.listenManual(markingDraftProvider, (_, next) {
      // While it re-reads, the provider still carries the draft it had: the
      // one Surfaced just closed. Only a settled answer says who is in.
      if (next.isLoading) return;
      _afterBuild(() {
        if (next.value != null) {
          // Someone went in (a lock screen tap, say) while a debrief was
          // showing: the dive in the water comes first.
          ref.read(openDebriefProvider.notifier).close();
        } else {
          _openOwedDebrief();
        }
      });
    }, fireImmediately: true);
    ref.listenManual(
      diveDayStepProvider,
      (_, step) => _holdScreenFor(step),
      fireImmediately: true,
    );
    _restartUntouched();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A page pushed over this one switches its tickers off: the screen is
    // held only while this page is the one showing.
    final showing = TickerMode.valuesOf(context).enabled;
    if (showing == _showing) return;
    _showing = showing;
    _holdScreenFor(ref.read(diveDayStepProvider));
  }

  @override
  void dispose() {
    _untouched?.cancel();
    _screenHold?.release();
    super.dispose();
  }

  /// The screen stays on between dives and through a debrief, when the
  /// phone is in a hand. Never in the water or before the day starts: a
  /// lock that outlives its use is a flat battery.
  void _holdScreenFor(DiveDayStep step) {
    final wanted =
        _showing &&
        _touchedLately &&
        (step == DiveDayStep.betweenDives || step == DiveDayStep.debrief);
    if (wanted) {
      _screenHold ??= ScreenAwake.acquire();
    } else {
      _screenHold?.release();
      _screenHold = null;
    }
  }

  void _restartUntouched() {
    _untouched?.cancel();
    _untouched = Timer(kDiveDayScreenHold, () {
      _touchedLately = false;
      if (mounted) _holdScreenFor(ref.read(diveDayStepProvider));
    });
  }

  void _touched() {
    _touchedLately = true;
    _restartUntouched();
    _holdScreenFor(ref.read(diveDayStepProvider));
  }

  /// Runs [change] outside the build it may have been raised in: a provider
  /// cannot be changed while the tree is building.
  void _afterBuild(VoidCallback change) {
    Future<void>.microtask(() {
      if (mounted) change();
    });
  }

  /// Opens the debrief of the dive that is owed one, if there is one, and
  /// notes that it was offered.
  void _openOwedDebrief() {
    // While either re-reads it still carries what it had before the mark:
    // the day without the dive that just surfaced would offer the dive
    // before it. Each calls back here when it settles. A day that has not
    // begun to re-read yet (the recording strip's button re-reads the open
    // draft at once) still shows that dive in the water, and
    // [diveOwedDebrief] offers nothing from it.
    final draft = ref.read(markingDraftProvider);
    if (draft.isLoading || !draft.hasValue || draft.value != null) return;
    if (ref.read(openDebriefProvider) != null) return;
    final day = ref.read(diveDayDivesProvider);
    if (day.isLoading) return;
    final dives = day.value;
    if (dives == null) return;
    final owed = diveOwedDebrief(
      dives,
      offered: ref.read(offeredDebriefsProvider),
    );
    if (owed == null) return;
    _openDebrief(owed.id);
  }

  void _openDebrief(String diveId) {
    ref.read(offeredDebriefsProvider.notifier).add(diveId);
    ref.read(openDebriefProvider.notifier).open(diveId);
  }

  /// Tells the diver that something did not work, in a snack bar.
  void _say(ScaffoldMessengerState messenger, String message) {
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  void _noteStart(GpsStartOutcome outcome) {
    if (!mounted) return;
    setState(() {
      _startProblem = outcome == GpsStartOutcome.started ? null : outcome;
    });
  }

  /// What to tell the diver about a recording that did not start, or null
  /// when it did.
  String? _startNotice(GpsStartOutcome? outcome, AppLocalizations l10n) =>
      switch (outcome) {
        GpsStartOutcome.locationOff => l10n.diveDay_locationOff,
        GpsStartOutcome.permissionDenied => l10n.diveDay_locationDenied,
        GpsStartOutcome.started || null => null,
      };

  /// Starts the day's recording. A start that throws (the track could not
  /// be written, the location plugin refused) says so: the big button would
  /// otherwise come back with nothing to show for the tap.
  Future<void> _start() async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    try {
      _noteStart(await startGpsRecording(ref, l10n));
    } catch (e, stackTrace) {
      _log.error(
        'Failed to start the recording',
        error: e,
        stackTrace: stackTrace,
      );
      _say(messenger, l10n.common_error_tryAgain);
    }
  }

  /// Ends the day's recording. A stop that throws says so, as a start does.
  Future<void> _end() async {
    final failed = context.l10n.common_error_tryAgain;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await stopGpsRecording(context, ref);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to stop the recording',
        error: e,
        stackTrace: stackTrace,
      );
      _say(messenger, failed);
    }
  }

  /// "Entered water" with nothing recording: the recording is tried first,
  /// and the dive is marked either way. A mark that fails says so, as it
  /// does between dives: the page may by then show Between dives, or a
  /// notice that dives are marked with their times only.
  ///
  /// A start that throws says so too, as [_start] does. The dive is marked
  /// by then and the page shows In the water: without a word the diver
  /// would go in believing the day's track was being recorded.
  Future<void> _enterWaterFromReady(String diverId) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    var marked = true;
    try {
      final outcome = await enterWaterStartingRecording(
        ref,
        l10n,
        diverId,
        onMarkFailed: () {
          marked = false;
          _say(messenger, l10n.diveDay_saveFailed);
        },
      );
      _noteStart(outcome);
      // The lasting notice sits on Ready, which a marked dive has just
      // left: said here too, or the diver goes in not knowing the dive
      // has its times only.
      final notice = _startNotice(outcome, l10n);
      if (marked && notice != null) _say(messenger, notice);
      if (marked && notice == null) _offerPressure('start', diverId);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to start the recording',
        error: e,
        stackTrace: stackTrace,
      );
      _say(messenger, l10n.common_error_tryAgain);
    }
  }

  // A non-blocking shortcut. A pressure is never required to mark a dive.
  void _offerPressure(String boundary, String? diverId) {
    if (!mounted ||
        diverId == null ||
        ref.read(currentDiverIdProvider) != diverId) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        persist: false,
        content: Text(
          boundary == 'start'
              ? context.l10n.diveLog_tank_label_startPressure
              : context.l10n.diveLog_tank_label_endPressure,
        ),
        action: SnackBarAction(
          label: 'Record pressure',
          onPressed: () {
            if (mounted && ref.read(currentDiverIdProvider) == diverId) {
              showManualPressureCapture(context, ref, boundary: boundary);
            }
          },
        ),
      ),
    );
  }

  Future<void> _enterWater(String diverId) async {
    final failed = context.l10n.diveDay_saveFailed;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(diveMarkServiceProvider).enteredWater(diverId: diverId);
      _offerPressure('start', diverId);
    } catch (e, stackTrace) {
      _log.error('Failed to mark a dive', error: e, stackTrace: stackTrace);
      _say(messenger, failed);
    }
    _rereadOpenDraft();
  }

  Future<void> _surfaced() async {
    final failed = context.l10n.diveDay_saveFailed;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final dive = await ref.read(diveMarkServiceProvider).surfaced();
      if (dive != null && mounted) {
        _openDebrief(dive.id);
        _offerPressure('end', dive.diverId);
      }
    } catch (e, stackTrace) {
      _log.error(
        'Failed to mark a dive surfaced',
        error: e,
        stackTrace: stackTrace,
      );
      _say(messenger, failed);
    }
    _rereadOpenDraft();
  }

  /// Re-reads the open draft at once after a mark made here, rather than on
  /// the dives table's next tick. A page left while the mark was being
  /// saved has no ref left to ask with, and the tick serves whoever is
  /// still watching.
  void _rereadOpenDraft() {
    if (mounted) ref.invalidate(markingDraftProvider);
  }

  Widget Function({required bool scrollable})? _listBuilder(List<Dive> dives) {
    if (dives.isEmpty) return null;
    return ({required bool scrollable}) => DiveDayDivesList(
      dives: dives,
      scrollable: scrollable,
      onDebrief: (dive) => _openDebrief(dive.id),
      onOpenDive: (dive) => context.push('/dives/${dive.id}'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final step = ref.watch(diveDayStepProvider);
    final diverId = ref.watch(currentDiverIdProvider);
    final dives = ref.watch(diveDayDivesProvider).value ?? const <Dive>[];
    final lastOut = lastSurfaced(dives);

    final Widget body = switch (step) {
      DiveDayStep.inWater => DiveDayInWaterView(
        entry: ref.watch(markingDraftProvider).value!.effectiveEntryTime,
        onSurfaced: _surfaced,
      ),
      DiveDayStep.debrief => DiveDebriefView(
        // A key per dive, so the next dive's debrief starts at its first
        // question rather than where the last one was left.
        key: ValueKey(ref.watch(openDebriefProvider)),
        diveId: ref.watch(openDebriefProvider)!,
        onClose: () => ref.read(openDebriefProvider.notifier).close(),
      ),
      DiveDayStep.betweenDives => DiveDayStepLayout(
        controls: DiveDayBetweenDivesControls.build(
          context,
          onEnterWater: diverId == null ? null : () => _enterWater(diverId),
          onEnd: _end,
          lastSurfacedAt: lastOut == null ? null : surfacedAt(lastOut),
          onSaveSpot: () => saveSpotAsSite(context, ref),
          onRecordPressure: diverId == null
              ? null
              : () => showManualPressureCapture(context, ref),
          pressureSummary: const ManualPressureDaySummary(),
        ),
        list: _listBuilder(dives),
      ),
      DiveDayStep.ready => DiveDayStepLayout(
        controls: DiveDayReadyControls.build(
          context,
          onStart: _start,
          onEnterWater: diverId == null
              ? null
              : () => _enterWaterFromReady(diverId),
          notice: _startNotice(_startProblem, l10n),
          onRecordPressure: diverId == null
              ? null
              : () => showManualPressureCapture(context, ref),
          pressureSummary: const ManualPressureDaySummary(),
          summary: dives.isEmpty
              ? null
              : DiveDaySummaryCard(
                  summary: DiveDaySummary.of(dives),
                  onDownload:
                      ref.watch(deviceCapabilitiesProvider).diveComputerDownload
                      ? () => context.push('/dive-computers')
                      : null,
                ),
        ),
        list: _listBuilder(dives),
      ),
    };

    return Scaffold(
      appBar: AppBar(title: Text(l10n.diveDay_title)),
      body: Listener(
        // Any touch counts, wherever it lands and whatever handles it.
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _touched(),
        child: SafeArea(
          // From the top, in every step: the big button is then in the same
          // place whether or not the day has dives yet.
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: kDiveDayMaxContentWidth,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Spacing.s16),
                // The second half of a double tap must not land on the
                // next step's button, drawn where this one was.
                child: DiveDayTapGuard(token: step, child: body),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
