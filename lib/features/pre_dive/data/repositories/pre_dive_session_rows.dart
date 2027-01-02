import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/pre_dive/data/repositories/overdue_services_codec.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_checklist_template.dart'
    as domain;
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart'
    as domain;

// Stored rows of a pre-dive run as the entities the app works with.

domain.PreDiveSession preDiveSessionFromRow(PreDiveSession row) =>
    domain.PreDiveSession(
      id: row.id,
      diverId: row.diverId,
      templateId: row.templateId,
      templateName: row.templateName,
      strictOrder: row.strictOrder,
      diveId: row.diveId,
      tripId: row.tripId,
      startedAt: DateTime.fromMillisecondsSinceEpoch(row.startedAt),
      completedAt: row.completedAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(row.completedAt!),
      status: domain.PreDiveSessionStatus.parse(row.status),
      equipmentSetId: row.equipmentSetId,
      equipmentSetName: row.equipmentSetName,
      notes: row.notes,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
    );

domain.PreDiveSessionSection preDiveSessionSectionFromRow(
  PreDiveSessionSectionRow row,
) => domain.PreDiveSessionSection(
  id: row.id,
  sessionId: row.sessionId,
  title: row.title,
  sortOrder: row.sortOrder,
  createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
  updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
);

domain.PreDiveSessionItem preDiveSessionItemFromRow(PreDiveSessionItem row) =>
    domain.PreDiveSessionItem(
      id: row.id,
      sessionId: row.sessionId,
      sectionId: row.sectionId,
      title: row.title,
      notes: row.notes,
      sortOrder: row.sortOrder,
      itemType: domain.PreDiveItemType.parse(row.itemType),
      valueLabel: row.valueLabel,
      valueUnit: row.valueUnit,
      valueMin: row.valueMin,
      valueMax: row.valueMax,
      isRequired: row.isRequired,
      valueOptional: row.valueOptional,
      state: domain.PreDiveItemState.parse(row.state),
      valueNumber: row.valueNumber,
      valueText: row.valueText,
      note: row.note,
      completedAt: row.completedAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(row.completedAt!),
      equipmentId: row.equipmentId,
      overdueServices: decodeOverdueServices(row.overdueServices),
      sourceItemId: row.sourceItemId,
      sourceValueNumber: row.sourceValueNumber,
      reconfirmedAt: row.reconfirmedAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(row.reconfirmedAt!),
      recheckFailedAt: row.recheckFailedAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(row.recheckFailedAt!),
      createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
    );
