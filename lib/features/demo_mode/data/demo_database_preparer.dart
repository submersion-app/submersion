import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/platform/zlib/platform_zlib.dart';
import 'package:submersion/features/demo_mode/data/demo_date_columns.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/trips/domain/services/trip_course_days.dart';

/// The `diver_settings` columns that follow the user into demo mode, so the
/// sample logbook reads in units and formats they already know.
const demoUnitSettingColumns = {
  'depth_unit',
  'temperature_unit',
  'pressure_unit',
  'volume_unit',
  'weight_unit',
  'altitude_unit',
  'distance_unit',
  'coordinate_format',
  'time_format',
  'date_format',
  'first_day_of_week',
  'theme_mode',
};

/// Values for [demoUnitSettingColumns], keyed by column name. Other keys are
/// ignored.
class DemoUnitSettings {
  const DemoUnitSettings(this.values);

  final Map<String, Object?> values;
}

/// Makes a freshly opened sample logbook fit this device and this day.
///
/// The published file is built once, so its dates would grow stale and its
/// photo paths point at the build machine. [prepare] moves every instant by
/// the same whole number of weeks, relinks the photos into the downloaded
/// photo folder (or, in a browser, to the site that serves them), applies
/// the user's units, and drops device-local notification rows the app
/// rebuilds itself.
class DemoDatabasePreparer {
  static const _trackTables = ['gps_tracks', 'nav_tracks'];

  /// [onProgress] hears each step done, out of the total: one per date
  /// column and per track table, one for the date attributes and the days of
  /// courses, then the photos, units and notifications.
  ///
  /// With [photosUrl] the photos become links under it instead of files in
  /// [photosDir]: a browser shows them from the site the sample logbook
  /// shipped with (issue #4121).
  Future<void> prepare(
    GeneratedDatabase db, {
    required DateTime now,
    required String photosDir,
    required String? deviceId,
    Uri? photosUrl,
    DemoUnitSettings? units,
    void Function(int done, int total)? onProgress,
  }) async {
    final columns = demoDateColumnsOf(db);
    // The date columns, the track tables, the date attributes with the days
    // of courses, then the photos, units and notifications.
    final total = columns.length + _trackTables.length + 4;
    var done = 0;
    void step() => onProgress?.call(++done, total);

    await db.transaction(() async {
      await _shiftDates(db, now, columns, step);
      await _relinkPhotos(db, photosDir, photosUrl, deviceId);
      step();
      if (units != null) await _applyUnits(db, units);
      step();
      await db.customStatement('DELETE FROM scheduled_notifications');
      // The shift above is setup, not something the diver did.
      await db.customStatement('DELETE FROM change_log_fields');
      await db.customStatement('DELETE FROM change_log_events');
      await db.customStatement('DELETE FROM change_log_operations');
      step();
    });
  }

  /// Steps through every column and track table even when nothing moves, so
  /// the progress still reaches its total.
  Future<void> _shiftDates(
    GeneratedDatabase db,
    DateTime now,
    List<DemoDateColumn> columns,
    void Function() step,
  ) async {
    final shift = await _shiftFor(db, now);
    for (final c in columns) {
      if (shift != Duration.zero) {
        final amount = c.unit == DemoDateUnit.epochMillis
            ? shift.inMilliseconds
            : shift.inSeconds;
        await db.customUpdate(
          'UPDATE "${c.table}" SET "${c.column}" = "${c.column}" + ? '
          'WHERE "${c.column}" IS NOT NULL',
          variables: [Variable.withInt(amount)],
        );
      }
      step();
    }
    for (final table in _trackTables) {
      if (shift != Duration.zero) {
        await _shiftTrackPoints(db, table, shift.inSeconds);
      }
      step();
    }
    if (shift != Duration.zero) {
      await _shiftDateAttributes(db, shift.inMilliseconds);
      await _shiftCourseDays(db, shift.inDays);
    }
    step();
  }

  /// Equipment attributes of a date kind hold an instant in `value_num`,
  /// unix milliseconds: a fitted part's install date, a cylinder's last
  /// inspection. Custom attributes carry no kind and stay as they are.
  Future<void> _shiftDateAttributes(GeneratedDatabase db, int millis) async {
    final keys = EquipmentAttributeCatalog.dateKeys.toList()..sort();
    await db.customUpdate(
      'UPDATE equipment_attributes SET value_num = value_num + ? '
      'WHERE is_custom = 0 AND value_num IS NOT NULL '
      'AND attr_key IN (${List.filled(keys.length, '?').join(', ')})',
      variables: [
        Variable.withInt(millis),
        for (final k in keys) Variable.withString(k),
      ],
    );
  }

