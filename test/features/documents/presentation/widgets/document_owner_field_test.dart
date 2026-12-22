import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/documents/data/repositories/document_owner_options_repository.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/documents/presentation/providers/document_owner_providers.dart';
import 'package:submersion/features/documents/presentation/widgets/document_owner_field.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

void main() {
  List<DocumentOwner>? changed;

  Future<void> pumpOwners(
    WidgetTester t,
    List<DocumentOwner> owners, {
    bool locked = false,
  }) async {
    changed = null;
    final overrides = await getBaseOverrides();
    await t.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          documentOwnerLabelProvider.overrideWith(
            (ref, owner) async => switch (owner.id) {
              't1' => const DocumentOwnerOption('t1', 'Bonaire'),
              'v1' => DocumentOwnerOption.dive(
                'v1',
                number: 142,
                name: null,
                site: 'Blue Hole',
                dateTimeMillis: DateTime.utc(
                  2026,
                  9,
                  1,
                  9,
                ).millisecondsSinceEpoch,
              ),
              'c1' => const DocumentOwnerOption('c1', ''),
              _ => null,
            },
          ),
          documentOwnerOptionsProvider.overrideWith(
            (ref, kind) async => switch (kind) {
              DocumentOwnerKind.trip => const [
                DocumentOwnerOption('t1', 'Bonaire'),
                DocumentOwnerOption('t2', 'Red Sea'),
              ],
              _ => const <DocumentOwnerOption>[],
            },
          ),
          documentOwnerCertificationProvider.overrideWith(
            (ref, id) async => switch (id) {
              'c1' => (name: '', agency: 'padi', level: 'advancedNitrox'),
              'c2' => (
                name: 'Adv. Nitrox',
                agency: 'padi',
                level: 'advancedNitrox',
              ),
              _ => null,
            },
          ),
        ],
        child: DocumentOwnersField(
          owners: owners,
          locked: locked,
          onChanged: (v) => changed = v,
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> pumpField(WidgetTester t, DocumentOwner owner) =>
      pumpOwners(t, [owner]);

  // Issue #5272: a document can be filed under several records.
  testWidgets('a document filed under nothing reads Personal', (t) async {
    await pumpOwners(t, const []);
    expect(find.text('Personal'), findsOneWidget);
  });

  testWidgets('each record shows as a chip; Remove takes one off', (t) async {
    await pumpOwners(t, const [
      DocumentOwner(DocumentOwnerKind.trip, 't1'),
      DocumentOwner(DocumentOwnerKind.dive, 'v1'),
    ]);
    expect(find.byType(InputChip), findsNWidgets(2));
    await t.tap(find.byTooltip('Remove from Bonaire'));
    await t.pumpAndSettle();
    expect(changed, const [DocumentOwner(DocumentOwnerKind.dive, 'v1')]);
  });

  testWidgets('File under another record adds one, those it is under left '
      'out and Personal not offered', (t) async {
    await pumpOwners(t, const [DocumentOwner(DocumentOwnerKind.trip, 't1')]);
    await t.tap(find.byKey(const ValueKey('document-owner-add')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('owner-kind-personal')), findsNothing);
    await t.tap(find.byKey(const ValueKey('owner-kind-trip')));
    await t.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Bonaire'), findsNothing);
    await t.tap(find.widgetWithText(ListTile, 'Red Sea'));
    await t.pumpAndSettle();
    expect(changed, const [
      DocumentOwner(DocumentOwnerKind.trip, 't1'),
      DocumentOwner(DocumentOwnerKind.trip, 't2'),
    ]);
  });

  testWidgets('locked: no Remove and no File under another record', (t) async {
    await pumpOwners(t, const [
      DocumentOwner(DocumentOwnerKind.trip, 't1'),
    ], locked: true);
    expect(find.byTooltip('Remove from Bonaire'), findsNothing);
    expect(find.byKey(const ValueKey('document-owner-add')), findsNothing);
    expect(find.text('A card stays with its certification'), findsOneWidget);
  });

  // Issue #3366: a certification with no custom title stores an empty name,
  // and the field fell back to the bare word "Certification".
  testWidgets('a certification with no custom title shows its certification', (
    t,
  ) async {
    await pumpField(
      t,
      const DocumentOwner(DocumentOwnerKind.certification, 'c1'),
    );
    expect(find.text('Advanced Nitrox'), findsOneWidget);
  });

  testWidgets('a certification with a custom title shows that title', (
    t,
  ) async {
    await pumpField(
      t,
      const DocumentOwner(DocumentOwnerKind.certification, 'c2'),
    );
    expect(find.text('Adv. Nitrox'), findsOneWidget);
  });

  // Issue #3391: a dive reads as the picker lists it, number, site and
  // date.
  testWidgets('a dive shows its number, site and date', (t) async {
    await pumpField(t, const DocumentOwner(DocumentOwnerKind.dive, 'v1'));
    expect(find.textContaining('#142 · Blue Hole · '), findsOneWidget);
    expect(find.textContaining('2026'), findsOneWidget);
  });

  testWidgets('another kind shows its record name', (t) async {
    await pumpField(t, const DocumentOwner(DocumentOwnerKind.trip, 't1'));
    expect(find.text('Bonaire'), findsOneWidget);
  });
}
