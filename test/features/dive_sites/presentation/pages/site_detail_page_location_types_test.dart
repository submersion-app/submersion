import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/database/database.dart' hide DiveSite;
import 'package:submersion/features/dive_sites/data/repositories/site_classification_repository.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_detail_header.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_entity.dart';
import 'package:submersion/features/site_types/presentation/providers/site_type_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/test_database.dart';
import 'site_detail_page_unlock_harness.dart';

/// The Location card edits the site's types it shows (issue #5693), and
/// once closed shows the types held for Save, not those stored.
void main() {
  final l = AppLocalizationsEn();
  final location = l.diveSites_detail_section_location;
  final at = DateTime.utc(2026);
  SiteTypeEntity type(String id, String name) => SiteTypeEntity(
    id: id,
    name: name,
    isBuiltIn: false,
    createdAt: at,
    updatedAt: at,
  );
  final types = [type('t-wreck', 'Old wreck'), type('t-reef', 'House reef')];

  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    await db.customStatement(
      "INSERT INTO dive_sites (id, name, created_at, updated_at) "
      "VALUES ('s1', 'Blue Hole', 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO site_types (id, name, is_built_in, sort_order, "
      "created_at, updated_at) VALUES "
      "('t-wreck', 'Old wreck', 0, 0, 0, 0), "
      "('t-reef', 'House reef', 0, 1, 0, 0)",
    );
    await SiteClassificationRepository().replaceTypes('s1', ['t-wreck']);
  });

  tearDown(tearDownTestDatabase);

  Finder inLocationCard(Finder f) => find.descendant(
    of: find.widgetWithText(Card, location).last,
    matching: f,
  );

  testWidgets('a type ticked on the Location card shows there once it '
      'closes, before Save', (tester) async {
    await pumpSitePage(
      tester,
      extra: [siteTypesProvider.overrideWith((_) async => types)],
    );
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();

    final pencil = find.byTooltip(l.recordEdit_editCardTooltip(location));
    await tester.ensureVisible(pencil);
    await tester.tap(pencil);
    await tester.pumpAndSettle();

    final reef = inLocationCard(find.widgetWithText(FilterChip, 'House reef'));
    await tester.ensureVisible(reef);
    await tester.tap(reef);
    await tester.pumpAndSettle();

    final done = inLocationCard(find.text(l.common_action_done));
    await tester.ensureVisible(done);
    await tester.tap(done);
    await tester.pumpAndSettle();

    expect(inLocationCard(find.text('Old wreck, House reef')), findsOneWidget);
    // Held: nothing written yet.
    final stored = await SiteClassificationRepository().getTypesForSite('s1');
    expect(stored.map((t) => t.id), ['t-wreck']);
  });

  testWidgets('the header follows each type change while the Location '
      'editor is open', (tester) async {
    await pumpSitePage(
      tester,
      extra: [siteTypesProvider.overrideWith((_) async => types)],
    );
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();

    final pencil = find.byTooltip(l.recordEdit_editCardTooltip(location));
    await tester.ensureVisible(pencil);
    await tester.tap(pencil);
    await tester.pumpAndSettle();

    Future<void> tapChip(String name) async {
      final chip = inLocationCard(find.widgetWithText(FilterChip, name));
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pumpAndSettle();
    }

    Finder inHeader(String text) => find.descendant(
      of: find.byType(SiteDetailHeader),
      matching: find.text(text),
    );

    await tapChip('House reef');
    expect(inHeader('House reef'), findsOneWidget);

    // A second change, with the Location card already marked changed.
    await tapChip('Old wreck');
    expect(inHeader('Old wreck'), findsNothing);
    expect(inHeader('House reef'), findsOneWidget);
  });

  testWidgets('Manage on the Location card opens the site types page', (
    tester,
  ) async {
    await pumpSitePage(
      tester,
      initialLocation: '/root-site',
      extraRoutes: [
        GoRoute(
          path: '/site-types',
          builder: (_, _) => const Scaffold(body: Text('site types page')),
        ),
      ],
      extra: [siteTypesProvider.overrideWith((_) async => types)],
    );
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();

    final pencil = find.byTooltip(l.recordEdit_editCardTooltip(location));
    await tester.ensureVisible(pencil);
    await tester.tap(pencil);
    await tester.pumpAndSettle();

    final manage = inLocationCard(
      find.text(l.diveSites_edit_typeTags_manageTypes),
    );
    await tester.ensureVisible(manage);
    await tester.tap(manage);
    await tester.pumpAndSettle();

    expect(find.text('site types page'), findsOneWidget);
  });
}
