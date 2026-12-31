import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/query/presentation/providers/query_name_index_provider.dart';
import 'package:submersion/features/rules/presentation/pages/rule_edit_page.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/settings_legacy_links.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/record_sitting_exit_blocker.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_database.dart';
import '../rules_fixture.dart';
import 'rules_test_app.dart';

/// The rule editor as an Android phone reaches it (issue #5497): Settings,
/// the Manage section, Rules, then a new rule, each pushed on the last.
///
/// The on-screen keyboard opening or closing changes the window, and with it
/// MediaQuery. That is no navigation: it neither asks about unsaved changes
/// nor closes the editor or a sheet open over it.
void main() {
  setUp(() async {
    final db = await setUpTestDatabase();
    await seedRuleDivers(db, ['me']);
  });
  tearDown(tearDownTestDatabase);

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: '/settings',
      routes: [
        ShellRoute(
          builder: (_, _, child) => Scaffold(body: child),
          routes: [
            GoRoute(
              path: '/settings',
              builder: (_, _) => const Text('SETTINGS'),
              routes: [
                GoRoute(
                  path: 'section/:sectionId',
                  // The app's own redirect for this route.
                  redirect: settingsSectionRedirect,
                  builder: (_, _) => const Text('MANAGE'),
                ),
              ],
            ),
            GoRoute(path: '/rules', builder: (_, _) => const Text('LIST')),
            GoRoute(
              path: '/rules/new',
              onExit: confirmLeaveRecordSitting,
              builder: (_, _) => const RuleEditPage(),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          currentDiverIdProvider.overrideWith(
            (ref) => MockCurrentDiverIdNotifier(),
          ),
          validatedCurrentDiverIdProvider.overrideWith(
            (ref) async => ref.watch(currentDiverIdProvider),
          ),
          queryNameIndexProvider.overrideWith((ref) async => kRuleTestNames),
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
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Navigator).first),
    );
    await container.read(currentDiverIdProvider.notifier).setCurrentDiver('me');
    await tester.pumpAndSettle();
    for (final location in ['/settings/section/manage', '/rules']) {
      unawaited(router.push(location));
      await tester.pumpAndSettle();
    }
    unawaited(router.push('/rules/new'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(RuleEditPage), findsOneWidget);
  }

  /// What the keyboard opening does to the window.
  Future<void> keyboardOpens(WidgetTester tester) async {
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
  }

  /// What the keyboard closing does to the window.
  Future<void> keyboardCloses(WidgetTester tester) async {
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
  }

  Future<void> name(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const ValueKey('rule_name')), text);
    await tester.pumpAndSettle();
  }

  Future<void> openFieldPicker(WidgetTester tester) async {
    await tester.tap(find.text('Builder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add condition'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a field'), findsOneWidget);
  }

  /// Types in the picker's search, as the diver does, then picks the one
  /// field it leaves.
  Future<void> searchAndPickMaxDepth(WidgetTester tester) async {
    await tester.enterText(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(TextField),
      ),
      'max',
    );
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsNothing);
    await tester.tap(find.text('Max depth'));
    await tester.pumpAndSettle();
  }

  String typedName(WidgetTester tester) => tester
      .widget<TextField>(find.byKey(const ValueKey('rule_name')))
      .controller!
      .text;

  testWidgets('with a name typed, the keyboard opening and closing asks '
      'nothing and keeps the rule', (tester) async {
    await pump(tester);
    await name(tester, 'Deep');

    await keyboardOpens(tester);
    expect(find.text('Discard changes?'), findsNothing);
    await keyboardCloses(tester);

    expect(find.text('Discard changes?'), findsNothing);
    expect(find.byType(RuleEditPage), findsOneWidget);
    expect(typedName(tester), 'Deep');
  });

  testWidgets('the field picker stays open as its keyboard opens, and '
      'picking Max depth adds the condition', (tester) async {
    await pump(tester);
    await openFieldPicker(tester);

    await keyboardOpens(tester);
    expect(find.text('Choose a field'), findsOneWidget);
    await searchAndPickMaxDepth(tester);
    await keyboardCloses(tester);

    expect(find.text('Discard changes?'), findsNothing);
    expect(find.byType(RuleEditPage), findsOneWidget);
    expect(find.text('Choose a field'), findsNothing);
    expect(find.text('Max depth'), findsOneWidget);
  });

  testWidgets('with a name typed, searching the field picker and picking '
      'Max depth asks nothing and keeps the rule', (tester) async {
    await pump(tester);
    await name(tester, 'Deep');
    await openFieldPicker(tester);

    await keyboardOpens(tester);
    await searchAndPickMaxDepth(tester);
    await keyboardCloses(tester);

    expect(find.text('Discard changes?'), findsNothing);
    expect(find.byType(RuleEditPage), findsOneWidget);
    expect(typedName(tester), 'Deep');
    expect(find.text('Max depth'), findsOneWidget);
  });
}
