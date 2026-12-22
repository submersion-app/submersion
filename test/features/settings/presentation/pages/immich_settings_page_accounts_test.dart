import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/data/repositories/connected_accounts_repository.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/account_providers.dart';
import 'package:submersion/core/services/accounts/account_credentials_store.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_provider_registry.dart';
import 'package:submersion/core/services/accounts/adapters/immich_account_adapter.dart';
import 'package:submersion/core/services/accounts/connected_account.dart'
    as domain;
import 'package:submersion/features/media/data/services/connector_scan_state.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/settings/presentation/pages/immich_settings_page.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/test_database.dart';
import '../../../../support/fake_keychain_storage.dart';

const _home = 'https://photos.example.test';
const _club = 'https://club.example.test';

/// Ada's server: her user, and two albums.
Future<http.Response> _ada(http.Request request) async =>
    switch (request.url.path) {
      '/api/albums' => http.Response(
        jsonEncode([
          {'id': 'al1', 'albumName': 'Bonaire trip'},
          {'id': 'al2', 'albumName': 'Wrecks'},
        ]),
        200,
      ),
      '/api/partners' => http.Response('[]', 200),
      _ => http.Response(
        jsonEncode({'id': 'u1', 'name': 'Ada', 'email': 'ada@example.test'}),
        200,
      ),
    };

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
}

void main() {
  late InMemoryKeychain keychain;
  late SharedPreferences prefs;

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    keychain = InMemoryKeychain();
  });

  tearDown(() => tearDownTestDatabase());

  /// A synced Immich row; with [signedIn], this device has its key.
  Future<domain.ConnectedAccount> seed(
    WidgetTester tester, {
    required String server,
    required String label,
    bool signedIn = true,
  }) async {
    late domain.ConnectedAccount account;
    await tester.runAsync(() async {
      account = await ConnectedAccountsRepository().create(
        kind: AccountKind.immich,
        label: label,
        accountIdentifier: server,
      );
      if (signedIn) {
        await AccountCredentialsStore(
          storage: keychain,
        ).write(account.id, jsonEncode({'apiKey': 'k'}));
      }
    });
    return account;
  }

  ImmichConnectorState stateOf(domain.ConnectedAccount account) =>
      ImmichConnectorState(prefs: prefs, accountId: account.id);

  Future<void> pumpPage(WidgetTester tester, {String? accountId}) async {
    final client = MockClient(_ada);
    final credentials = AccountCredentialsStore(storage: keychain);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          accountCredentialsStoreProvider.overrideWithValue(credentials),
          accountProviderRegistryProvider.overrideWithValue(
            AccountProviderRegistry([
              ImmichAccountAdapter(
                credentials: credentials,
                httpClient: client,
              ),
            ]),
          ),
          httpClientProvider.overrideWithValue(client),
          sharedPreferencesProvider.overrideWithValue(prefs),
          deviceCapabilitiesProvider.overrideWithValue(
            DeviceCapabilities.web.copyWith(mediaAttach: true),
          ),
        ],
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: GoRouter(
            routes: [
              GoRoute(
                path: '/',
                builder: (_, _) => ImmichSettingsPage(accountId: accountId),
              ),
            ],
          ),
        ),
      ),
    );
    await _settle(tester);
  }

  group("the library's other accounts", () {
    testWidgets('one without its key here is offered its sign-in, on its '
        'own server', (tester) async {
      await seed(tester, server: _club, label: 'Ada @ club', signedIn: false);
      await seed(tester, server: _home, label: 'Ada @ home');
      await pumpPage(tester);

      expect(find.text(_home), findsOneWidget);
      expect(find.text('Ada @ club'), findsOneWidget);
      expect(find.text('Not signed in on this device'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Sign in'));
      await _settle(tester);
      await tester.pump(const Duration(seconds: 1));

      expect(find.widgetWithText(TextField, 'Server address'), findsOneWidget);
      expect(find.widgetWithText(TextField, _club), findsOneWidget);
    });

    testWidgets('one signed in here is not offered', (tester) async {
      await seed(tester, server: _club, label: 'Ada @ club');
      await seed(tester, server: _home, label: 'Ada @ home');
      await pumpPage(tester);

      expect(find.text('Ada @ club'), findsNothing);
      expect(find.text('Sign in'), findsNothing);
    });

    testWidgets('opened for one account, neither the others nor a way back '
        'to its own page show', (tester) async {
      await seed(tester, server: _club, label: 'Ada @ club', signedIn: false);
      final home = await seed(tester, server: _home, label: 'Ada @ home');
      await pumpPage(tester, accountId: home.id);

      expect(find.text(_home), findsOneWidget);
      expect(find.text('Ada @ club'), findsNothing);
      expect(find.text('Connected accounts'), findsNothing);
    });
  });

  testWidgets('a chosen album the server no longer has is dropped when the '
      'choice is saved', (tester) async {
    final home = await seed(tester, server: _home, label: 'Ada @ home');
    await tester.runAsync(() => stateOf(home).setAlbumIds(['gone', 'al2']));
    await pumpPage(tester);
    expect(find.text('2 albums'), findsOneWidget);

    await tester.tap(find.text('Albums to scan'));
    await _settle(tester);
    await tester.tap(find.text('OK'));
    await _settle(tester);

    expect(await tester.runAsync(stateOf(home).albumIds), ['al2']);
    expect(find.text('1 album'), findsOneWidget);
  });

  group('the automatic check', () {
    testWidgets('turned off, drops its kept failure', (tester) async {
      final home = await seed(tester, server: _home, label: 'Ada @ home');
      await tester.runAsync(() => stateOf(home).setLastError('unreachable'));
      await pumpPage(tester);
      expect(find.text('The last automatic check failed'), findsOneWidget);

      await tester.tap(find.text('Check for new photos automatically'));
      await _settle(tester);

      expect(await tester.runAsync(stateOf(home).autoPollEnabled), isFalse);
      expect(await tester.runAsync(stateOf(home).lastError), isNull);
      expect(find.text('The last automatic check failed'), findsNothing);
    });

    testWidgets('turned on, keeps a failure until a check answers', (
      tester,
    ) async {
      final home = await seed(tester, server: _home, label: 'Ada @ home');
      await tester.runAsync(() async {
        await stateOf(home).setAutoPollEnabled(false);
        await stateOf(home).setLastError('unreachable');
      });
      await pumpPage(tester);

      await tester.tap(find.text('Check for new photos automatically'));
      await _settle(tester);

      expect(await tester.runAsync(stateOf(home).autoPollEnabled), isTrue);
      expect(await tester.runAsync(stateOf(home).lastError), 'unreachable');
    });
  });
}
