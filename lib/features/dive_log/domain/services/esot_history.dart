import 'package:equatable/equatable.dart';

import 'package:submersion/core/deco/entities/esot_dose.dart';
import 'package:submersion/core/deco/entities/esot_gas.dart';
import 'package:submersion/core/deco/entities/esot_run.dart';
import 'package:submersion/features/dive_log/domain/services/diving_day_run.dart';

/// How far back the ESOT chain and run are read. Far enough to count eight
/// diving days with single rest days between them; a chain still going at the
/// start of the window is read as a minimum.
const Duration esotLookback = Duration(days: 30);

/// One dive as the ESOT history reads it. Times are wall-clock-as-UTC.
///
/// A dive with no profile has [esot] 0 and the gas its log records: it stays
/// in the chain (its runtime counts toward the exposure hours), and counts as
/// a diving day unless it was open-circuit air.
class EsotDive {
  final String id;
  final DateTime entry;
  final DateTime exit;

  /// This dive's own ESOT.
  final double esot;

  /// What the dive breathed.
  final EsotGas gas;

  const EsotDive({
    required this.id,
    required this.entry,
    required this.exit,
    required this.esot,
    required this.gas,
  });
}

/// A dive's ESOT with what its chain carried in and out, and the run of
/// diving days it belongs to.
class EsotStatus extends Equatable {
  /// The dive's own ESOT (0 for a reading taken between dives).
  final double esot;

  /// The dose carried into the dive.
  final EsotDose start;

  /// The dose at the end of the dive, [start] plus [esot].
  final EsotDose end;

  /// The run of diving days, read for the dive's last day.
  final EsotRun run;

  /// The counted diving days in [run] the dive is on: 1 for a dive that is
  /// not open-circuit air (even when an earlier dive already counted its
  /// day), 2 for one across midnight, 0 for an air dive.
  final int diveDays;

  const EsotStatus({
    required this.esot,
    required this.start,
    required this.end,
    required this.run,
    this.diveDays = 0,
  });

  @override
  List<Object?> get props => [esot, start, end, run, diveDays];
}

/// The ESOT status of the dive [diveId] among [dives], which hold every dive
/// of the diver from [windowStart] to the dive. Null if [diveId] is not there.
EsotStatus? esotStatusFor({
  required List<EsotDive> dives,
  required String diveId,
  required DateTime windowStart,
}) {
  EsotStatus? found;
  _fold(
    dives: dives,
    windowStart: windowStart,
    onDive: (dive, status) {
      if (dive.id != diveId) return false;
      found = status;
      return true;
    },
  );
  return found;
}

/// One oldest-first pass over [dives]. [onDive] sees each dive's status and
/// returns true to stop.
void _fold({
  required List<EsotDive> dives,
  required DateTime windowStart,
  required bool Function(EsotDive dive, EsotStatus status) onDive,
}) {
  final sorted = [...dives]..sort((a, b) => a.entry.compareTo(b.entry));
  var dose = EsotDose.zero;
  var run = EsotRun.empty;
  DateTime? lastExit;

  for (final dive in sorted) {
    final previousExit = lastExit;
    final EsotDose start;
    if (previousExit == null) {
      // Nothing before the window is read, so a dive close to its start may
      // carry a dose this pass never saw.
      final reachesWindowStart =
          dive.entry.difference(windowStart) < EsotDose.resetInterval;
      start = reachesWindowStart
          ? EsotDose.zero.copyWith(isMinimum: true)
          : EsotDose.zero;
    } else {
      start = dose.afterInterval(dive.entry.difference(previousExit));
    }

    final exit = dive.exit.isAfter(dive.entry) ? dive.exit : dive.entry;
    final end = start.plusDive(
      esot: dive.esot,
      exposure: exit.difference(dive.entry),
      unknownDose: dive.gas == EsotGas.unknown,
      rebreather: dive.gas == EsotGas.rebreather,
    );

    final lastDay = lastDayOfDive(dive.entry, exit);
    final entryDay = DateTime.utc(
      dive.entry.year,
      dive.entry.month,
      dive.entry.day,
    );
    for (
      var day = entryDay;
      !day.isAfter(lastDay);
      day = DateTime.utc(day.year, day.month, day.day + 1)
    ) {
      run = run.withDive(
        day: day,
        counted: dive.gas.countsAsDivingDay,
        endDose: end.dose,
        rebreather: dive.gas == EsotGas.rebreather,
      );
    }

    dose = end;
    lastExit = previousExit == null || exit.isAfter(previousExit)
        ? exit
        : previousExit;

    final status = EsotStatus(
      esot: dive.esot,
      start: start,
      end: end,
      run: run,
      diveDays: dive.gas.countsAsDivingDay
          ? run.countedDays
                .where(
                  (day) => !day.isBefore(entryDay) && !day.isAfter(lastDay),
                )
                .length
          : 0,
    );
    if (onDive(dive, status)) return;
  }
}
