import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/marine_life/presentation/pages/species_detail_page.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_pane_header.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import 'species_detail_page_unlock_harness.dart';

/// Pumps the page as a pane with [species] standing in for the stored
/// record, before it has a record to show.
Future<void> pumpSpeciesPageState(WidgetTester tester, Override species) async {
  final overrides = await getBaseOverrides();
  await tester.pumpWidget(
    testApp(
      locale: const Locale('en'),
      overrides: [...overrides, species],
      child: const Scaffold(
        body: SpeciesDetailPage(speciesId: 'manta', embedded: true),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

/// The species page as a details pane beside the species list (issue #5531).
void main() {
  final l = AppLocalizationsEn();
  final menu = find.byKey(const ValueKey('species_detail_menu'));

  testWidgets('embedded draws no back arrow and no Scaffold of its own', (
    tester,
  ) async {
    await pumpSpeciesPage(tester, embedded: true);

    expect(find.byIcon(Icons.arrow_back), findsNothing);
    expect(find.byType(AppBar), findsNothing);
    // The list's Scaffold holds the pane; the page draws none of its own.
    expect(
      find.descendant(
        of: find.byType(SpeciesDetailPage),
        matching: find.byType(Scaffold),
      ),
      findsNothing,
    );
    expect(find.text('Manta'), findsWidgets);
  });

  testWidgets('embedded keeps the lock and the menu', (tester) async {
    await pumpSpeciesPage(tester, embedded: true);

    expect(menu, findsOneWidget);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
  });

  testWidgets('unlocking in the pane shows Cancel and Save in its header', (
    tester,
  ) async {
    await pumpSpeciesPage(tester, embedded: true);
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();

    expect(find.byType(RecordEditPaneHeader), findsOneWidget);
    expect(find.byType(AppBar), findsNothing);
  });

  testWidgets('embedded delete calls onDeleted and does not navigate', (
    tester,
  ) async {
    var deleted = 0;
    final harness = await pumpSpeciesPage(
      tester,
      embedded: true,
      onDeleted: () => deleted++,
    );
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
    await tester.tap(menu.last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.marineLife_speciesManage_deleteButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.marineLife_speciesManage_deleteButton).last);
    await tester.pumpAndSettle();

    expect(harness.species.deleted, ['manta']);
    expect(deleted, 1);
    expect(tester.takeException(), isNull);
  });

  for (final (name, override) in [
    (
      'loading',
      speciesProvider(
        'manta',
      ).overrideWith((ref) => Completer<Species?>().future),
    ),
    (
      'error',
      speciesProvider(
        'manta',
      ).overrideWith((ref) async => throw StateError('broken')),
    ),
    ('not found', speciesProvider('manta').overrideWith((ref) async => null)),
  ]) {
    testWidgets('embedded $name state has no app bar', (tester) async {
      await pumpSpeciesPageState(tester, override);

      expect(find.byType(AppBar), findsNothing);
      expect(find.byIcon(Icons.arrow_back), findsNothing);
    });
  }
}
