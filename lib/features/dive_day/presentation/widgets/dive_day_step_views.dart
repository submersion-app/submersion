import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_day/domain/dive_day_dives.dart';
import 'package:submersion/features/dive_day/domain/manual_pressure_matcher.dart';
import 'package:submersion/features/dive_day/data/manual_pressure_observation_repository.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/core/utils/elapsed_duration_format.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_day/presentation/providers/dive_day_providers.dart';
import 'package:submersion/features/dive_day/domain/manual_pressure_observation.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_action_button.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_status_line.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/app_date_picker.dart';

/// The height a step needs before its controls can stay put above a list
/// that scrolls on its own (issue #6052). Under it (a phone on its side),
/// or at a large text size, the whole step scrolls instead, so the big
/// buttons keep their size rather than being squeezed.
const double _roomyHeight = 640;

/// The least height the day's list keeps under controls that stay put: a
/// row and the top of the next, so it can be tapped and shows that it
/// scrolls. [_roomyHeight] is only a guess at what the controls need: a
/// lasting notice over the day's summary takes more, and would otherwise
/// leave the list a strip too thin to hit, or push the controls past the
/// bottom of the page.
const double _listMinHeight = 96;

/// A step of the Dive day page: the status line and [controls], then
/// [list] when the day has dives.
///
/// With room to spare the controls stay in view and the list scrolls
/// beneath them. Without it the step scrolls as a whole. Controls that
/// would leave the list less than [_listMinHeight] scroll on their own
/// above it.
class DiveDayStepLayout extends StatelessWidget {
  const DiveDayStepLayout({super.key, required this.controls, this.list});

  final List<Widget> controls;

  /// Builds the day's list, scrolling on its own or laid out in full.
  final Widget Function({required bool scrollable})? list;

  @override
  Widget build(BuildContext context) {
    final list = this.list;
    final top = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: Spacing.s8),
        const DiveDayStatusLine(),
        const SizedBox(height: Spacing.s12),
        for (final (index, control) in controls.indexed) ...[
          if (index > 0) const SizedBox(height: Spacing.s12),
          control,
        ],
        const SizedBox(height: Spacing.s12),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
        final roomy = constraints.maxHeight >= _roomyHeight * scale;
        if (list == null || !roomy) {
          return SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [top, if (list != null) list(scrollable: false)],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // As tall as the controls where they fit, which is the usual
            // case, and nothing scrolls. Where they do not, the list keeps
            // its share and the controls scroll in what is left.
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: constraints.maxHeight - _listMinHeight,
              ),
              child: SingleChildScrollView(primary: false, child: top),
            ),
            Expanded(child: list(scrollable: true)),
          ],
        );
      },
    );
  }
}

