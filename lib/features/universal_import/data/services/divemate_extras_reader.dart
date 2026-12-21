import 'package:sqlite3/common.dart';

import 'package:submersion/features/universal_import/data/services/divemate_raw_types.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_raw_types.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_row_values.dart';

/// Reads the DiveMate tables and columns Diving Log does not have: the
/// logbook's own diver and the pictures attached to sites and gear (#5944).
///
/// Called only for a DiveMate file, so a Diving Log logbook never reaches
/// it. Each reader returns nothing rather than throwing when the file lacks
/// what it reads, as an older DiveMate version may.
abstract final class DiveMateExtrasReader {
  static const _personalColumns = [
    'FirstName',
    'LastName',
    'Email',
    'Mobile',
    'Phone',
    'Birthdate',
    'Bloodgroup',
    'Comments',
    'EmergContact',
    'EmergContactNumber',
    'EmergMessage',
    'DiveInsurance',
  ];

  static const _pictureColumns = [
    'LogID',
    'Path',
    'Description',
    'PlaceID',
    'EquipmentID',
  ];

  /// The first `Personal` row, or null when the table is absent or empty.
  static DiveMatePersonal? readPersonal(
    CommonDatabase db,
    DivingLogCapabilities caps,
  ) {
    final table = caps.actualTable('Personal');
    if (table == null) return null;
    final selectList = caps.selectList('Personal', _personalColumns);
    if (selectList.isEmpty) return null;
    final rows = db.select(
      'SELECT $selectList FROM ${quoteSqlIdentifier(table)} LIMIT 1',
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    String? text(String column) => _text(rowString(row, column));
    return DiveMatePersonal(
      firstName: text('FirstName'),
      lastName: text('LastName'),
      email: text('Email'),
      mobile: text('Mobile'),
      phone: text('Phone'),
      birthdate: text('Birthdate'),
      bloodGroup: text('Bloodgroup'),
      comments: text('Comments'),
      emergencyContact: text('EmergContact'),
      emergencyContactNumber: text('EmergContactNumber'),
      emergencyMessage: text('EmergMessage'),
      diveInsurance: text('DiveInsurance'),
    );
  }

  /// `Pictures` rows attached to a place and to a piece of gear, each keyed
  /// by that row's id. A row naming neither, or with no path, is skipped,
  /// and so is a dive's picture (`LogID`), which is read with the dives.
  static ({
    Map<int, List<DiveMateOwnerPicture>> byPlace,
    Map<int, List<DiveMateOwnerPicture>> byEquipment,
  })
  readOwnerPictures(CommonDatabase db, DivingLogCapabilities caps) {
    const empty = (
      byPlace: <int, List<DiveMateOwnerPicture>>{},
      byEquipment: <int, List<DiveMateOwnerPicture>>{},
    );
    final table = caps.actualTable('Pictures');
    if (table == null ||
        !caps.hasColumn('Pictures', 'Path') ||
        (!caps.hasColumn('Pictures', 'PlaceID') &&
            !caps.hasColumn('Pictures', 'EquipmentID'))) {
      return empty;
    }
    final selectList = caps.selectList('Pictures', _pictureColumns);
    final rows = db.select(
      'SELECT $selectList FROM ${quoteSqlIdentifier(table)}',
    );
    final byPlace = <int, List<DiveMateOwnerPicture>>{};
    final byEquipment = <int, List<DiveMateOwnerPicture>>{};
    for (final row in rows) {
      // A dive's picture is read with the dives; one that also names its
      // place or gear would otherwise be linked twice.
      if (_id(rowInt(row, 'LogID')) != null) continue;
      final path = _text(rowString(row, 'Path'));
      if (path == null) continue;
      final picture = DiveMateOwnerPicture(
        path: path,
        description: _text(rowString(row, 'Description')),
      );
      if (_id(rowInt(row, 'PlaceID')) case final placeId?) {
        byPlace[placeId] = [...?byPlace[placeId], picture];
      }
      if (_id(rowInt(row, 'EquipmentID')) case final equipmentId?) {
        byEquipment[equipmentId] = [...?byEquipment[equipmentId], picture];
      }
    }
    return (byPlace: byPlace, byEquipment: byEquipment);
  }

  /// DiveMate writes 0 for "none".
  static int? _id(int? value) => value == null || value <= 0 ? null : value;

  /// DiveMate writes the word `null` for a field it has no value for, as it
  /// does in its UDDF export.
  static String? _text(String? value) =>
      value == null || value.toLowerCase() == 'null' ? null : value;
}
