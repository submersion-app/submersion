import 'package:equatable/equatable.dart';

import 'package:submersion/features/equipment/domain/entities/overdue_service_entry.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_checklist_template.dart';
import 'package:submersion/features/pre_dive/domain/services/cell_linearity.dart';

/// Lifecycle of a pre-dive checklist run.
enum PreDiveSessionStatus {
  inProgress,
  completed,
  aborted;

  static PreDiveSessionStatus parse(String raw) =>
      PreDiveSessionStatus.values.firstWhere(
        (e) => e.name == raw,
        orElse: () => PreDiveSessionStatus.inProgress,
      );
}

/// Outcome state of a single item during a run.
enum PreDiveItemState {
  pending,
  done,
  skipped,
  flagged;

  static PreDiveItemState parse(String raw) => PreDiveItemState.values
      .firstWhere((e) => e.name == raw, orElse: () => PreDiveItemState.pending);
}

/// Item tallies for one session, aggregated in SQL so a list of sessions can
/// render progress and flag badges without loading every item row.
class PreDiveSessionStats extends Equatable {
  final int total;
  final int resolved;
  final int flagged;

  const PreDiveSessionStats({
    this.total = 0,
    this.resolved = 0,
    this.flagged = 0,
  });

  bool get hasFlagged => flagged > 0;

  @override
  List<Object?> get props => [total, resolved, flagged];
}

