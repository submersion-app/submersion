import 'package:equatable/equatable.dart';

import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/deco/entities/esot_gas.dart';
import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/core/deco/entities/tissue_compartment.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/esot_history.dart';

/// A logged dive shown before the planned dives of a series (issue #3565).
class SeriesLoggedDive extends Equatable {
  final String id;
  final int? diveNumber;
  final String? name;
  final DateTime start;
  final DateTime end;

  /// [end] as a true instant, for measuring elapsed time against now. [start]
  /// and [end] are clock digits, like the rest of the dive log.
  final DateTime endInstant;

  /// The OTU of this dive alone, for the rolling daily total: 0 for a dive
  /// that ended too long before the followed one to count, and null for one
  /// with no profile to analyse, so a dived dive falls back to its plan.
  final double? otu;

  /// How deep it went; null when not recorded.
  final double? maxDepth;

  /// The ESOT (DMAC 35) of this dive alone, for carrying the dose when the
  /// followed dive's own status cannot be read; null like [otu].
  final double? esot;

  /// What the dive breathed, as its analysis read it: with [esot], so the
  /// fallback keeps a gauge dive's unknown dose and a loop's rebreather
  /// flag. Null like [esot].
  final EsotGas? esotGas;

  const SeriesLoggedDive({
    required this.id,
    this.diveNumber,
    this.name,
    required this.start,
    required this.end,
    required this.endInstant,
    this.otu,
    this.maxDepth,
    this.esot,
    this.esotGas,
  });

  SeriesLoggedDive copyWith({
    String? id,
    int? diveNumber,
    String? name,
    DateTime? start,
    DateTime? end,
    DateTime? endInstant,
    double? otu,
    double? maxDepth,
    double? esot,
    EsotGas? esotGas,
  }) {
    return SeriesLoggedDive(
      id: id ?? this.id,
      diveNumber: diveNumber ?? this.diveNumber,
      name: name ?? this.name,
      start: start ?? this.start,
      end: end ?? this.end,
      endInstant: endInstant ?? this.endInstant,
      otu: otu ?? this.otu,
      maxDepth: maxDepth ?? this.maxDepth,
      esot: esot ?? this.esot,
      esotGas: esotGas ?? this.esotGas,
    );
  }

  @override
  List<Object?> get props => [
    id,
    diveNumber,
    name,
    start,
    end,
    endInstant,
    otu,
    maxDepth,
    esot,
    esotGas,
  ];
}

/// The surface interval between the logged dives [before] and [after], as
/// the series bar and the planner's logged-dive cards show it: none when
/// their logged times overlap. Measured between true instants, as the
/// planned dives' intervals are, so a daylight saving change in between
/// does not add or take away an hour.
Duration loggedSurfaceInterval(
  SeriesLoggedDive before,
  SeriesLoggedDive after,
) {
  final gap = fromWallClockUtc(after.start).difference(before.endInstant);
  return gap.isNegative ? Duration.zero : gap;
}

/// The logged dives a series follows (issue #3565): the followed dive, last,
/// and the dives before it back to the first gap of
/// [followLookback] or more, with what the followed dive leaves behind for
/// the first planned dive.
///
/// Held in memory with the series. A replan of a logged dive keeps its own
/// `sourceDiveId` and never sets this.
class SeriesFollow extends Equatable {
  /// Oldest first; the last is the followed dive.
  final List<SeriesLoggedDive> loggedDives;

  /// The followed dive's end-of-dive compartments; null when it has no
  /// profile to analyse.
  final List<TissueCompartment>? endTissues;

  /// The conditions the followed dive ended [endTissues] in.
  final DiveEnvironment endEnvironment;

  /// The followed dive's end CNS%, residual from the dives before it
  /// included; null when it has no profile to analyse.
  final double? endCns;

  /// The followed dive's tanks as logged, end pressures included.
  final List<DiveTank> endTanks;

  /// The first planned dive's own tank start pressures from before it
  /// followed a dive, keyed by tank id: what Fill fills to, and what the
  /// tanks go back to when the dive is no longer followed. A tank added
  /// since, or one that had no pressure, has no entry.
  final Map<String, double> ownStartPressures;

  /// OTU over the run of consecutive diving days the followed dive ends, on
  /// the calendar day [followed] ended (#5215); null when not known.
  final OtuRun? otuRun;

  /// The followed dive's ESOT (DMAC 35): its own, the dose at its end and the
  /// run of diving days it belongs to (#5254); null when not known.
  final EsotStatus? esotStatus;

  SeriesFollow({
    required this.loggedDives,
    this.endTissues,
    this.endEnvironment = DiveEnvironment.standard,
    this.endCns,
    this.endTanks = const [],
    this.ownStartPressures = const {},
    this.otuRun,
    this.esotStatus,
  }) : assert(loggedDives.isNotEmpty);

  SeriesLoggedDive get followed => loggedDives.last;

  SeriesFollow copyWith({
    List<SeriesLoggedDive>? loggedDives,
    List<TissueCompartment>? endTissues,
    bool clearEndTissues = false,
    DiveEnvironment? endEnvironment,
    double? endCns,
    List<DiveTank>? endTanks,
    Map<String, double>? ownStartPressures,
    OtuRun? otuRun,
    EsotStatus? esotStatus,
  }) {
    return SeriesFollow(
      loggedDives: loggedDives ?? this.loggedDives,
      endTissues: clearEndTissues ? null : (endTissues ?? this.endTissues),
      endEnvironment: endEnvironment ?? this.endEnvironment,
      endCns: endCns ?? this.endCns,
      endTanks: endTanks ?? this.endTanks,
      ownStartPressures: ownStartPressures ?? this.ownStartPressures,
      otuRun: otuRun ?? this.otuRun,
      esotStatus: esotStatus ?? this.esotStatus,
    );
  }

  @override
  List<Object?> get props => [
    loggedDives,
    endTissues,
    endEnvironment,
    endCns,
    endTanks,
    ownStartPressures,
    otuRun,
    esotStatus,
  ];
}

/// How far back a followed dive's earlier dives are shown: back to the first
/// gap this long, the window the dive log uses for residual tissue.
const followLookback = Duration(hours: 48);
