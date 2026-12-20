// pre-push: scans lib/l10n/arb/
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Manage Tags scope editor shows `tags_manage_scopeRequired` when every
/// scope checkbox is cleared (issue #1942). The message must name every scope
/// the editor offers, in the words its checkboxes use, so adding a scope
/// (equipment in #1942, media and documents in #1970, dive centres in
/// #5286) cannot leave a message
/// that still lists the old ones.
void main() {
  const scopeLabelKeys = [
    'tags_manage_scope_dives',
    'tags_manage_scope_sites',
    'tags_manage_scope_equipment',
    'tags_manage_scope_media',
    'tags_manage_scope_documents',
    'tags_manage_scope_centers',
    'tags_manage_scope_buddies',
  ];

  final arbFiles = Directory(
    'lib/l10n/arb',
  ).listSync().whereType<File>().where((f) => f.path.endsWith('.arb')).toList();

  test('there are ARB files to check', () {
    expect(arbFiles, hasLength(greaterThanOrEqualTo(11)));
  });

  for (final file in arbFiles) {
    final locale = file.uri.pathSegments.last;
    test('$locale: the scope-required message names every scope', () {
      final arb = json.decode(file.readAsStringSync()) as Map<String, dynamic>;
      final message = (arb['tags_manage_scopeRequired'] as String)
          .toLowerCase();
      for (final key in scopeLabelKeys) {
        final label = (arb[key] as String).toLowerCase();
        expect(message, contains(label), reason: '$key "$label"');
      }
    });
  }
}
