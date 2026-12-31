import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/safety/presentation/pages/incident_edit_page.dart';
import 'package:submersion/features/safety/presentation/providers/incident_providers.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_action.dart';

import '../../../../helpers/l10n_test_helpers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';
import 'incident_edit_page_fakes.dart';

/// Reports are private to their diver: the edit page checks the owner as it
/// loads, and again in Save's and Delete's writes.
void main() {
  // Save runs in one transaction, so the editor needs a database.
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  // Reports are private: the lists that link here leave another profile's
  // out, and its id opened directly must not show or edit it either.
  for (final (owner, opens) in [('other', false), ('me', true)]) {
    testWidgets('a report owned by "$owner" opens for "me": $opens', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            incidentRepositoryProvider.overrideWithValue(
              FakeIncidentRepository(result: existingIncident(diverId: owner)),
            ),
            validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
          ],
          child: localizedMaterialApp(
            locale: const Locale('en'),
            home: const IncidentEditPage(incidentId: 'i1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final narrative = find.text('Free-flow at 18 m; switched to buddy octo.');
      expect(narrative, opens ? findsOneWidget : findsNothing);
      expect(
        find.text('Near-miss report not found'),
        opens ? findsNothing : findsOneWidget,
      );
    });
  }

  // The editor checks who owns the report as it loads; another diver made
  // active, or a report taken over meanwhile, must not let a later Delete
  // or Save act on it.
  group('a report that is no longer the diver\'s', () {
    Widget page(FakeIncidentRepository repo) => testAppRouter(
      locale: const Locale('en'),
      overrides: [
        incidentRepositoryProvider.overrideWithValue(repo),
        validatedCurrentDiverIdProvider.overrideWith(
          (ref) async => ref.watch(_diver),
        ),
      ],
      router: routerFor(const IncidentEditPage(incidentId: 'i1')),
    );

    testWidgets('a diver switch while Delete asks deletes nothing', (
      tester,
    ) async {
      useTallSurface(tester);
      final repo = FakeIncidentRepository(
        result: existingIncident(diverId: 'me'),
      );
      await tester.pumpWidget(page(repo));
      await tester.pumpAndSettle();

      await openDeleteFromMenu(tester);
      ProviderScope.containerOf(
        tester.element(find.byType(IncidentEditPage)),
      ).read(_diver.notifier).set('other');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(repo.deletedId, isNull);
    });

    testWidgets('a report another diver owns by Delete is kept, and says so', (
      tester,
    ) async {
      useTallSurface(tester);
      final repo = FakeIncidentRepository(
        result: existingIncident(diverId: 'me'),
      );
      await tester.pumpWidget(page(repo));
      await tester.pumpAndSettle();

      await openDeleteFromMenu(tester);
      // Taken over while the dialog asked (a sync, say).
      repo.result = existingIncident(diverId: 'other');
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(repo.deletedId, isNull);
      expect(find.text('Near-miss report not found'), findsOneWidget);
    });

    testWidgets('a report taken over between the check and the delete is '
        'kept', (tester) async {
      useTallSurface(tester);
      final repo = FakeIncidentRepository(
        result: existingIncident(diverId: 'me'),
      )..ownerAtDelete = 'other';
      await tester.pumpWidget(page(repo));
      await tester.pumpAndSettle();

      await openDeleteFromMenu(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(repo.deletedId, isNull);
      expect(find.text('Near-miss report not found'), findsOneWidget);
    });

    testWidgets('a report deleted elsewhere between the check and the '
        'delete leaves the page as deleted', (tester) async {
      useTallSurface(tester);
      final repo = FakeIncidentRepository(
        result: existingIncident(diverId: 'me'),
      )..goneAtDelete = true;
      await tester.pumpWidget(page(repo));
      await tester.pumpAndSettle();

      await openDeleteFromMenu(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      // Gone either way: nothing left to keep, and nothing to say so about.
      expect(find.text('Near-miss report not found'), findsNothing);
      expect(find.text('LIST'), findsOneWidget);
    });

    testWidgets('a report taken over between Save\'s check and its write '
        'is not written', (tester) async {
      useTallSurface(tester);
      final repo = FakeIncidentRepository(
        result: existingIncident(diverId: 'me'),
      )..ownerAtWrite = 'other';
      await tester.pumpWidget(page(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Equipment'));
      await tester.pump();
      await tester.tap(find.widgetWithText(RecordEditAction, 'Save'));
      await tester.pumpAndSettle();

      expect(repo.changes, isNull);
      expect(find.text('Near-miss report not found'), findsOneWidget);
    });

    testWidgets('a report deleted while Delete asks leaves the page with '
        'nothing more deleted', (tester) async {
      useTallSurface(tester);
      final repo = FakeIncidentRepository(
        result: existingIncident(diverId: 'me'),
      );
      await tester.pumpWidget(page(repo));
      await tester.pumpAndSettle();

      await openDeleteFromMenu(tester);
      // Deleted while the dialog asked (a sync, say).
      repo.result = null;
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      // Gone already: no delete runs, and with it no check of an owner.
      expect(repo.deleteCalls, 0);
      expect(find.text('LIST'), findsOneWidget);
    });

    testWidgets('a report another diver owns by Save is not written', (
      tester,
    ) async {
      useTallSurface(tester);
      final repo = FakeIncidentRepository(
        result: existingIncident(diverId: 'me'),
      );
      await tester.pumpWidget(page(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Equipment'));
      await tester.pump();
      // Taken over while the page was open (a sync, say).
      repo.result = existingIncident(diverId: 'other');
      await tester.tap(find.widgetWithText(RecordEditAction, 'Save'));
      await tester.pumpAndSettle();

      expect(repo.changes, isNull);
      expect(find.text('Near-miss report not found'), findsOneWidget);
    });
  });
}

/// Stands in for the active diver, so a test can switch it.
class _Diver extends Notifier<String> {
  @override
  String build() => 'me';

  void set(String id) => state = id;
}

final _diver = NotifierProvider<_Diver, String>(_Diver.new);
