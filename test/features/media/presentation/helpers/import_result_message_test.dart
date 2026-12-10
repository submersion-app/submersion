import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/helpers/import_result_message.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// What an import of photos reports when it is done.
void main() {
  final l = lookupAppLocalizations(const Locale('en'));

  MediaItem photo(String id) => MediaItem(
    id: id,
    mediaType: MediaType.photo,
    takenAt: DateTime(2026),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  ImportResult result({int imported = 0, int skipped = 0, int linked = 0}) =>
      ImportResult(
        imported: [for (var i = 0; i < imported; i++) photo('p$i')],
        failures: const {},
        skippedDuplicates: skipped,
        linked: [for (var i = 0; i < linked; i++) 'e$i'],
      );

  test('a plain import says how many', () {
    expect(importResultMessage(l, result(imported: 2)), 'Imported 2 photos');
  });

  // Issue #5272: picks already in the library are linked, and said so.
  test('one pick already in the library says it was linked', () {
    expect(
      importResultMessage(l, result(linked: 1)),
      'Already in your library: linked',
    );
  });

  test('new picks and linked ones are both reported', () {
    expect(
      importResultMessage(l, result(imported: 2, linked: 3)),
      'Imported 2 photos\n3 already in your library: linked',
    );
  });

  test('skipped picks keep their own wording', () {
    expect(
      importResultMessage(l, result(skipped: 2)),
      '2 photos already linked to this dive',
    );
  });
}
