import 'package:submersion/core/database/database.dart'
    show DiveProfileSeriesRow;
import 'package:submersion/core/services/export/uddf/uddf_source_attribution.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_source_export.dart';

/// The depth series a backup writes for each dive of [sources] that has a
/// lone source and whose live profile is the diver's edit, by dive id: the
/// edit and the source's recording beneath it.
///
/// Such a dive's `<samples>` hold the edit, which a restore stored as the
/// computer's own recording, so the next re-parse replaced the diver's edit
/// with the computer's samples. A dive with two or more sources already
/// writes its series; one whose live profile is no edit needs none.
///
/// One identity read per lone-source dive, with no blob; only the dives
/// with an edit have their series read whole.
Future<Map<String, List<UddfEditedProfileSeries>>> loadEditedProfiles(
  ProfileSeriesRepository series,
  List<DiveSourceExport> sources,
) async {
  final loneSource = {
    for (final MapEntry(key: diveId, value: rows)
        in UddfSourceAttribution.groupByDive(sources).entries)
      if (rows.length == 1) diveId: rows.single,
  };
  final editIdsByDive = <String, Set<String>>{};
  for (final diveId in loneSource.keys) {
    final editIds = await series.liveEditIds(diveId);
    if (editIds.isNotEmpty) editIdsByDive[diveId] = editIds;
  }
  if (editIdsByDive.isEmpty) return const {};
  final rowsByDive = <String, List<DiveProfileSeriesRow>>{};
  for (final row in await series.getRowsForDives([...editIdsByDive.keys])) {
    (rowsByDive[row.diveId] ??= []).add(row);
  }
  return {
    for (final MapEntry(key: diveId, value: editIds) in editIdsByDive.entries)
      diveId: _editedSeries(
        rowsByDive[diveId] ?? const [],
        editIds: editIds,
        sourceId: loneSource[diveId]!.id,
      ),
  };
}

/// The live series of [rows] and the recording of [sourceId] the edit
/// replaced: the newest generation of its demoted series that are no edit.
/// Older generations stay behind, as a re-parse would replace them anyway.
List<UddfEditedProfileSeries> _editedSeries(
  List<DiveProfileSeriesRow> rows, {
  required Set<String> editIds,
  required String sourceId,
}) {
  final recordings = [
    for (final row in rows)
      if (!(row.isPrimary) &&
          row.isEdit != true &&
          (row.sourceId == null || row.sourceId == sourceId))
        row,
  ];
  final newest = recordings
      .map((row) => row.activatedAt)
      .whereType<int>()
      .fold<int?>(null, (a, b) => a == null || b > a ? b : a);
  final beneath = newest != null
      ? [
          for (final row in recordings)
            if (row.activatedAt == newest) row,
        ]
      : [
          if (recordings.isNotEmpty)
            recordings.reduce((a, b) => b.createdAt > a.createdAt ? b : a),
        ];
  return [
    for (final row in rows)
      if (row.isPrimary) _out(row, isEdit: editIds.contains(row.id)),
    for (final row in beneath) _out(row, isEdit: false),
  ];
}

UddfEditedProfileSeries _out(
  DiveProfileSeriesRow row, {
  required bool isEdit,
}) => (
  series: SourceSeriesExport(
    blob: row.samples,
    isPrimary: row.isPrimary,
    sourceId: row.sourceId,
    computerId: row.computerId,
  ),
  isEdit: isEdit,
);
