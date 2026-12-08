import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_editor_rows.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/test_app.dart';

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The phone's Plan tab shows these rows above the segments (issue #5534).
Future<ProviderContainer> _open(
  WidgetTester tester, {
  required bool locked,
}) async {
  tester.view.physicalSize = const Size(400, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    testApp(
      overrides: [
        settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
      ],
      child: SingleChildScrollView(child: OverheadEditorRows(locked: locked)),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(OverheadEditorRows)),
  );
}

void main() {
  testWidgets('the toggle opens the overhead section', (tester) async {
    final container = await _open(tester, locked: false);
    expect(find.byKey(const Key('overheadSection')), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('overheadToggle')),
        matching: find.byType(Switch),
      ),
    );
    await tester.pumpAndSettle();

    expect(container.read(divePlanNotifierProvider).overhead?.enabled, isTrue);
    expect(find.byKey(const Key('overheadSection')), findsOneWidget);
  });

  testWidgets('a locked plan shows its section without the toggle', (
    tester,
  ) async {
    final container = await _open(tester, locked: true);
    container.read(divePlanNotifierProvider.notifier).setOverheadEnabled(true);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('overheadToggle')), findsNothing);
    expect(find.byKey(const Key('overheadSection')), findsOneWidget);
  });
}
