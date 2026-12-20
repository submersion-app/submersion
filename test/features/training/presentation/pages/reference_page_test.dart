import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/router/training_locations.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/training/presentation/pages/flags_page.dart';
import 'package:submersion/features/training/presentation/pages/hand_signals_page.dart';
import 'package:submersion/features/training/presentation/pages/training_page.dart';
import 'package:submersion/features/training/presentation/reference_topics.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// The Reference tab under its real address, with each topic's page under
/// it as the app routes them.
Future<GoRouter> _pump(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1,
  String initialLocation = '/reference',
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/home',
        builder: (_, _) => const Scaffold(body: Text('home')),
      ),
      GoRoute(
        path: TrainingTab.reference.path,
        pageBuilder: (_, _) =>
            trainingHostPage(const TrainingPage(tab: TrainingTab.reference)),
        routes: [referenceTopicRoute()],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

String _location(GoRouter router) =>
    router.routerDelegate.currentConfiguration.uri.toString();

/// The top page's own address: a pushed page leaves [_location] at the page
/// under it.
String _topLocation(GoRouter router) => router.state.uri.toString();

Finder _tile(ReferenceTopic topic) =>
    find.byKey(ValueKey('reference_topic_${topic.id}'));

Future<AppLocalizations> get _en =>
    AppLocalizations.delegate.load(const Locale('en'));

void main() {
  test('every topic has an address of its own under the tab', () {
    for (final topic in ReferenceTopic.values) {
      expect(topic.path, '${TrainingTab.reference.path}/${topic.id}');
      expect(ReferenceTopic.byId(topic.id), topic);
    }
    expect(ReferenceTopic.handSignals.id, 'hand-signals');
    expect(ReferenceTopic.byId('nope'), isNull);
  });

  testWidgets('Flags and shapes is listed after Hand signals', (tester) async {
    await _pump(tester);

    expect(ReferenceTopic.flags.id, 'flags-and-shapes');
    expect(
      tester.getRect(_tile(ReferenceTopic.flags)).top,
      greaterThan(tester.getRect(_tile(ReferenceTopic.handSignals)).top),
    );
  });

  testWidgets('phone: lists every topic with its line', (tester) async {
    await _pump(tester);
    final l10n = await _en;

    for (final topic in ReferenceTopic.values) {
      expect(_tile(topic), findsOneWidget);
      for (final s in [
        referenceTopicTitle(l10n, topic),
        referenceTopicSubtitle(l10n, topic),
      ]) {
        expect(
          find.descendant(of: _tile(topic), matching: find.text(s)),
          findsOneWidget,
        );
      }
    }
    expect(find.byType(HandSignalsPage), findsNothing);
  });

  testWidgets('phone: Flags and shapes opens on its own page', (tester) async {
    final router = await _pump(tester);

    await tester.tap(_tile(ReferenceTopic.flags));
    await tester.pumpAndSettle();

    expect(_topLocation(router), '/reference/flags-and-shapes');
    expect(tester.widget<FlagsPage>(find.byType(FlagsPage)).embedded, isFalse);
  });

  testWidgets('desktop: Flags and shapes selected shows in the pane', (
    tester,
  ) async {
    await _pump(
      tester,
      size: const Size(1400, 900),
      initialLocation: '/reference?selected=flags-and-shapes',
    );

    expect(tester.widget<FlagsPage>(find.byType(FlagsPage)).embedded, isTrue);
    expect(find.byType(HandSignalsPage), findsNothing);
  });

  testWidgets('phone: a topic opens on its own page and Back returns', (
    tester,
  ) async {
    final router = await _pump(tester);

    await tester.tap(_tile(ReferenceTopic.handSignals));
    await tester.pumpAndSettle();

    expect(_topLocation(router), '/reference/hand-signals');
    final page = tester.widget<HandSignalsPage>(find.byType(HandSignalsPage));
    expect(page.embedded, isFalse);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(_location(router), '/reference');
    expect(_tile(ReferenceTopic.handSignals), findsOneWidget);
    expect(find.byType(HandSignalsPage), findsNothing);
  });

  testWidgets('phone: Back from a topic over a pushed tab returns through '
      'the tab to the page it was pushed from', (tester) async {
    final router = await _pump(tester, initialLocation: '/home');
    router.push(TrainingTab.reference.path);
    await tester.pumpAndSettle();

    await tester.tap(_tile(ReferenceTopic.handSignals));
    await tester.pumpAndSettle();
    expect(find.byType(HandSignalsPage), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(_tile(ReferenceTopic.handSignals), findsOneWidget);
    expect(router.canPop(), isTrue, reason: 'Home is still under the tab');

    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('phone at text scale 2 lists topics without overflow', (
    tester,
  ) async {
    await _pump(tester, size: const Size(320, 640), textScale: 2);

    expect(_tile(ReferenceTopic.handSignals), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop: the list and the first topic side by side', (
    tester,
  ) async {
    final router = await _pump(tester, size: const Size(1400, 900));

    expect(_location(router), '/reference?selected=hand-signals');
    final page = tester.widget<HandSignalsPage>(find.byType(HandSignalsPage));
    expect(page.embedded, isTrue);
    final tile = tester.widget<ListTile>(
      find.descendant(
        of: _tile(ReferenceTopic.handSignals),
        matching: find.byType(ListTile),
      ),
    );
    expect(tile.selected, isTrue);
    expect(
      tester.getRect(_tile(ReferenceTopic.handSignals)).right,
      lessThanOrEqualTo(tester.getRect(find.byType(HandSignalsPage)).left),
    );
    expect(find.byKey(const ValueKey('training_section_toggle')), findsWidgets);
  });

  testWidgets('desktop: a selection naming no topic shows the prompt to '
      'choose one', (tester) async {
    final router = await _pump(
      tester,
      size: const Size(1400, 900),
      initialLocation: '/reference?selected=nope',
    );
    final l10n = await _en;

    expect(_location(router), '/reference?selected=nope');
    expect(find.text(l10n.training_reference_pickTopic), findsOneWidget);
    expect(find.byType(HandSignalsPage), findsNothing);
    final tile = tester.widget<ListTile>(
      find.descendant(
        of: _tile(ReferenceTopic.handSignals),
        matching: find.byType(ListTile),
      ),
    );
    expect(tile.selected, isFalse);
  });

  testWidgets('an unknown topic address returns to the list', (tester) async {
    final router = await _pump(tester, initialLocation: '/reference/nope');

    expect(_location(router), '/reference');
    expect(_tile(ReferenceTopic.handSignals), findsOneWidget);
  });
}