/// A lasting notice in a step's controls: an icon and words on the warning
/// colour, never colour alone.
class DiveDayNotice extends StatelessWidget {
  const DiveDayNotice({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final warn = StatusColors.of(context).warn;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: warn.container,
        border: Border.all(color: warn.outline),
        borderRadius: const BorderRadius.all(Radius.circular(Radii.r12)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s12),
        child: Row(
          children: [
            Icon(icon, color: warn.onContainer),
            const SizedBox(width: Spacing.s12),
            Expanded(
              child: Text(
                text,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: warn.onContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The buttons of the plain steps, each under a key of its own.
///
/// Two steps' buttons are the same kind of widget in the same slots, so
/// without a key the framework hands one step's button, with whatever it
/// was doing, to the button the next step draws there: a Save this spot
/// still waiting for its fix when the day ends would leave Start dive day
/// disabled until the fix came or timed out.
enum _StepButton { start, enterWater, saveSpot, end }

/// Ready: nothing recording. One big button starts the day; a smaller one
/// marks a dive anyway, with its time only when there is no position to be
/// had.
class DiveDayReadyControls {
  const DiveDayReadyControls._();

  static List<Widget> build(
    BuildContext context, {
    required Future<void> Function() onStart,
    required Future<void> Function()? onEnterWater,
    required String? notice,
    Widget? summary,
    Future<void> Function()? onRecordPressure,
    Widget? pressureSummary,
  }) {
    final l10n = context.l10n;
    return [
      DiveDayActionButton(
        key: const ValueKey(_StepButton.start),
        label: l10n.diveDay_start,
        icon: Icons.play_arrow,
        onPressed: onStart,
      ),
      if (notice != null) DiveDayNotice(icon: Icons.location_off, text: notice),
      DiveDayActionButton(
        key: const ValueKey(_StepButton.enterWater),
        label: l10n.gpsLogger_enteredWater,
        icon: Icons.scuba_diving,
        primary: false,
        onPressed: onEnterWater,
      ),
      if (onEnterWater == null) const _ChooseDiver(),
      if (onRecordPressure != null)
        DiveDayActionButton(
          label: 'Record pressure',
          icon: Icons.speed,
          primary: false,
          onPressed: onRecordPressure,
        ),
      ?pressureSummary,
      ?summary,
    ];
  }
}

/// Between dives: recording, nobody in the water. The big button goes in;
/// under it, how long since the last surfacing today.
class DiveDayBetweenDivesControls {
  const DiveDayBetweenDivesControls._();

  static List<Widget> build(
    BuildContext context, {
    required Future<void> Function()? onEnterWater,
    required Future<void> Function() onEnd,
    required DateTime? lastSurfacedAt,
    Future<void> Function()? onSaveSpot,
    Future<void> Function()? onRecordPressure,
    Widget? pressureSummary,
  }) {
    final l10n = context.l10n;
    return [
      _EnterWaterButton(
        onPressed: onEnterWater,
        lastSurfacedAt: lastSurfacedAt,
      ),
      if (onEnterWater == null) const _ChooseDiver(),
      if (onSaveSpot != null)
        DiveDayActionButton(
          key: const ValueKey(_StepButton.saveSpot),
          label: l10n.diveDay_saveSpot,
          icon: Icons.add_location_alt,
          primary: false,
          onPressed: onSaveSpot,
        ),
      if (onRecordPressure != null)
        DiveDayActionButton(
          label: 'Record pressure',
          icon: Icons.speed,
          primary: false,
          onPressed: onRecordPressure,
        ),
      ?pressureSummary,
      DiveDayActionButton(
        key: const ValueKey(_StepButton.end),
        label: l10n.diveDay_end,
        icon: Icons.stop,
        primary: false,
        onPressed: onEnd,
      ),
    ];
  }
}

class ManualPressureDaySummary extends ConsumerWidget {
  const ManualPressureDaySummary({super.key, this.day});
  final DateTime? day;

  Future<void> _history(BuildContext context) async {
    final now = DateTime.now();
    final date = await showAppDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(1900),
      lastDate: now,
    );
    if (date == null || !context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) =>
          SingleChildScrollView(child: ManualPressureDaySummary(day: date)),
    );
  }

  Future<void> _review(
    BuildContext context,
    WidgetRef ref,
    ManualPressureObservation reading,
    List<ManualPressureObservation> readings,
  ) async {
    final diverId = ref.read(currentDiverIdProvider);
    if (diverId == null || reading.diverId != diverId) return;
    final units = ref.read(unitFormatterProvider);
    final dives =
        (day == null
                ? ref.read(diveDayDivesProvider)
                : ref.read(pressureReviewDivesProvider(day!)))
            .value ??
        const [];
    final result =
        await showModalBottomSheet<
          ({
            String dive,
            String tank,
            String endpoint,
            String confirmationLabel,
          })
        >(
          context: context,
          useSafeArea: true,
          isScrollControlled: true,
          builder: (context) => ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: Text(units.formatPressure(reading.pressureBar)),
                subtitle: Text(
                  units.formatDateTime(reading.observedAt.toLocal()),
                ),
              ),
              for (final (i, dive) in dives.indexed)
                for (final (j, tank) in dive.tanks.indexed)
                  if (tank.role != TankRole.surfaceSupply &&
                      (reading.diveId == null ||
                          (reading.diveId == dive.id &&
                              reading.tankId == tank.id)))
                    for (final endpoint in ['start', 'end'])
                      Builder(
                        builder: (context) {
                          final start = endpoint == 'start';
                          final existing = start
                              ? tank.startPressure
                              : tank.endPressure;
                          final exit = surfacedAt(dive);
                          final before = i > 0
                              ? surfacedAt(dives[i - 1])
                              : null;
                          final suggested =
                              (reading.tankId == tank.id ||
                                  dive.tanks.length == 1) &&
                              exit != null &&
                              candidatesForBoundary(
                                observations: readings,
                                tankId: tank.id,
                                entry: fromWallClockUtc(
                                  dive.effectiveEntryTime,
                                ),
                                exit: fromWallClockUtc(exit),
                                endpoint: endpoint,
                                previousExit: before == null
                                    ? null
                                    : fromWallClockUtc(before),
                                nextEntry: i + 1 < dives.length
                                    ? fromWallClockUtc(
                                        dives[i + 1].effectiveEntryTime,
                                      )
                                    : null,
                              ).contains(reading);
                          final label = start
                              ? context.l10n.diveLog_tank_label_startPressure
                              : context.l10n.diveLog_tank_label_endPressure;
                          final blocked =
                              existing != null ||
                              tank.hasPressureSeries ||
                              (reading.boundary != null &&
                                  reading.boundary != endpoint);
                          final description =
                              '${day == null ? units.formatTime(dive.effectiveEntryTime) : units.formatDateTime(dive.effectiveEntryTime)} · #${j + 1} ${tank.name ?? tank.role.name} · ${tank.gasMix.name}';
                          return ListTile(
                            title: Text(description),
                            subtitle: Text(
                              existing == null
                                  ? label
                                  : '$label · ${units.formatPressure(existing)}',
                            ),
                            enabled: !blocked,
                            leading: Icon(
                              blocked
                                  ? Icons.lock
                                  : suggested
                                  ? Icons.recommend
                                  : Icons.radio_button_unchecked,
                            ),
                            onTap: blocked
                                ? null
                                : () => Navigator.pop(context, (
                                    confirmationLabel: '$description · $label',
                                    dive: dive.id,
                                    tank: tank.id,
                                    endpoint: endpoint,
                                  )),
                          );
                        },
                      ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(context.l10n.common_action_cancel),
              ),
            ],
          ),
        );
    if (result == null ||
        !context.mounted ||
        ref.read(currentDiverIdProvider) != diverId) {
      return;
    }
    final accept = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(units.formatPressure(reading.pressureBar)),
        content: Text(result.confirmationLabel),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.common_action_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.common_action_save),
          ),
        ],
      ),
    );
    if (accept != true ||
        !context.mounted ||
        ref.read(currentDiverIdProvider) != diverId) {
      return;
    }
    final saved = await ManualPressureObservationRepository().confirm(
      reading: reading,
      diverId: diverId,
      diveId: result.dive,
      tankId: result.tank,
      endpoint: result.endpoint,
    );
    if (!saved && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.diveDay_saveFailed)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final readings =
        (day == null
                ? ref.watch(manualPressureObservationsForDayProvider)
                : ref.watch(pressureHistoryProvider(day!)))
            .value ??
        const <ManualPressureObservation>[];
    final history = TextButton.icon(
      onPressed: () => _history(context),
      icon: const Icon(Icons.history),
      label: const Text('Pressure history'),
    );
    if (readings.isEmpty && day == null) return history;
    final dives =
        (day == null
                ? ref.watch(diveDayDivesProvider)
                : ref.watch(pressureReviewDivesProvider(day!)))
            .value;
    final formatter = ref.watch(unitFormatterProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Spacing.s12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              day == null ? 'Pressure readings' : formatter.formatDate(day!),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (day == null) history,
            if (readings.isEmpty) const Text('No readings'),
            for (final reading in readings)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  reading.assignmentConfirmed
                      ? Icons.check_circle
                      : Icons.speed,
                ),
                onTap:
                    reading.assignmentConfirmed ||
                        !(dives?.any(
                              (d) => d.tanks.any(
                                (t) =>
                                    reading.tankId == null ||
                                    (reading.diveId == d.id &&
                                        reading.tankId == t.id),
                              ),
                            ) ??
                            false)
                    ? null
                    : () => _review(context, ref, reading, readings),
                title: Text(formatter.formatPressure(reading.pressureBar)),
                subtitle: Text(
                  [
                    formatter.formatDateTime(reading.observedAt.toLocal()),
                    if (reading.context.isNotEmpty) reading.context,
                    if (reading.cylinderLabel != null) reading.cylinderLabel!,
                    if (reading.cylinderRole != null) reading.cylinderRole!,
                  ].join(' · '),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ChooseDiver extends StatelessWidget {
  const _ChooseDiver();

  @override
  Widget build(BuildContext context) => Text(
    context.l10n.diveDay_chooseDiver,
    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
    textAlign: TextAlign.center,
  );
}

/// "Entered water", captioned with the surface interval so far. Watches
/// the clock by the minute, so the button is rebuilt once a minute rather
/// than once a second.
class _EnterWaterButton extends ConsumerWidget {
  const _EnterWaterButton({
    required this.onPressed,
    required this.lastSurfacedAt,
  });

  final Future<void> Function()? onPressed;
  final DateTime? lastSurfacedAt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final since = lastSurfacedAt;
    final minutes = since == null
        ? null
        : ref.watch(
            diveDayClockProvider.select((clock) {
              return clock.value?.difference(since).inMinutes;
            }),
          );
    return DiveDayActionButton(
      label: l10n.gpsLogger_enteredWater,
      icon: Icons.scuba_diving,
      caption: minutes == null || minutes < 0
          ? null
          : l10n.diveDay_surfaceInterval(
              formatElapsed(l10n, Duration(minutes: minutes)),
            ),
      onPressed: onPressed,
    );
  }
}

