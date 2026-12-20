import 'package:drift/drift.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/dive_computer/domain/services/teric_serial_order.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';

const _log = LoggerService('QualityTericSerials');

/// The serials each Shearwater Teric on [diveId] stored reversed, read off
/// its stored downloads (issue #5782), keyed by raw source row id, so a
/// tank's correction comes only from the download it belongs to. Empty when no
/// tank carries a serial, so a dive that cannot be flagged reads no raw
/// bytes.
///
/// Only a source whose model or descriptor product names the Teric is read,
/// and a download that cannot be decoded is skipped: the check then has
/// nothing to say about it rather than failing the scan.
Future<Map<String, TericSourceSerials>> loadTericSerialCorrections(
  AppDatabase db, {
  required String diveId,
  required List<domain.DiveTank> tanks,
}) async {
  if (!tanks.any(
    (t) => normalizeTransmitterSerial(t.transmitterSerial) != null,
  )) {
    return const {};
  }
  final List<DiveDataSourcesData> rows;
  try {
    rows =
        await (db.select(db.diveDataSources)..where(
              (s) =>
                  s.diveId.equals(diveId) &
                  s.rawData.isNotNull() &
                  (s.computerModel.searchFold().like('%teric%') |
                      s.descriptorProduct.searchFold().like('%teric%')),
            ))
            .get();
  } catch (error, stackTrace) {
    _log.warning(
      'Could not read the Teric downloads of dive $diveId',
      error: error,
      stackTrace: stackTrace,
    );
    return const {};
  }
  final out = <String, TericSourceSerials>{};
  for (final row in rows) {
    final raw = row.rawData;
    if (raw == null) continue;
    final corrections = tericSerialCorrections(raw);
    if (corrections.isEmpty) continue;
    out[row.id] = TericSourceSerials(
      corrections: corrections,
      computerId: row.computerId,
      isPrimary: row.isPrimary,
    );
  }
  return out;
}
