import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/sync/conflict_reference.dart';
import 'package:submersion/features/change_log/domain/entities/change_log_event.dart';
import 'package:submersion/features/change_log/presentation/providers/change_log_providers.dart';
import 'package:submersion/features/change_log/presentation/widgets/change_log_undo_by_dive.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The dives of an entry to undo one by one (issue #5127), from a few to
/// the thousands a run over a whole logbook files.
void main() {
  late Set<ChangeLogRoot>? popped;
  late List<ChangeLogRoot> named;

  List<ChangeLogDiveShare> dives(int count) => [
    for (var i = 0; i < count; i++)
      (root: (table: 'dives', id: 'd$i'), records: i % 3 + 1),
  ];

  Future<void> open(WidgetTester tester, List<ChangeLogDiveShare> list) async {
    popped = null;
    named = [];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          changeLogRootNameProvider.overrideWith((ref, root) async {
            named.add(root);
            return ConflictReference(
              field: 'diveId',
              targetType: 'dives',
              recordId: root.id,
              name: 'Reef ${root.id}',
            );
          }),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => popped = await showDialog(
                context: context,
                builder: (_) => ChangeLogDivePickerDialog(dives: list),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('thousands of dives open at once, built and named only as far '
      'as they are seen', (tester) async {
    await open(tester, dives(3000));

    expect(find.byType(CheckboxListTile), findsWidgets);
    // A few rows on screen, not three thousand.
    expect(
      tester.widgetList(find.byType(CheckboxListTile)).length,
      lessThan(30),
    );
    expect(named.length, lessThan(30));
    expect(find.text('Reef d0'), findsOne);
  });

  testWidgets('Select all takes every dive, and again none', (tester) async {
    await open(tester, dives(3000));
    final all = find.byKey(const ValueKey('change_log_undo_by_dive_all'));
    final go = find.byKey(const ValueKey('change_log_undo_by_dive_go'));

    await tester.tap(all);
    await tester.pump();
    await tester.tap(all);
    await tester.pump();
    expect(tester.widget<FilledButton>(go).onPressed, isNull);

    await tester.tap(all);
    await tester.pump();
    await tester.tap(go);
    await tester.pumpAndSettle();

    expect(popped, hasLength(3000));
  });

  testWidgets('one ticked shows Select all as partly done', (tester) async {
    await open(tester, dives(3));

    await tester.tap(find.byKey(const ValueKey('change_log_undo_by_dive_d1')));
    await tester.pump();

    final all = tester.widget<CheckboxListTile>(
      find.byKey(const ValueKey('change_log_undo_by_dive_all')),
    );
    expect(all.value, isNull);
    expect(find.text('2 changes'), findsOne);

    await tester.tap(find.byKey(const ValueKey('change_log_undo_by_dive_go')));
    await tester.pumpAndSettle();
    expect(popped, {(table: 'dives', id: 'd1')});
  });

  testWidgets('a dive that cannot be named reads as a dive', (tester) async {
    popped = null;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          changeLogRootNameProvider.overrideWith((ref, root) async => null),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: ChangeLogDivePickerDialog(dives: dives(2))),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Dive'), findsNWidgets(2));
  });
}