/// In the water: the big Surfaced button, the time since going in, and
/// when the dive started.
class DiveDayInWaterView extends ConsumerWidget {
  const DiveDayInWaterView({
    super.key,
    required this.entry,
    required this.onSurfaced,
  });

  /// When the open dive went in: wall clock flagged UTC, as stored.
  final DateTime entry;
  final Future<void> Function() onSurfaced;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    return DiveDayStepLayout(
      controls: [
        // First, where Entered water was: the next tap lands in the same
        // place, and the running time reads under it.
        DiveDayActionButton(
          label: l10n.gpsLogger_surfaced,
          icon: Icons.arrow_upward,
          onPressed: onSurfaced,
        ),
        Center(child: _Elapsed(since: entry)),
        Text(
          l10n.diveDay_inSince(units.formatTime(entry)),
          style: theme.textTheme.titleMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

/// The running time since [since], to the second: "42:18", then "1:02:03".
class _Elapsed extends ConsumerWidget {
  const _Elapsed({required this.since});

  final DateTime since;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(diveDayClockProvider).value;
    final seconds = now == null
        ? 0
        : math.max(0, now.difference(since).inSeconds);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        formatDiveDayElapsed(Duration(seconds: seconds)),
        style: Theme.of(context).textTheme.displayLarge?.copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// A running time as a stopwatch shows it: minutes and seconds, with the
/// hours in front once there are any.
String formatDiveDayElapsed(Duration elapsed) {
  String two(int n) => n.toString().padLeft(2, '0');
  final hours = elapsed.inHours;
  final minutes = elapsed.inMinutes.remainder(60);
  final seconds = elapsed.inSeconds.remainder(60);
  return hours > 0
      ? '$hours:${two(minutes)}:${two(seconds)}'
      : '${two(minutes)}:${two(seconds)}';
}
