import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/core/deco/entities/tissue_compartment.dart';
import 'package:submersion/features/dive_log/domain/services/esot_history.dart';

/// Static inputs for the current CNS/OTU readout, captured from the diver's
/// most recent dive and the OTU totals around it.
///
/// [CnsOtuLiveService] re-derives the live CNS% from [cnsAtDiveEnd] and
/// [lastDiveEnd] on every UI tick; everything else here is a plain snapshot
/// that only changes when the dive table is written to or a day ends (see
/// `cnsOtuSnapshotProvider`).
class CnsOtuSnapshot {
  /// Which dive this readout is projected from; loaded by the page to render
  /// its hero header.
  final String lastDiveId;

  /// End of the most recent dive as a true instant, not the wall-clock-as-UTC
  /// dive-time frame: recovery runs on elapsed time, and two sets of clock
  /// digits are an hour away from that across a DST change (issue #3960).
  final DateTime lastDiveEnd;

  /// That dive's own O2 exposure. [O2Exposure.cnsEnd] is the CNS% at the
  /// moment the diver surfaced, before any live decay.
  ///
  /// Null when the dive has no profile analysis (a manually logged dive with
  /// no depth samples, or an analysis that failed): its CNS% and OTU are then
  /// unknown, and the readout warns instead of implying "no load".
  final O2Exposure? exposure;

  /// OTU over the run of consecutive diving days the last dive belongs to,
  /// or null when a whole day without a dive has passed since (#5215).
  final OtuRun? otuRun;

  /// The run's last day with a dive, wall-clock-as-UTC midnight; the run
  /// itself is counted up to [computedAt]'s day. Null with no run.
  final DateTime? otuRunLastDay;

  /// When the run was computed, wall-clock-as-UTC.
  final DateTime computedAt;

  /// The last dive's end-of-dive tissue compartments, for projecting live
  /// tissue loading the same way [exposure] projects live CNS%.
  ///
  /// Independent of [exposure]: a gauge-mode dive has an [exposure] (the CNS it
  /// carried in, as a minimum) but no compartments (gas is unknown, see
  /// `ProfileAnalysisService`'s gauge branch), and a rebreather dive with no
  /// recorded gas segments has a real [exposure] (from its loop ppO2 curve)
  /// but withheld tissue loading --
  /// the same "withheld" case the dive detail screen shows elsewhere. Null
  /// whenever the last dive's analysis computed no deco statuses at all.
  final List<TissueCompartment>? endOfDiveCompartments;

  /// The last dive's site conditions, the environment its analysis computed
  /// [endOfDiveCompartments] in. Live tissue loading off-gasses toward THIS
  /// surface's equilibrium: at altitude it sits well below the sea-level
  /// value, so projecting at [DiveEnvironment.standard] would hide real
  /// residual loading. Assumes the diver is still at that surface.
  final DiveEnvironment surfaceEnvironment;

  /// The ESOT status at the end of the last dive (#5254), projected to now by
  /// `CnsOtuLiveService.currentEsot`. Null when it could not be read.
  final EsotStatus? esot;

  const CnsOtuSnapshot({
    required this.lastDiveId,
    required this.lastDiveEnd,
    required this.exposure,
    required this.otuRun,
    required this.otuRunLastDay,
    required this.computedAt,
    this.endOfDiveCompartments,
    this.surfaceEnvironment = DiveEnvironment.standard,
    this.esot,
  });

  /// Whether the last dive's own CNS% and OTU are known.
  bool get hasProfile => exposure != null;

  double? get cnsAtDiveEnd => exposure?.cnsEnd;

  /// [clearExposure], [clearOtuRun] and [clearEsot] set [exposure], the run
  /// and [esot] to null, which a null argument cannot.
  CnsOtuSnapshot copyWith({
    String? lastDiveId,
    DateTime? lastDiveEnd,
    O2Exposure? exposure,
    bool clearExposure = false,
    OtuRun? otuRun,
    DateTime? otuRunLastDay,
    bool clearOtuRun = false,
    DateTime? computedAt,
    List<TissueCompartment>? endOfDiveCompartments,
    DiveEnvironment? surfaceEnvironment,
    EsotStatus? esot,
    bool clearEsot = false,
  }) {
    return CnsOtuSnapshot(
      lastDiveId: lastDiveId ?? this.lastDiveId,
      lastDiveEnd: lastDiveEnd ?? this.lastDiveEnd,
      exposure: clearExposure ? null : exposure ?? this.exposure,
      otuRun: clearOtuRun ? null : otuRun ?? this.otuRun,
      otuRunLastDay: clearOtuRun ? null : otuRunLastDay ?? this.otuRunLastDay,
      computedAt: computedAt ?? this.computedAt,
      endOfDiveCompartments:
          endOfDiveCompartments ?? this.endOfDiveCompartments,
      surfaceEnvironment: surfaceEnvironment ?? this.surfaceEnvironment,
      esot: clearEsot ? null : esot ?? this.esot,
    );
  }
}