/// A pre-dive checklist run. Completed/aborted sessions are immutable.
class PreDiveSession extends Equatable {
  final String id;
  final String? diverId;
  final String? templateId;
  final String templateName;
  final bool strictOrder;
  final String? diveId;
  final String? tripId;
  final DateTime startedAt;
  final DateTime? completedAt;
  final PreDiveSessionStatus status;
  final String? equipmentSetId;
  final String? equipmentSetName;
  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  const PreDiveSession({
    required this.id,
    this.diverId,
    this.templateId,
    required this.templateName,
    this.strictOrder = false,
    this.diveId,
    this.tripId,
    required this.startedAt,
    this.completedAt,
    this.status = PreDiveSessionStatus.inProgress,
    this.equipmentSetId,
    this.equipmentSetName,
    this.notes = '',
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isLocked => status != PreDiveSessionStatus.inProgress;

  PreDiveSession copyWith({
    String? id,
    Object? diverId = _undefined,
    Object? templateId = _undefined,
    String? templateName,
    bool? strictOrder,
    Object? diveId = _undefined,
    Object? tripId = _undefined,
    DateTime? startedAt,
    Object? completedAt = _undefined,
    PreDiveSessionStatus? status,
    Object? equipmentSetId = _undefined,
    Object? equipmentSetName = _undefined,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return PreDiveSession(
      id: id ?? this.id,
      diverId: diverId == _undefined ? this.diverId : diverId as String?,
      templateId: templateId == _undefined
          ? this.templateId
          : templateId as String?,
      templateName: templateName ?? this.templateName,
      strictOrder: strictOrder ?? this.strictOrder,
      diveId: diveId == _undefined ? this.diveId : diveId as String?,
      tripId: tripId == _undefined ? this.tripId : tripId as String?,
      startedAt: startedAt ?? this.startedAt,
      completedAt: completedAt == _undefined
          ? this.completedAt
          : completedAt as DateTime?,
      status: status ?? this.status,
      equipmentSetId: equipmentSetId == _undefined
          ? this.equipmentSetId
          : equipmentSetId as String?,
      equipmentSetName: equipmentSetName == _undefined
          ? this.equipmentSetName
          : equipmentSetName as String?,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    diverId,
    templateId,
    templateName,
    strictOrder,
    diveId,
    tripId,
    startedAt,
    completedAt,
    status,
    equipmentSetId,
    equipmentSetName,
    notes,
    createdAt,
    updatedAt,
  ];
}

/// A frozen snapshot of a template section, taken at session start (issue
/// #3360). Never managed: a session is an immutable audit record once
/// started (repository-enforced), so this exists only to group items the
/// same way the template did, not to be renamed, reordered or deleted.
/// Deliberately its own table rather than a reference to the *template's*
/// section: a later edit or deletion of that section must not alter a past
/// session's shape.
class PreDiveSessionSection extends Equatable {
  final String id;
  final String sessionId;
  final String title;
  final int sortOrder;
  final DateTime createdAt;
  final DateTime updatedAt;

  const PreDiveSessionSection({
    required this.id,
    required this.sessionId,
    required this.title,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  @override
  List<Object?> get props => [
    id,
    sessionId,
    title,
    sortOrder,
    createdAt,
    updatedAt,
  ];
}

/// Snapshot of one template item plus its run state.
class PreDiveSessionItem extends Equatable {
  final String id;
  final String sessionId;

  /// The session section this item is grouped under, if any (issue #3360).
  /// Replaces the free-text `section` field. Remapped from the template's
  /// section id by SessionItemComposer, same pattern as [sourceItemId].
  final String? sectionId;
  final String title;
  final String notes;
  final int sortOrder;
  final PreDiveItemType itemType;
  final String? valueLabel;
  final String? valueUnit;
  final double? valueMin;
  final double? valueMax;
  final bool isRequired;

  /// Whether this step may be done without its reading although it is
  /// required (issue #6271). Means something only on a required item that
  /// records a number.
  final bool valueOptional;
  final PreDiveItemState state;
  final double? valueNumber;
  final String? valueText;
  final String note;
  final DateTime? completedAt;
  final String? equipmentId;

  /// Snapshot of the linked equipment's overdue-service list, frozen the
  /// moment the diver last moved this item away from pending (done, skipped
  /// or flagged). Null while pending -- the runner UI computes the live
  /// overdue list from [equipmentId] instead -- and cleared back to null on
  /// reset. An empty (non-null) list means "resolved with nothing overdue at
  /// the time", distinct from "never computed" (e.g. rows resolved before
  /// this field existed).
  final List<OverdueServiceEntry>? overdueServices;

  /// For a [PreDiveItemType.cellLinearity] item, the id of the session item
  /// holding this cell's air reading, remapped from the template item id by
  /// SessionItemComposer. Tolerated as dangling.
  final String? sourceItemId;

  /// The air millivolts, frozen the moment the diver resolved this item.
  ///
  /// Frozen rather than re-read for the same reason [overdueServices] is: a
  /// completed run is an audit record, and a later correction to the air
  /// reading must not silently rewrite what the diver saw when they made the
  /// call. Cleared back to null on reset.
  final double? sourceValueNumber;

  /// When the diver last answered "Yes, it's done" at a pause re-check
  /// (issue #6075). Read it through [validReconfirmedAt]: an older app
  /// version can re-tick the item without clearing this.
  final DateTime? reconfirmedAt;

  /// When the diver last answered "No, take me back" at a pause re-check.
  /// History rather than state: nothing clears it, so a step that was caught
  /// not done keeps the record after it is ticked again.
  final DateTime? recheckFailedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  const PreDiveSessionItem({
    required this.id,
    required this.sessionId,
    this.sectionId,
    required this.title,
    this.notes = '',
    this.sortOrder = 0,
    this.itemType = PreDiveItemType.check,
    this.valueLabel,
    this.valueUnit,
    this.valueMin,
    this.valueMax,
    this.isRequired = false,
    this.valueOptional = false,
    this.state = PreDiveItemState.pending,
    this.valueNumber,
    this.valueText,
    this.note = '',
    this.completedAt,
    this.equipmentId,
    this.overdueServices,
    this.sourceItemId,
    this.sourceValueNumber,
    this.reconfirmedAt,
    this.recheckFailedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isResolved => state != PreDiveItemState.pending;

  bool get isCellLinearity => itemType == PreDiveItemType.cellLinearity;

  /// Whether this step records a number.
  bool get recordsValue => itemType == PreDiveItemType.value || isCellLinearity;

  /// Whether the step can only be done with a reading. A required step asks
  /// for one unless its template says the value is optional (issue #6271).
  bool get requiresValue => recordsValue && isRequired && !valueOptional;

  /// [reconfirmedAt] when it confirms the current tick, otherwise null: the
  /// item must be done and the re-confirmation no older than [completedAt].
  DateTime? get validReconfirmedAt {
    final ticked = completedAt;
    final confirmed = reconfirmedAt;
    if (state != PreDiveItemState.done) return null;
    if (ticked == null || confirmed == null) return null;
    return confirmed.isBefore(ticked) ? null : confirmed;
  }

  /// How long after its tick the item was re-confirmed, or null.
  Duration? get reconfirmedAfter =>
      validReconfirmedAt?.difference(completedAt!);

  /// Millivolts this cell should produce at a ppO2 of 1.0, derived from the
  /// frozen air reading. Null on any other item type, and before the air
  /// reading is known.
  double? get expectedO2Millivolts => isCellLinearity
      ? CellLinearity.expectedO2Millivolts(sourceValueNumber)
      : null;

  /// This cell's linearity as a percentage, or null when it cannot be
  /// derived yet.
  double? get linearityPercent => isCellLinearity
      ? CellLinearity.percent(
          airMillivolts: sourceValueNumber,
          o2Millivolts: valueNumber,
        )
      : null;

  /// Advisory range warning for recorded values (never blocking).
  ///
  /// [valueMin] and [valueMax] mean millivolts on a `value` item but a
  /// percentage on a `cellLinearity` item, so the figure they are compared
  /// against differs by type. Comparing a 95% floor against a 48 mV reading
  /// would light the warning on every healthy cell.
  bool get valueOutOfRange {
    final v = isCellLinearity ? linearityPercent : valueNumber;
    if (v == null) return false;
    final (:min, :max) = valueLimits;
    return (min != null && v < min) || (max != null && v > max);
  }

  /// [valueMin] and [valueMax], the right way round. The template editor lets
  /// a minimum above its maximum through; read as written, every reading would
  /// break one of them and none could be taken without a flag.
  ({double? min, double? max}) get valueLimits {
    final min = valueMin;
    final max = valueMax;
    return min != null && max != null && min > max
        ? (min: max, max: min)
        : (min: min, max: max);
  }

  PreDiveSessionItem copyWith({
    String? id,
    String? sessionId,
    Object? sectionId = _undefined,
    String? title,
    String? notes,
    int? sortOrder,
    PreDiveItemType? itemType,
    Object? valueLabel = _undefined,
    Object? valueUnit = _undefined,
    Object? valueMin = _undefined,
    Object? valueMax = _undefined,
    bool? isRequired,
    bool? valueOptional,
    PreDiveItemState? state,
    Object? valueNumber = _undefined,
    Object? valueText = _undefined,
    String? note,
    Object? completedAt = _undefined,
    Object? equipmentId = _undefined,
    Object? overdueServices = _undefined,
    Object? sourceItemId = _undefined,
    Object? sourceValueNumber = _undefined,
    Object? reconfirmedAt = _undefined,
    Object? recheckFailedAt = _undefined,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return PreDiveSessionItem(
      id: id ?? this.id,
      sessionId: sessionId ?? this.sessionId,
      sectionId: sectionId == _undefined
          ? this.sectionId
          : sectionId as String?,
      title: title ?? this.title,
      notes: notes ?? this.notes,
      sortOrder: sortOrder ?? this.sortOrder,
      itemType: itemType ?? this.itemType,
      valueLabel: valueLabel == _undefined
          ? this.valueLabel
          : valueLabel as String?,
      valueUnit: valueUnit == _undefined
          ? this.valueUnit
          : valueUnit as String?,
      valueMin: valueMin == _undefined ? this.valueMin : valueMin as double?,
      valueMax: valueMax == _undefined ? this.valueMax : valueMax as double?,
      isRequired: isRequired ?? this.isRequired,
      valueOptional: valueOptional ?? this.valueOptional,
      state: state ?? this.state,
      valueNumber: valueNumber == _undefined
          ? this.valueNumber
          : valueNumber as double?,
      valueText: valueText == _undefined
          ? this.valueText
          : valueText as String?,
      note: note ?? this.note,
      completedAt: completedAt == _undefined
          ? this.completedAt
          : completedAt as DateTime?,
      equipmentId: equipmentId == _undefined
          ? this.equipmentId
          : equipmentId as String?,
      overdueServices: overdueServices == _undefined
          ? this.overdueServices
          : overdueServices as List<OverdueServiceEntry>?,
      sourceItemId: sourceItemId == _undefined
          ? this.sourceItemId
          : sourceItemId as String?,
      sourceValueNumber: sourceValueNumber == _undefined
          ? this.sourceValueNumber
          : sourceValueNumber as double?,
      reconfirmedAt: reconfirmedAt == _undefined
          ? this.reconfirmedAt
          : reconfirmedAt as DateTime?,
      recheckFailedAt: recheckFailedAt == _undefined
          ? this.recheckFailedAt
          : recheckFailedAt as DateTime?,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    sessionId,
    sectionId,
    title,
    notes,
    sortOrder,
    itemType,
    valueLabel,
    valueUnit,
    valueMin,
    valueMax,
    isRequired,
    valueOptional,
    state,
    valueNumber,
    valueText,
    note,
    completedAt,
    equipmentId,
    overdueServices,
    sourceItemId,
    sourceValueNumber,
    reconfirmedAt,
    recheckFailedAt,
    createdAt,
    updatedAt,
  ];
}

// Sentinel value for distinguishing null from undefined in copyWith
const _undefined = Object();
