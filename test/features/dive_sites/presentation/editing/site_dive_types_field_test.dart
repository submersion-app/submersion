import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/built_ins/built_in_catalog.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_classification_sitting.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_dive_types_field.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_header_card_editor.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_plain_fields.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_reader_sitting.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/features/settings/presentation/providers/hidden_built_ins_provider.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_dive_type_link.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_entity.dart';
import 'package:submersion/features/site_types/presentation/providers/site_type_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import 'site_editor_harness.dart';

/// "Dive types here" on the site's header block (issue #2026): a site
/// follows its types until the diver chooses its own list.
void main() {
  setUp(() async {
    await setUpTestDatabase();
    final db = DatabaseService.instance.database;
    await db.customStatement(
      "INSERT INTO dive_sites (id, name, created_at, updated_at) "
      "VALUES ('s1', 'Grotto', 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO site_site_types (id, site_id, site_type_id, created_at) "
      "VALUES ('l1', 's1', 'cavern', 0)",
    );
  });

  tearDown(tearDownTestDatabase);

  Future<SiteEditorHarness> pump(
    WidgetTester tester, {
    List<String>? own,
    bool reader = false,
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final h = await pumpSiteEditor(
      tester,
      DiveSite(id: 's1', name: 'Grotto', diveTypeIds: own),
      (session) => SiteHeaderCardEditor(session: session),
      onStart: reader ? markReaderSitting : null,
      overrides: overrides,
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    return h;
  }

  final field = find.byType(SiteDiveTypesField);
  Finder inField(Finder f) => find.descendant(of: field, matching: f);
  FilterChip chip(WidgetTester tester, String label) =>
      tester.widget(inField(find.widgetWithText(FilterChip, label)));

  testWidgets('a site without a list says what its types add', (tester) async {
    await pump(tester);
    expect(inField(find.text('DIVE TYPES HERE')), findsOneWidget);
    expect(inField(find.text('From site types: Cavern')), findsOneWidget);
    expect(inField(find.byType(FilterChip)), findsNothing);
  });

  testWidgets('Choose starts the chips from what the types add', (
    tester,
  ) async {
    final h = await pump(tester);
    await tester.tap(inField(find.text('Choose for this site')));
    await tester.pumpAndSettle();

    expect(h.session.valueOf(siteDiveTypeIdsField), ['cavern']);
    expect(chip(tester, 'Cavern').selected, isTrue);
  });

  testWidgets('ticking a type writes the list in dive type order', (
    tester,
  ) async {
    final h = await pump(tester, own: const ['cavern']);
    await tester.tap(inField(find.widgetWithText(FilterChip, 'Cave')));
    await tester.pumpAndSettle();

    expect(h.session.valueOf(siteDiveTypeIdsField), ['cave', 'cavern']);
  });

  testWidgets('ticking a type and unticking it again leaves nothing to save', (
    tester,
  ) async {
    final h = await pump(tester, own: const ['cavern']);
    await tester.tap(inField(find.widgetWithText(FilterChip, 'Cave')));
    await tester.pumpAndSettle();
    await tester.tap(inField(find.widgetWithText(FilterChip, 'Cave')));
    await tester.pumpAndSettle();

    expect(h.session.valueOf(siteDiveTypeIdsField), ['cavern']);
    expect(h.session.isDirty, isFalse);
  });

  testWidgets('an id the diver cannot see is kept when they tick a type', (
    tester,
  ) async {
    final h = await pump(tester, own: const ['owners_custom_x1', 'cave']);
    await tester.tap(inField(find.widgetWithText(FilterChip, 'Night')));
    await tester.pumpAndSettle();

    expect(h.session.valueOf(siteDiveTypeIdsField), [
      'owners_custom_x1',
      'cave',
      'night',
    ]);
  });

  testWidgets('nothing to say or choose until the site types are read', (
    tester,
  ) async {
    // On its own, without the header card that reads the site's types.
    await pumpSiteEditor(
      tester,
      const DiveSite(id: 's1', name: 'Grotto'),
      (session) => SiteDiveTypesField(session: session),
    );
    expect(inField(find.text('Choose for this site')), findsNothing);
    expect(inField(find.text('None from site types')), findsNothing);
  });

  testWidgets('no choosing until the dive types have loaded', (tester) async {
    final never = Completer<List<DiveTypeEntity>>();
    await pump(
      tester,
      overrides: [diveTypesProvider.overrideWith((ref) => never.future)],
    );
    expect(inField(find.text('Choose for this site')), findsNothing);
  });

  // Without the mapping, what the site's types add is unknown: a list
  // chosen then would silently miss a mapped pair such as Quarry adds
  // Training, and the following line would name too little.
  testWidgets('no choosing or following line until the mapping has loaded', (
    tester,
  ) async {
    final never = Completer<List<SiteTypeDiveTypeLink>>();
    await pump(
      tester,
      overrides: [
        siteTypeDiveTypeLinksProvider.overrideWith((ref) => never.future),
      ],
    );
    expect(inField(find.text('Choose for this site')), findsNothing);
    expect(inField(find.textContaining('site types')), findsNothing);
  });

  testWidgets('no choosing or following line when the mapping fails to load', (
    tester,
  ) async {
    await pump(
      tester,
      overrides: [
        siteTypeDiveTypeLinksProvider.overrideWith(
          (ref) => Future.error(StateError('unreadable')),
        ),
      ],
    );
    expect(inField(find.text('Choose for this site')), findsNothing);
    expect(inField(find.textContaining('site types')), findsNothing);
  });

  testWidgets('an own list can go back to following without the mapping', (
    tester,
  ) async {
    final never = Completer<List<SiteTypeDiveTypeLink>>();
    final h = await pump(
      tester,
      own: const ['cave'],
      overrides: [
        siteTypeDiveTypeLinksProvider.overrideWith((ref) => never.future),
      ],
    );
    await tester.tap(inField(find.text('Use site type defaults')));
    await tester.pump();
    expect(h.session.valueOf(siteDiveTypeIdsField), isNull);
  });

  testWidgets('an own list says nothing until the dive types have loaded', (
    tester,
  ) async {
    final never = Completer<List<DiveTypeEntity>>();
    await pump(
      tester,
      own: const ['cave'],
      overrides: [diveTypesProvider.overrideWith((ref) => never.future)],
    );
    expect(inField(find.text('No dive types from this site')), findsNothing);
  });

  testWidgets('Use site type defaults goes back to following', (tester) async {
    final h = await pump(tester, own: const ['cave']);
    await tester.tap(inField(find.text('Use site type defaults')));
    await tester.pumpAndSettle();

    expect(h.session.valueOf(siteDiveTypeIdsField), isNull);
    expect(inField(find.text('From site types: Cavern')), findsOneWidget);
  });

  testWidgets('an own empty list reads differently from following', (
    tester,
  ) async {
    await pump(tester, own: const []);
    expect(inField(find.text('No dive types from this site')), findsOneWidget);
  });

  testWidgets('the following line follows the sitting site types', (
    tester,
  ) async {
    final h = await pump(tester);
    final at = DateTime(2026);
    siteTypesList.set(h.session, [
      SiteTypeEntity(
        id: 'wreck',
        name: 'Wreck',
        isBuiltIn: true,
        createdAt: at,
        updatedAt: at,
      ),
    ]);
    await tester.pumpAndSettle();

    expect(inField(find.text('From site types: Wreck')), findsOneWidget);
  });

  testWidgets('an id the diver no longer has shows no chip', (tester) async {
    await pump(tester, own: const ['gone_x1', 'cave']);
    final selected = tester
        .widgetList<FilterChip>(inField(find.byType(FilterChip)))
        .where((c) => c.selected);
    expect(selected, hasLength(1));
    expect(chip(tester, 'Cave').selected, isTrue);
  });

  testWidgets('a hidden dive type shows, marked, only while it is chosen', (
    tester,
  ) async {
    await pump(
      tester,
      own: const ['cave'],
      overrides: [
        hiddenBuiltInIdsProvider(
          BuiltInCatalog.diveTypes,
        ).overrideWithValue(const {'cave', 'night'}),
      ],
    );
    expect(chip(tester, 'Cave (hidden)').selected, isTrue);
    expect(inField(find.widgetWithText(FilterChip, 'Night')), findsNothing);
    expect(
      inField(find.widgetWithText(FilterChip, 'Night (hidden)')),
      findsNothing,
    );
  });

  testWidgets('a library reader sees the list but cannot change it', (
    tester,
  ) async {
    await pump(tester, own: const ['cave'], reader: true);
    expect(chip(tester, 'Cave').onSelected, isNull);
    expect(inField(find.text('Use site type defaults')), findsNothing);
  });
}
