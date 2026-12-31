import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';
import 'package:submersion/features/transmitters/data/repositories/transmitter_repository.dart';
import 'package:submersion/features/transmitters/data/services/transmitter_key_adoption.dart';
import 'package:submersion/features/transmitters/domain/entities/transmitter.dart';

/// Puts each transmitter's Equipment item on the gear of the dives whose
/// tanks carry its serial (issue #3676), as `DiveComputerGearLinker` does
/// for computers. Link-only: it never creates an item.
class TransmitterGearLinker {
  TransmitterGearLinker({DiveRepository? diveRepository})
    : _dives = diveRepository ?? DiveRepository();

  static final _log = LoggerService.forClass(TransmitterGearLinker);

  final DiveRepository _dives;

  AppDatabase get _db => DatabaseService.instance.database;

  /// Links the items of [serials] to every dive of [diverId] that carries
  /// them. Best-effort: a failure never fails the download that called it.
  ///
  /// A serial can have entries on several items (issue #3367), and a dive
  /// gets one of them: the item takes the place of a download's placeholder
  /// an earlier version linked, and a dive that has another of them for any
  /// other reason keeps that one.
  Future<void> linkSerials(
    Iterable<String> serials, {
    required String? diverId,
  }) async {
    if (DatabaseService.instance.databaseOrNull == null) return;
    try {
      final wanted = {for (final s in serials) ?normalizeTransmitterSerial(s)};
      if (wanted.isEmpty) return;
      final entries = [
        for (final t in await TransmitterRepository().getForDiver(diverId))
          if (t.transmitterEquipmentId != null) t,
      ];
      final itemBySerial = <String, String>{
        for (final s in wanted)
          s: ?Transmitter.forSerial(entries, s)?.transmitterEquipmentId,
      };
      if (itemBySerial.isEmpty) return;
      // Only the tanks carrying these serials, found without reading the
      // diver's log.
      final canonical = itemBySerial.keys.toList();
      final tanks = await _db
          .customSelect(
            'SELECT dt.dive_id AS dive_id, dt.transmitter_serial AS serial '
            'FROM dive_tanks dt JOIN dives d ON d.id = dt.dive_id '
            'WHERE ${canonicalTransmitterSerialSql('dt.transmitter_serial')} IN '
            '(${List.filled(canonical.length, '?').join(', ')}) '
            'AND (? IS NULL OR d.diver_id = ?)',
            variables: [
              for (final s in canonical) Variable<String>(s),
              Variable<String>(diverId),
              Variable<String>(diverId),
            ],
            readsFrom: {_db.diveTanks, _db.dives},
          )
          .get();
      final divesBySerial = <String, Set<String>>{};
      for (final t in tanks) {
        final serial = normalizeTransmitterSerial(t.read<String?>('serial'));
        if (serial == null) continue;
        divesBySerial
            .putIfAbsent(serial, () => {})
            .add(t.read<String>('dive_id'));
      }
      for (final MapEntry(key: serial, value: diveIds)
          in divesBySerial.entries) {
        final itemId = itemBySerial[serial]!;
        await _db.transaction(() async {
          final (:kept, :replaced) = await _otherLinks(
            diveIds,
            _otherItems(entries, serial, itemId),
          );
          for (final e in replaced.entries) {
            await _dives.bulkRemoveEquipment(e.value, [e.key]);
          }
          await _dives.bulkAddEquipment(diveIds.difference(kept).toList(), [
            itemId,
          ]);
        });
      }
      if (divesBySerial.isNotEmpty) SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      // Best-effort, like the computer gear linker.
      _log.warning(
        'Linking transmitter items to dives failed',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// The items other than [itemId] that [entries] hold [serial] on, and
  /// whether each is a placeholder: minted by a download, and never set up
  /// by the diver.
  static Map<String, bool> _otherItems(
    List<Transmitter> entries,
    String serial,
    String itemId,
  ) {
    final others = <String, bool>{};
    for (final t in entries) {
      final other = t.transmitterEquipmentId!;
      if (other == itemId ||
          normalizeTransmitterSerial(t.transmitterSerial) != serial) {
        continue;
      }
      others[other] =
          (others[other] ?? true) &&
          t.isDownloadPlaceholder &&
          isItemOfDownloadedKey(t, diverId: t.diverId);
    }
    return others;
  }

  /// Those of [diveIds] that keep a link to one of [others], and, by
  /// placeholder, the rest that lose one. A link that came with a set or an
  /// assembly is the diver's, so it stays, placeholder or not.
  Future<({Set<String> kept, Map<String, List<String>> replaced})> _otherLinks(
    Set<String> diveIds,
    Map<String, bool> others,
  ) async {
    final kept = <String>{};
    final replaced = <String, List<String>>{};
    if (others.isEmpty) return (kept: kept, replaced: replaced);
    final links = [
      for (final chunk in seriesIdChunks(diveIds.toList()))
        ...await (_db.select(_db.diveEquipment)..where(
              (l) => l.diveId.isIn(chunk) & l.equipmentId.isIn(others.keys),
            ))
            .get(),
    ];
    bool isAutomatic(DiveEquipmentData link) =>
        others[link.equipmentId]! &&
        link.viaEquipmentId == null &&
        link.viaSetId == null;
    kept.addAll([
      for (final link in links)
        if (!isAutomatic(link)) link.diveId,
    ]);
    for (final link in links) {
      if (kept.contains(link.diveId)) continue;
      replaced.putIfAbsent(link.equipmentId, () => []).add(link.diveId);
    }
    return (kept: kept, replaced: replaced);
  }
}
