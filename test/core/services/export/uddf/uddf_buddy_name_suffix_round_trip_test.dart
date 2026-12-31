import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/export/uddf/uddf_buddy_name_suffixes.dart';
import 'package:submersion/core/services/export/uddf/uddf_dives_extras.dart';
import 'package:submersion/core/services/export/uddf/uddf_export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_import_service.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:xml/xml.dart';

/// A buddy's name suffix has no UDDF element, so the full backup carries it
/// in the private `<applicationdata><submersion><buddynamesuffixes>` block
/// and a restore puts it back; the `<name>` stays the real name, and the
/// dives-only export, shared with other people, never carries it (issue
/// #5795).
void main() {
  final egypt = Buddy(
    id: 'eg',
    name: 'Test Buddy',
    nameSuffix: 'Egypt',
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );
  final plain = Buddy(
    id: 'pl',
    name: 'Plain Buddy',
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );
  final dive = Dive(
    id: 'dive-a',
    diveNumber: 1,
    dateTime: DateTime.utc(2026, 3, 1, 9),
    bottomTime: const Duration(minutes: 45),
    maxDepth: 25.0,
  );

  Future<String> backup() => UddfFullExportService().generateAllDataXmlForTest(
    dives: [dive],
    buddies: [egypt, plain],
  );

  test(
    'the full backup names the buddy bare and keeps the suffix apart',
    () async {
      final doc = XmlDocument.parse(await backup());

      final suffixes = doc.findAllElements('buddynamesuffix').toList();
      expect(suffixes, hasLength(1));
      expect(suffixes.single.getAttribute('buddyref'), 'buddy_eg');
      expect(suffixes.single.innerText, 'Egypt');
      final names = doc
          .findAllElements('buddy')
          .where((b) => b.getAttribute('id') == 'buddy_eg')
          .single
          .findAllElements('personal')
          .single
          .innerText;
      expect(names, isNot(contains('Egypt')));
    },
  );

  test('a restore puts the suffix back on its buddy only', () async {
    final restored = await UddfFullImportService().importAllDataFromUddf(
      await backup(),
    );
    final byName = {for (final b in restored.buddies) b['name']: b};

    expect(byName['Test Buddy']!['nameSuffix'], 'Egypt');
    expect(byName['Plain Buddy']!['nameSuffix'], isNull);
  });

  test('a file without the block restores no suffix', () {
    final submersion = XmlDocument.parse(
      '<submersion version="1.0"></submersion>',
    ).rootElement;
    expect(UddfBuddyNameSuffixes.parse(submersion), isEmpty);
  });

  test('the dives-only export never carries the suffix', () async {
    final xml = await UddfExportService().generateDivesUddfContent(
      [dive],
      extras: UddfDivesExtras(
        diveBuddies: {
          'dive-a': [
            BuddyWithRole(buddy: egypt, roles: [DiveRole.builtInBuddy()]),
          ],
        },
      ),
    );
    expect(xml, contains('Test Buddy'.split(' ').first));
    expect(xml, isNot(contains('Egypt')));
  });
}
