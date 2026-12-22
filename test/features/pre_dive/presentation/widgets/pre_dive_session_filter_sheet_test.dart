import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';
import 'package:submersion/features/pre_dive/domain/models/pre_dive_session_filter.dart';
import 'package:submersion/features/pre_dive/presentation/providers/pre_dive_providers.dart';
import 'package:submersion/features/pre_dive/presentation/widgets/pre_dive_session_filter_sheet.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

const _checklistAll = ValueKey('pre_dive_filter_checklist_all');
const _statusAll = ValueKey('pre_dive_filter_status_all');

/// Opens the sheet over a list holding [filter] and returns the container.
Future<ProviderContainer> _open(
  WidgetTester tester, {
  PreDiveSessionFilter filter = const PreDiveSessionFilter(),
  List<String> names = const ['Boat', 'Shore'],
}) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final base = await getBaseOverrides();
  final container = ProviderContainer(
    overrides: [
      ...base.cast(),
      preDiveSessionTemplateNamesProvider.overrideWithValue(names),
    ],
  );
  addTearDown(container.dispose);
  container.read(preDiveSessionFilterProvider.notifier).state = filter;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => const PreDiveSessionFilterSheet(),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return container;
}

bool _allSelected(WidgetTester tester, Key key) => tester
    .widget<FilterChip>(
      find.descendant(of: find.byKey(key), matching: find.byType(FilterChip)),
    )
    .selected;

void main() {
  group('All chips (issue #2028)', () {
    testWidgets('lead both rows, ticked with nothing chosen', (tester) async {
      await _open(tester);
      expect(_allSelected(tester, _checklistAll), isTrue);
      expect(_allSelected(tester, _statusAll), isTrue);
    });

    testWidgets('the checklist All chip clears only checklists', (
      tester,
    ) async {
      final container = await _open(
        tester,
        filter: const PreDiveSessionFilter(
          templateNames: {'Boat'},
          statuses: {PreDiveSessionStatus.completed},
        ),
      );
      expect(_allSelected(tester, _checklistAll), isFalse);
      await tester.tap(find.byKey(_checklistAll));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      final applied = container.read(preDiveSessionFilterProvider);
      expect(applied.templateNames, isEmpty);
      expect(applied.statuses, {PreDiveSessionStatus.completed});
    });

    testWidgets('the status All chip clears only statuses', (tester) async {
      final container = await _open(
        tester,
        filter: const PreDiveSessionFilter(
          templateNames: {'Boat'},
          statuses: {PreDiveSessionStatus.completed},
        ),
      );
      expect(_allSelected(tester, _statusAll), isFalse);
      await tester.tap(find.byKey(_statusAll));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      final applied = container.read(preDiveSessionFilterProvider);
      expect(applied.statuses, isEmpty);
      expect(applied.templateNames, {'Boat'});
    });

    testWidgets('a held checklist with no sessions left keeps its row', (
      tester,
    ) async {
      final container = await _open(
        tester,
        filter: const PreDiveSessionFilter(templateNames: {'Boat'}),
        names: const [],
      );
      expect(_allSelected(tester, _checklistAll), isFalse);
      await tester.tap(find.byKey(_checklistAll));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      final applied = container.read(preDiveSessionFilterProvider);
      expect(applied.templateNames, isEmpty);
    });

    testWidgets('no sessions and nothing held hides the checklist row', (
      tester,
    ) async {
      await _open(tester, names: const []);
      expect(find.byKey(_checklistAll), findsNothing);
    });
  });
}
