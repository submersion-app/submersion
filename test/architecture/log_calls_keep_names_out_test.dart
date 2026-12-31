import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'source_mask.dart';

/// A log call names a record by its ID, never by what the diver called it
/// (issue #6239).
///
/// The debug log can be sent with a problem report. Names from the logbook
/// are masked there, but nobody can recognise a name that is not in the
/// logbook: a record that failed to save, a buddy deleted since, a search, a
/// place that was looked up.
void main() {
  final logCall = RegExp(
    r'\b_?log(?:ger)?\s*\.\s*(?:warning|error|info|debug)\(',
  );
  final interpolation = RegExp(r'\$(?:\{([^}]*)\}|([A-Za-z_]\w*))');

  /// What the diver names, and what identifies them or a place.
  final personal = RegExp(
    r'(?:^|\b(?:buddy|cert|certification|course|requirement|center|diver|site'
    r'|trip|tag|equipment|gear|item|group|role|preset|template|set|plan'
    r'|target|contact|agency|member|account|place|dive|diveType)[!?]?\.)'
    r'(?:\w*[nN]ame|displayName|title|query|email|address|phone|notes?'
    r'|locality|region|country|city|administrativeArea)[!?]*$',
  );

  /// The diver's own server, unless it is written as a web address, which the
  /// masking knows; and a file they chose, unless it is in quotes.
  final server = RegExp(r'(?:^|\.)_?(?:host|bucket)$');
  final file = RegExp(
    r'^p\.basename\(|(?:^|\.)(?:\w*[pP]ath|directory|backupsDir|root'
    r'|targetFolder|_?prefix|file[nN]ame|sbeName)$|^(?:file|marker)\.name$|^ref$',
  );

  /// The number of a map tile and the key of a cached map tell a place too.
  final position = RegExp(
    r'(?:^|\.)(?:lat|lon|lng|latitude|longitude|cacheKey|tileKey|tile[EN]?'
    r'|sea|water(?:\.id)?)$|^water\b',
  );

  /// These make the ID of a record from its name.
  const namedById = {
    'lib/features/dive_types/data/repositories/dive_type_repository.dart',
    'lib/features/site_types/data/repositories/site_type_dive_type_repository.dart',
    'lib/features/site_types/data/repositories/site_type_repository.dart',
    'lib/features/tank_presets/data/repositories/tank_preset_repository.dart',
  };
  final recordId = RegExp(
    r'^(?:id|uniqueId|(?:diveType|siteType|preset)\.id)$',
  );

  // Names nobody chose, by file.
  const allowed = {
    // Files and folders of the app and of its cloud folder.
    'lib/core/platform/web/web_forget_device_service.dart': {'name'},
    'lib/core/services/cloud_storage/google_drive_storage_provider.dart': {
      'filename', 'folderName', //
    },
    'lib/core/services/cloud_storage/icloud_storage_provider.dart': {
      'filename', 'folderName', //
    },
    // The kind of connection between two devices nearby.
    'lib/core/services/nearby/nearby_card_bridge.dart': {'prefix'},
    'lib/core/services/shared_library/backup/library_backup_service.dart': {
      'name',
    },
    'lib/core/services/web_library_paths.dart': {'name'},
    // The random ID of a saved bookmark.
    'lib/features/media/data/resolvers/local_file_resolver.dart': {'ref'},
    // Tables, groups of columns, and steps of a sync.
    'lib/core/data/repositories/sync_repository.dart': {'group.name'},
    'lib/core/services/database_repair/peer_row_repairs.dart': {'name'},
    'lib/core/services/sync/replace_and_join_service.dart': {'name'},
    'lib/core/services/sync/sync_service_replace_join.dart': {'name'},
    // The region of an S3 server, and the path in a web address.
    'lib/core/services/cloud_storage/s3_storage_provider.dart': {'region'},
    'lib/core/services/media_store/s3_media_object_store.dart': {'url.path'},
    // Species of the shipped catalogue.
    'lib/features/marine_life/data/services/species_catalogue_restorer.dart': {
      'name',
    },
    // Numbered stores of map tiles.
    'lib/features/maps/data/services/tile_cache_service.dart': {'storeName'},
    // Quality levels, and engines of the species identifier.
    'lib/features/media_store/data/media_upload_pipeline.dart': {'name'},
    'lib/features/species_id/data/engines/onnx/hardware_engines.dart': {'name'},
    // An address over Bluetooth, which has a form of its own.
    'lib/features/dive_log/data/repositories/dive_computer_repository_impl.dart':
        {'address'},
  };

  test('no log call writes a name, a place or a position', () {
    final offenders = <String>[];
    final unused = {
      for (final MapEntry(key: path, value: names) in allowed.entries)
        for (final name in names) '$path $name',
    };
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File) continue;
      final path = entity.path.replaceAll(r'\', '/');
      if (!path.endsWith('.dart') ||
          path.endsWith('.g.dart') ||
          path.startsWith('lib/l10n/')) {
        continue;
      }
      final source = entity.readAsStringSync();
      if (!logCall.hasMatch(source)) continue;
      final masked = MaskedSource(source);
      for (final call in logCall.allMatches(masked.code)) {
        final end = _closingParen(masked.code, call.end);
        final text = masked.text.substring(call.end, end);
        for (final match in interpolation.allMatches(text)) {
          final value = (match[1] ?? match[2]!).trim();
          final before = text.substring(0, match.start);
          final isFile = file.hasMatch(value);
          if (!(isFile && !before.endsWith('"')) &&
              !(!isFile && personal.hasMatch(value)) &&
              !position.hasMatch(value) &&
              !(namedById.contains(path) && recordId.hasMatch(value)) &&
              !(server.hasMatch(value) && !before.endsWith('://'))) {
            continue;
          }
          if (allowed[path]?.contains(value) ?? false) {
            unused.remove('$path $value');
            continue;
          }
          final line = masked.lineOf(call.end + match.start);
          offenders.add('$path:$line \$$value');
        }
      }
    }
    expect(offenders.join('\n'), isEmpty, reason: 'Log the ID, or nothing.');
    expect(
      unused.join('\n'),
      isEmpty,
      reason: 'No longer logged: drop it from the list.',
    );
  });
}

/// Where the bracket opened just before [start] closes.
int _closingParen(String code, int start) {
  var depth = 1;
  for (var i = start; i < code.length; i++) {
    if (code[i] == '(') depth++;
    if (code[i] == ')' && --depth == 0) return i;
  }
  return code.length;
}
