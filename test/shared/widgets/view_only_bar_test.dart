import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/sync/library_moved.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/view_only_bar.dart';

import '../../helpers/global_test_defaults.dart';
import '../../helpers/main_scaffold_stubs.dart';

class _Sync extends StateNotifier<SyncState> implements SyncNotifier {
  _Sync(super.initial);

  int updates = 0;

  void show(SyncState next) => state = next;

  @override
  Future<void> performSync({bool auto = false}) async => updates++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The bar a view-only browser shows above every page (issue #4165).
void main() {
  setUp(() => ViewOnlyMode.instance.debugActive = true);
  tearDown(applyGlobalTestDefaults);

  SyncState updated(Duration ago, {ViewOnlyBehind? behind}) => SyncState(
    status: SyncStatus.success,
    lastSync: DateTime.now().subtract(ago),
    behind: behind,
  );

  const phone = Size(375, 812);
  const desktop = Size(1280, 800);

  Future<_Sync> pumpShell(
    WidgetTester tester,
    SyncState state, {
    Size size = phone,
  }) async {
    final sync = _Sync(state);
    await pumpMainScaffoldShell(
      tester,
      size: size,
      page: const Scaffold(body: SizedBox.expand(key: ValueKey('page'))),
      overrides: [syncStateProvider.overrideWith((ref) => sync)],
    );
    return sync;
  }

  final refresh = find.byTooltip('Update now');

  for (final (name, size) in [('phone', phone), ('desktop', desktop)]) {
    testWidgets('says what this browser is and when it was updated, '
        'on a $name', (tester) async {
      final sync = await pumpShell(
        tester,
        updated(const Duration(minutes: 5)),
        size: size,
      );

      expect(find.text('View only'), findsOneWidget);
      expect(find.textContaining('Last updated: 5'), findsOneWidget);
      expect(
        tester.getRect(find.byType(ViewOnlyBar)).bottom,
        tester.getRect(find.byKey(const ValueKey('page'))).top,
      );

      await tester.tap(refresh);
      expect(sync.updates, 1);
    });
  }

  testWidgets('a browser that may edit has no bar', (tester) async {
    ViewOnlyMode.instance.debugActive = false;
    await pumpShell(tester, updated(Duration.zero));

    expect(find.byType(ViewOnlyBar), findsNothing);
  });

  testWidgets('the time keeps up while the page stays open', (tester) async {
    await pumpShell(tester, updated(const Duration(seconds: 1)));
    expect(find.text('Last updated: Just now'), findsOneWidget);

    var ago = const Duration(minutes: 3);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      _bare(
        ViewOnlyBar(now: () => DateTime.now().add(ago)),
        _Sync(updated(Duration.zero)),
      ),
    );
    await tester.pump();
    expect(find.textContaining('Last updated: 3'), findsOneWidget);

    ago = const Duration(minutes: 9);
    await tester.pump(const Duration(minutes: 1));
    expect(find.textContaining('Last updated: 9'), findsOneWidget);
  });

  testWidgets('shows an update under way, and offers no second one', (
    tester,
  ) async {
    final sync = await pumpShell(tester, updated(Duration.zero));
    sync.show(const SyncState(status: SyncStatus.syncing, inFlight: true));
    await tester.pump();

    expect(find.text('Updating'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(refresh, findsNothing);
  });

  testWidgets('says so when it has never been updated', (tester) async {
    await pumpShell(tester, const SyncState());

    expect(find.text('Not updated yet'), findsOneWidget);
  });

  for (final (reason, state) in [
    (
      'an update left something out',
      const SyncState(
        status: SyncStatus.success,
        behind: ViewOnlyBehind.incomplete,
      ),
    ),
    ('the last update failed', const SyncState(status: SyncStatus.error)),
    ('the passphrase is missing', const SyncState(needsPassphrase: true)),
    (
      'the library moved to another account',
      const SyncState(
        status: SyncStatus.success,
        movedMarker: LibraryMovedMarker(
          movedAt: 1,
          toProviderId: 'googledrive',
          deviceId: 'd1',
        ),
      ),
    ),
  ]) {
    testWidgets('says it is not up to date when $reason', (tester) async {
      await pumpShell(tester, state);

      expect(find.text('Not fully up to date'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    });
  }

  testWidgets('the message opens the Sync page, which says why', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: ViewOnlyBar()),
        ),
        GoRoute(
          path: '/settings/cloud-sync',
          builder: (_, _) => const Text('the Sync page'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          syncStateProvider.overrideWith(
            (ref) => _Sync(const SyncState(status: SyncStatus.error)),
          ),
          settingsProvider.overrideWith(
            (ref) => StubSettingsNotifier(const AppSettings()),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Not fully up to date'));
    await tester.pumpAndSettle();

    expect(find.text('the Sync page'), findsOneWidget);
  });

  testWidgets('the status bar is kept clear once', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 47);
    await pumpShell(tester, updated(Duration.zero));

    final page = find.byKey(const ValueKey('page'));
    expect(tester.getRect(find.text('View only')).top, greaterThan(47));
    expect(MediaQuery.paddingOf(tester.element(page)).top, 0);
  });

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('fits a narrow phone with large text in $locale', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      for (final state in [
        updated(const Duration(minutes: 59)),
        const SyncState(behind: ViewOnlyBehind.incomplete),
      ]) {
        await tester.pumpWidget(
          _bare(const ViewOnlyBar(), _Sync(state), locale: locale, scale: 2),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });
  }
}

Widget _bare(
  Widget bar,
  _Sync sync, {
  Locale locale = const Locale('en'),
  double scale = 1,
}) => ProviderScope(
  key: UniqueKey(),
  overrides: [
    syncStateProvider.overrideWith((ref) => sync),
    settingsProvider.overrideWith(
      (ref) => StubSettingsNotifier(const AppSettings()),
    ),
  ],
  child: MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: Scaffold(body: Column(children: [bar])),
      ),
    ),
  ),
);
