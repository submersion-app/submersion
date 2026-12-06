import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/shared_library/library_edit_stamper.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_classification_repository.dart';
import 'package:submersion/features/dive_sites/data/services/bulk_site_edit_service.dart';
import 'package:submersion/features/dive_sites/presentation/pages/site_bulk_edit_page.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/test_database.dart';

/// Library sites ('lib*') are read-only for the profile; the rest edit.
class _StubStamper extends LibraryEditStamper {
  @override
  Future<bool> mayEdit(String siteId, {String? actingDiverId}) async =>
      !siteId.startsWith('lib');

  @override
  Future<void> stamp(
    String siteId,
    Set<String> fields, {
    String? actingDiverId,
  }) async {}
}

void main() {
  late SharedPreferences prefs;
  late AppDatabase db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = await setUpTestDatabase();
  });
  tearDown(tearDownTestDatabase);

  Future<void> site(String id, {String? region, String? library}) => db
      .into(db.diveSites)
      .insert(
        DiveSitesCompanion.insert(
          id: id,
          name: 'Site $id',
          region: Value(region),
          sharedLibraryId: Value(library),
          createdAt: 1000,
          updatedAt: 1000,
        ),
      );

  Future<String?> region(String id) async => (await (db.select(
    db.diveSites,
  )..where((t) => t.id.equals(id))).getSingle()).region;

  Future<void> pump(
    WidgetTester tester,
    List<String> ids, {
    Size size = const Size(1200, 1000),
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final router = GoRouter(
      initialLocation: '/edit',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) =>
              const Scaffold(body: Center(child: Text('home'))),
          routes: [
            GoRoute(
              path: 'edit',
              builder: (context, state) => SiteBulkEditPage(siteIds: ids),
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
          bulkSiteEditServiceProvider.overrideWithValue(
            BulkSiteEditService(stamper: _StubStamper()),
          ),
        ],
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> switchOn(WidgetTester tester, String field) async {
    final box = find.descendant(
      of: find.byKey(ValueKey('siteBulk_gate_$field')),
      matching: find.byType(Checkbox),
    );
    await tester.ensureVisible(box);
    await tester.tap(box);
    await tester.pumpAndSettle();
  }

  Future<void> saveAndConfirm(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('siteBulk_save')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the count in the title and the three sections', (
    tester,
  ) async {
    await site('a');
    await site('b');
    await pump(tester, ['a', 'b']);
    expect(find.text('Edit 2 sites'), findsOneWidget);
    expect(find.text('Location'), findsOneWidget);
    expect(find.text('Types and tags'), findsOneWidget);
    expect(find.text('Entry and exit'), findsOneWidget);
  });

  testWidgets('switching on region and typing writes it to every site', (
    tester,
  ) async {
    await site('a', region: 'One');
    await site('b');
    await pump(tester, ['a', 'b']);
    await switchOn(tester, 'region');
    await tester.enterText(
      find.byKey(const ValueKey('siteBulk_field_region')),
      'Baja',
    );
    await saveAndConfirm(tester);
    expect(await region('a'), 'Baja');
    expect(await region('b'), 'Baja');
    expect(find.text('Updated 2 sites'), findsOneWidget);
  });

  testWidgets('a library site the profile cannot edit is counted and left '
      'alone', (tester) async {
    await site('a');
    await site('lib1', region: 'Kept', library: 'L');
    await pump(tester, ['a', 'lib1']);
    expect(
      find.text("1 library site you can't edit is skipped"),
      findsOneWidget,
    );
    expect(find.text('Edit 1 site'), findsOneWidget);
    await switchOn(tester, 'region');
    await tester.enterText(
      find.byKey(const ValueKey('siteBulk_field_region')),
      'Baja',
    );
    await saveAndConfirm(tester);
    expect(await region('a'), 'Baja');
    expect(await region('lib1'), 'Kept');
  });

  testWidgets('all sites read-only shows the message and no Save', (
    tester,
  ) async {
    await site('lib1', library: 'L');
    await pump(tester, ['lib1']);
    expect(
      find.textContaining('None of these sites can be edited'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('siteBulk_save')), findsNothing);
    expect(find.text('Edit 1 site'), findsOneWidget);
  });

  testWidgets('Save with nothing switched on says so and writes nothing', (
    tester,
  ) async {
    await site('a', region: 'One');
    await pump(tester, ['a']);
    await tester.tap(find.byKey(const ValueKey('siteBulk_save')));
    await tester.pumpAndSettle();
    expect(
      find.text('Turn on a field to change it on every site.'),
      findsOneWidget,
    );
    expect(find.text('Apply changes?'), findsNothing);
    expect(await region('a'), 'One');
  });

  testWidgets('Undo restores the region', (tester) async {
    await site('a', region: 'One');
    await pump(tester, ['a']);
    await switchOn(tester, 'region');
    await tester.enterText(
      find.byKey(const ValueKey('siteBulk_field_region')),
      'Two',
    );
    await saveAndConfirm(tester);
    expect(await region('a'), 'Two');
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(await region('a'), 'One');
  });

  testWidgets('phone width lays out without overflow', (tester) async {
    await site('a');
    await pump(tester, ['a'], size: const Size(390, 844));
    expect(tester.takeException(), isNull);
    expect(find.text('Edit 1 site'), findsOneWidget);
  });

  testWidgets('two quick chip taps both count', (tester) async {
    await site('a');
    await pump(tester, ['a']);
    await switchOn(tester, 'entry');
    Finder chip(String t) => find.descendant(
      of: find.byKey(const ValueKey('siteBulk_gate_entry')),
      matching: find.text(t),
    );
    await tester.ensureVisible(chip('Shore'));
    await tester.tap(chip('Shore'));
    await tester.tap(chip('Boat'));
    await saveAndConfirm(tester);
    final row = await (db.select(
      db.diveSites,
    )..where((t) => t.id.equals('a'))).getSingle();
    expect(row.entryMethod, 'shore,boat');
  });

  testWidgets('no Undo is offered when no site changed', (tester) async {
    await site('a', region: 'Baja');
    await pump(tester, ['a']);
    await switchOn(tester, 'region');
    await tester.enterText(
      find.byKey(const ValueKey('siteBulk_field_region')),
      'Baja',
    );
    await saveAndConfirm(tester);
    expect(find.text('Updated 0 sites'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('adding a type already on some sites puts it on all', (
    tester,
  ) async {
    await site('a');
    await site('b');
    final classification = SiteClassificationRepository();
    await classification.addTypesToSites({
      'a': ['reef'],
    });
    await pump(tester, ['a', 'b']);
    expect(find.text('on 1 of 2'), findsOneWidget);
    final add = find.descendant(
      of: find.byKey(const ValueKey('siteBulk_types')),
      matching: find.text('Add'),
    );
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.tap(find.descendant(of: dialog, matching: find.text('Reef')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(FilledButton, 'Add'),
      ),
    );
    await tester.pumpAndSettle();
    await saveAndConfirm(tester);
    final types = await classification.getTypeIdsBySite(['a', 'b']);
    expect(types['a'], ['reef']);
    expect(types['b'], ['reef']);
  });
}