  /// The days of a course on a trip are calendar dates kept as text (issue
  /// #5913), so no date column holds them. The shift is whole weeks, so each
  /// moves by [days] and stays on its trip.
  Future<void> _shiftCourseDays(GeneratedDatabase db, int days) async {
    final rows = await db
        .customSelect(
          'SELECT id, days FROM trip_courses WHERE days IS NOT NULL',
        )
        .get();
    for (final row in rows) {
      final moved = [
        for (final d in decodeCourseDays(row.read<String>('days')))
          DateTime(d.year, d.month, d.day + days),
      ];
      await db.customUpdate(
        'UPDATE trip_courses SET days = ? WHERE id = ?',
        variables: [
          Variable(encodeCourseDays(moved)),
          Variable.withString(row.read<String>('id')),
        ],
      );
    }
  }

  /// How far to move every instant: zero for a logbook without dives.
  Future<Duration> _shiftFor(GeneratedDatabase db, DateTime now) async {
    final latest = await db
        .customSelect('SELECT MAX(dive_date_time) AS latest FROM dives')
        .getSingle();
    final latestMs = latest.read<int?>('latest');
    if (latestMs == null) return Duration.zero;

    // Dive times are wall-clock times stored as UTC, so the date the app
    // shows is the UTC date, whatever the device's time zone.
    return demoShiftFor(
      latestDive: DateTime.fromMillisecondsSinceEpoch(latestMs, isUtc: true),
      now: now,
    );
  }

  /// Track points are gzipped JSON arrays whose first element is the fix's
  /// wall-clock epoch seconds.
  Future<void> _shiftTrackPoints(
    GeneratedDatabase db,
    String table,
    int seconds,
  ) async {
    final rows = await db
        .customSelect(
          'SELECT id, points FROM "$table" WHERE points IS NOT NULL',
        )
        .get();
    for (final row in rows) {
      final points =
          jsonDecode(
                utf8.decode(PlatformZlib.gunzip(row.read<Uint8List>('points'))),
              )
              as List;
      final shifted = [
        for (final point in points)
          if (point is List && point.isNotEmpty && point.first is num)
            [(point.first as num) + seconds, ...point.skip(1)]
          else
            point,
      ];
      await db.customUpdate(
        'UPDATE "$table" SET points = ? WHERE id = ?',
        variables: [
          Variable.withBlob(
            PlatformZlib.gzip(utf8.encode(jsonEncode(shifted))),
          ),
          Variable.withString(row.read<String>('id')),
        ],
      );
    }
  }

  Future<void> _relinkPhotos(
    GeneratedDatabase db,
    String photosDir,
    Uri? photosUrl,
    String? deviceId,
  ) async {
    final rows = await db
        .customSelect(
          'SELECT id, file_path, local_path FROM media '
          "WHERE source_type = 'localFile'",
        )
        .get();
    for (final row in rows) {
      final old =
          row.read<String?>('local_path') ?? row.read<String>('file_path');
      final name = p.basename(old.replaceAll(r'\', '/'));
      if (photosUrl != null) {
        // A link resolves the same on every device, so no device owns it.
        final url = photosUrl.resolve(Uri.encodeComponent(name)).toString();
        await db.customUpdate(
          "UPDATE media SET source_type = 'networkUrl', url = ?, "
          'file_path = ?, local_path = NULL, origin_device_id = NULL '
          'WHERE id = ?',
          variables: [
            Variable.withString(url),
            Variable.withString(url),
            Variable.withString(row.read<String>('id')),
          ],
        );
        continue;
      }
      final path = p.join(photosDir, name);
      await db.customUpdate(
        'UPDATE media SET file_path = ?, local_path = ?, origin_device_id = ? '
        'WHERE id = ?',
        variables: [
          Variable.withString(path),
          Variable.withString(path),
          Variable(deviceId),
          Variable.withString(row.read<String>('id')),
        ],
      );
    }
  }

  Future<void> _applyUnits(GeneratedDatabase db, DemoUnitSettings units) async {
    final entries = units.values.entries
        .where((e) => demoUnitSettingColumns.contains(e.key) && e.value != null)
        .toList();
    if (entries.isEmpty) return;
    await db.customUpdate(
      'UPDATE diver_settings SET '
      '${entries.map((e) => '"${e.key}" = ?').join(', ')}',
      variables: [for (final e in entries) Variable(e.value)],
    );
  }
}
