import 'package:drift/drift.dart';

import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart'
    as domain;

/// Room for an HLC counter below each millisecond of a version.
const _counterSpan = 1000000;

/// A row's version as one integer Apple Health can compare (its
/// `HKMetadataKeySyncVersion`): the HLC's physical milliseconds times a
/// million plus its counter. Sync orders edits by HLC, so a later winning
/// edit always reads higher, whatever the editing device's clock said in
/// `updated_at`. A row without a readable HLC uses `updated_at` on the same
/// scale. The largest value, for a clock far in this century, stays well
/// inside 64 bits.
int healthExportRowVersion({String? hlc, required int updatedAt}) {
  if (hlc != null) {
    try {
      final clock = Hlc.parse(hlc);
      return clock.physicalTime * _counterSpan + clock.counter;
    } on FormatException {
      // Unreadable: fall back to updated_at.
    }
  }
  return updatedAt * _counterSpan;
}

/// How far apart two versions must be for Apple Health to tell them apart. It
/// keeps a sync version as a double, whose neighbours at the size of today's
/// versions are 256 apart (512 from the year 2043, 1024 from 2116). A save it
/// cannot tell is newer is dropped without an error.
const _versionStep = 1024;

/// The next version after [version] that Apple Health sees as newer, for a
/// workout that changed while its dive did not.
int nextHealthExportVersion(int version) => version + _versionStep;

/// The columns [readHealthExportVersion] reads, from a query over `dives d`
/// joined with [healthExportSiteJoin].
const healthExportVersionColumns =
    'd.hlc AS dive_hlc, d.updated_at AS dive_updated_at, '
    's.hlc AS site_hlc, s.updated_at AS site_updated_at';

/// The dive's site, whose time zone places the workout, so an edit of the
/// site changes the dive's version too.
const healthExportSiteJoin = 'LEFT JOIN dive_sites s ON s.id = d.site_id';

/// Whether the diver's Apple Watch is one of the dive `d`'s computers. Takes
/// the [appleWatchVariables].
const appleWatchRecordedSql =
    'EXISTS (SELECT 1 FROM dive_computers c '
    'WHERE c.manufacturer = ? AND c.model = ? AND ('
    'c.id = d.computer_id OR c.id IN ('
    'SELECT s2.computer_id FROM dive_data_sources s2 '
    'WHERE s2.dive_id = d.id)))';

const appleWatchVariables = [
  Variable<String>(domain.DiveComputer.appleWatchManufacturer),
  Variable<String>(domain.DiveComputer.appleWatchModel),
];

/// Whether `dives d` has an Apple Watch recording whose computer was deleted,
/// which leaves it only the watch's name. Follow it with the
/// [appleWatchNameVariables].
const appleWatchNamedSql =
    'EXISTS (SELECT 1 FROM dive_data_sources s3 '
    'WHERE s3.dive_id = d.id AND s3.computer_id IS NULL '
    'AND s3.computer_model IN (?, ?))';

final appleWatchNameVariables = [
  for (final name in domain.DiveComputer.appleWatchNames)
    Variable<String>(name),
];

/// The later of the dive's and its site's versions, from a row with the
/// [healthExportVersionColumns].
int readHealthExportVersion(QueryRow row) {
  final dive = healthExportRowVersion(
    hlc: row.readNullable<String>('dive_hlc'),
    updatedAt: row.read<int>('dive_updated_at'),
  );
  final siteUpdatedAt = row.readNullable<int>('site_updated_at');
  if (siteUpdatedAt == null) return dive;
  final site = healthExportRowVersion(
    hlc: row.readNullable<String>('site_hlc'),
    updatedAt: siteUpdatedAt,
  );
  return site > dive ? site : dive;
}
