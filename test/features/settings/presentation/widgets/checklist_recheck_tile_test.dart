import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/pre_dive/domain/checklist_recheck_pause.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/checklist_recheck_tile.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

Future<MockSettingsNotifier> _pump(
  WidgetTester tester, {
  AppSettings settings = const AppSettings(),
  Size size = const Size(500, 800),
  double textScale = 1,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final notifier = MockSettingsNotifier(settings);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [settingsProvider.overrideWith((ref) => notifier)],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const Scaffold(body: ChecklistRecheckTile()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return notifier;
}

void main() {
  testWidgets('shows the current choice and writes a new one', (tester) async {
    final notifier = await _pump(tester);
    expect(find.text('Re-check after a pause'), findsOneWidget);
    expect(find.text('For checklists run in strict order'), findsOneWidget);

    await tester.tap(find.text('10 minutes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Off').last);
    await tester.pumpAndSettle();

    expect(notifier.state.checklistRecheckPause, ChecklistRecheckPause.off);
  });

  testWidgets('offers all five choices', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('10 minutes'));
    await tester.pumpAndSettle();
    for (final label in ['Off', '5 minutes', '15 minutes', '30 minutes']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
  });

  testWidgets('fits a narrow phone at twice the text size', (tester) async {
    await _pump(tester, size: const Size(320, 800), textScale: 2);
    expect(tester.takeException(), isNull);
  });
}
