import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/connections/domain/views/highlight_mode.dart';
import 'package:submersion/features/connections/presentation/panel/appearance_section.dart';
import 'package:submersion/features/connections/presentation/providers/connections_display_provider.dart';
import 'package:submersion/features/connections/presentation/providers/connections_view_provider.dart';
import 'package:submersion/features/connections/presentation/widgets/highlight_key.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';

import '../../../../helpers/mock_providers.dart';

Future<ProviderContainer> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final overrides = await getBaseOverrides();
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(child: AppearanceSection(groupCount: 3)),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(Scaffold)));
}

void main() {
  testWidgets('closed by default with its subtitle', (tester) async {
    await _pump(tester);
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Color, layout, labels, lines'), findsOneWidget);
    expect(find.text('Color by'), findsNothing);
    expect(find.text('Layout'), findsNothing);
  });

  testWidgets('tapping opens it and the choice is remembered', (tester) async {
    final c = await _pump(tester);
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    expect(find.text('Color by'), findsOneWidget);
    expect(find.text('Layout'), findsOneWidget);
    expect(c.read(connectionsDisplayProvider).appearanceOpen, isTrue);
    final stored = c
        .read(sharedPreferencesProvider)
        .getString(kConnectionsDisplayKey);
    expect((jsonDecode(stored!) as Map)['appearanceOpen'], isTrue);

    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    expect(find.text('Color by'), findsNothing);
    expect(c.read(connectionsDisplayProvider).appearanceOpen, isFalse);
  });

  testWidgets('two taps before a frame open and close it again', (
    tester,
  ) async {
    final c = await _pump(tester);
    // No frame between the taps, so both reach the same build of the row.
    await tester.tap(find.byKey(const ValueKey('appearance-toggle')));
    await tester.tap(find.byKey(const ValueKey('appearance-toggle')));
    await tester.pumpAndSettle();
    expect(c.read(connectionsDisplayProvider).appearanceOpen, isFalse);
  });

  testWidgets('the group key stays visible while closed', (tester) async {
    final c = await _pump(tester);
    expect(find.byType(HighlightKey), findsNothing);
    await c
        .read(connectionsViewProvider.notifier)
        .update((s) => s.withHighlight(HighlightMode.groups));
    await tester.pumpAndSettle();
    expect(find.text('Color by'), findsNothing);
    expect(find.byType(HighlightKey), findsOneWidget);
  });

  testWidgets('the info button explains the panel', (tester) async {
    await _pump(tester);
    await tester.tap(find.byType(InfoButton));
    await tester.pumpAndSettle();
    expect(find.textContaining('Weighted links'), findsOneWidget);
  });

  testWidgets('a screen reader hears one expandable Appearance button', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);
    expect(
      tester.getSemantics(find.byKey(const ValueKey('appearance-toggle'))),
      matchesSemantics(
        label: 'Appearance\nColor, layout, labels, lines',
        isButton: true,
        hasExpandedState: true,
        hasTapAction: true,
        isFocusable: true,
        hasFocusAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('the toggle stays a full tap target while open', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const ValueKey('appearance-toggle'))).height,
      greaterThanOrEqualTo(kMinInteractiveDimension),
    );
  });
}
