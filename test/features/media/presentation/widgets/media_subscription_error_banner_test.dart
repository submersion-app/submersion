import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/features/media/data/parsers/manifest_format.dart';
import 'package:submersion/features/media/data/repositories/manifest_subscription_repository.dart';
import 'package:submersion/features/media/data/synology/synology_album_source.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/widgets/media_subscription_error_banner.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/l10n_test_helpers.dart';

ManifestSubscription _sub(
  String id, {
  String? lastError,
  bool isActive = true,
  bool named = true,
  String? displayName,
  String? manifestUrl,
}) {
  final epoch = DateTime.utc(2026, 4, 28);
  return ManifestSubscription(
    id: id,
    manifestUrl: manifestUrl ?? 'https://example.com/feed-$id',
    format: ManifestFormat.json,
    displayName: named ? 'Album $id' : displayName,
    pollIntervalSeconds: 86400,
    isActive: isActive,
    createdAt: epoch,
    updatedAt: epoch,
    lastError: lastError,
  );
}

class _FakeRepo implements ManifestSubscriptionRepository {
  _FakeRepo(this.subs, {this.fail = false});
  final List<ManifestSubscription> subs;
  final bool fail;

  @override
  Stream<void> watchSubscriptionsChanges() => const Stream.empty();

  @override
  Future<List<ManifestSubscription>> listAllActive() async {
    if (fail) throw StateError('no database');
    return subs;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} not stubbed');
}

Future<void> _pump(
  WidgetTester tester,
  List<ManifestSubscription> subs, {
  bool fail = false,
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        manifestSubscriptionRepositoryProvider.overrideWithValue(
          _FakeRepo(subs, fail: fail),
        ),
      ],
      child: localizedMaterialApp(
        locale: locale,
        home: const Scaffold(body: MediaSubscriptionErrorBanner()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final banner = find.byKey(const Key('mediaSubscriptionErrorBanner'));

  testWidgets('hidden while every subscription polls fine', (tester) async {
    await _pump(tester, [_sub('1'), _sub('2')]);
    expect(banner, findsNothing);
  });

  testWidgets('names a failing subscription and its error', (tester) async {
    await _pump(tester, [
      _sub('1'),
      _sub('2', lastError: 'Album format not recognised'),
    ]);
    expect(banner, findsOneWidget);
    expect(find.textContaining('"Album 2"'), findsOneWidget);
    expect(find.textContaining('Album format not recognised'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('an unnamed subscription is named by its link, no scheme', (
    tester,
  ) async {
    for (final name in [null, '']) {
      await _pump(tester, [
        _sub('3', lastError: 'x', named: false, displayName: name),
      ]);
      expect(find.textContaining('"example.com/feed-3"'), findsOneWidget);
      expect(find.textContaining('https://'), findsNothing);
    }
  });

  testWidgets('counts several failing subscriptions', (tester) async {
    await _pump(tester, [_sub('1', lastError: 'a'), _sub('2', lastError: 'b')]);
    expect(find.textContaining('2 photo subscriptions'), findsOneWidget);
  });

  testWidgets('reads in the diver\'s language, the app\'s own errors too', (
    tester,
  ) async {
    await _pump(tester, [
      _sub('1', lastError: kSynologyPasswordMissingMessage),
    ], locale: const Locale('de'));
    expect(
      find.text(
        'Das Foto-Abo „Album 1“ konnte nicht aktualisiert werden: '
        'Diese Synology-Photos-Freigabe braucht ihr Passwort.',
      ),
      findsOneWidget,
    );
    expect(find.text('Öffnen'), findsOneWidget);
  });

  testWidgets('an unreadable database shows no banner', (tester) async {
    await _pump(tester, [_sub('1', lastError: 'x')], fail: true);
    expect(banner, findsNothing);
  });

  test('a paused subscription is not reported', () {
    expect(
      failingSubscriptions([_sub('1', lastError: 'x', isActive: false)]),
      isEmpty,
    );
  });

  group(
    'Open leads where the failing subscription is listed (issue #5984)',
    () {
      Future<void> pumpRouted(
        WidgetTester tester,
        List<ManifestSubscription> subs,
      ) async {
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  const Scaffold(body: MediaSubscriptionErrorBanner()),
            ),
            GoRoute(
              path: '/settings/media-sources/synology',
              builder: (_, _) => const Scaffold(body: Text('SYNOLOGY_PAGE')),
            ),
            GoRoute(
              path: '/settings/media-sources/network-sources',
              builder: (_, _) => const Scaffold(body: Text('NETWORK_PAGE')),
            ),
          ],
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              manifestSubscriptionRepositoryProvider.overrideWithValue(
                _FakeRepo(subs),
              ),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(TextButton));
        await tester.pumpAndSettle();
      }

      testWidgets('a shared album opens the Synology Photos page', (
        tester,
      ) async {
        await pumpRouted(tester, [
          _sub(
            '1',
            lastError: 'Synology error 150',
            manifestUrl: 'https://nas.example.com/mo/sharing/code1',
          ),
        ]);
        expect(find.text('SYNOLOGY_PAGE'), findsOneWidget);
      });

      testWidgets('a feed opens Network sources', (tester) async {
        await pumpRouted(tester, [_sub('1', lastError: 'HTTP 500')]);
        expect(find.text('NETWORK_PAGE'), findsOneWidget);
      });
    },
  );
}
