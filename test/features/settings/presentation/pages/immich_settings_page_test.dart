import 'dart:async';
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
import 'package:submersion/core/services/accounts/account_identity.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_provider_registry.dart';
import 'package:submersion/core/services/accounts/adapters/immich_account_adapter.dart';
import 'package:submersion/core/services/accounts/connected_account.dart'
    as domain;
import 'package:submersion/core/services/immich/immich_api_client.dart';
import 'package:submersion/core/services/immich/immich_models.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/connector_scan_core.dart';
import 'package:submersion/features/media/data/services/connector_scan_state.dart';
import 'package:submersion/features/media/data/services/immich_scan_service.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/settings/domain/data_health/feature_health.dart';
import 'package:submersion/features/settings/domain/data_health/media_health.dart';
import 'package:submersion/features/settings/presentation/pages/immich_settings_page.dart';
import 'package:submersion/features/settings/presentation/providers/data_health_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/data_health/health_symbol.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/test_database.dart';
import '../../../../support/fake_keychain_storage.dart';

const _server = 'https://immich.example.test';
const _key = 'REPLACE_ME';

/// An Immich server: answers `/api/users/me` with [respond].
typedef _Respond = Future<http.Response> Function(http.Request request);

Future<http.Response> _ada(http.Request request) async =>
    request.url.path == '/api/albums'
    ? http.Response(
        jsonEncode([
          {'id': 'al2', 'albumName': 'Wrecks', 'ownerId': 'u1'},
          {'id': 'al1', 'albumName': 'Bonaire trip', 'ownerId': 'u2'},
        ]),
        200,
      )
    : http.Response(
        jsonEncode({'id': 'u1', 'name': 'Ada', 'email': 'ada@example.test'}),
        200,
      );

class _FakeScanService extends ImmichScanService {
  _FakeScanService()
    : super(
        clientFor: (_) async => null,
        mediaRepository: MediaRepository(),
        diveRepository: DiveRepository(),
        enqueueUpload: (_) {},
      );

  int scans = 0;

  @override
  Future<ConnectorScanSummary> scanDives({
    required domain.ConnectedAccount account,
    required List<Dive> dives,
    List<String> albumIds = const [],
    bool includePartners = true,
  }) async {
    scans++;
    return ConnectorScanSummary()
      ..attached = 3
      ..suggested = 1
      ..skippedExisting = 2;
  }
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
}

/// The "Test and save" button; [FilledButton.icon] is a subclass, so match
/// by `is`, not by exact type.
Finder _saveButton() => find.ancestor(
  of: find.text('Test and save'),
  matching: find.byWidgetPredicate((w) => w is FilledButton),
);

Finder _field(String label) => find.widgetWithText(TextField, label);

void main() {
  late InMemoryKeychain keychain;
  late List<http.Request> requests;
  late _FakeScanService scanService;
  late SharedPreferences prefs;

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    keychain = InMemoryKeychain();
    requests = [];
    scanService = _FakeScanService();
  });

  tearDown(() => tearDownTestDatabase());

  Future<void> pumpPage(
    WidgetTester tester, {
    _Respond respond = _ada,
    bool mediaAttach = true,
    Widget? home,
    FeatureHealth? mediaHealth,
    Locale locale = const Locale('en'),
  }) async {
    final client = MockClient((request) {
      requests.add(request);
      return respond(request);
    });
    final credentials = AccountCredentialsStore(storage: keychain);
    await tester.pumpWidget(
      ProviderScope(
        // A failure must show at once, not sit in retries.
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
          immichScanServiceProvider.overrideWithValue(scanService),
          deviceCapabilitiesProvider.overrideWithValue(
            DeviceCapabilities.web.copyWith(mediaAttach: mediaAttach),
          ),
          if (mediaHealth != null)
            mediaHealthProvider.overrideWithValue(mediaHealth),
        ],
        child: MaterialApp.router(
          // Pinned: the assertions match English strings.
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: GoRouter(
            routes: [
              GoRoute(
                path: '/',
                builder: (_, _) => home ?? const ImmichSettingsPage(),
              ),
              GoRoute(
                path: '/settings/connected-accounts/:accountId',
                builder: (_, state) => Scaffold(
                  body: Text('detail ${state.pathParameters['accountId']}'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await settle(tester);
  }

  /// A synced Immich row; with [signedIn], this device also has its key.
  Future<domain.ConnectedAccount> seedAccount(
    WidgetTester tester, {
    bool signedIn = true,
  }) async {
    late domain.ConnectedAccount account;
    await tester.runAsync(() async {
      account = await ConnectedAccountsRepository().create(
        kind: AccountKind.immich,
        label: 'immich.example.test',
        accountIdentifier: _server,
      );
      if (signedIn) {
        await AccountCredentialsStore(
          storage: keychain,
        ).write(account.id, jsonEncode({'apiKey': _key}));
      }
    });
    return account;
  }

  Future<void> fillForm(
    WidgetTester tester, {
    String url = _server,
    String key = _key,
  }) async {
    await tester.enterText(_field('Server address'), url);
    await tester.enterText(_field('API key'), key);
    await tester.pump();
  }

  group('immichErrorText', () {
    final l10n = lookupAppLocalizations(const Locale('en'));

    test('words each Immich error kind', () {
      expect(
        immichErrorText(
          l10n,
          const ImmichApiException(ImmichErrorKind.unreachable),
        ),
        'The server could not be reached',
      );
      expect(
        immichErrorText(
          l10n,
          const ImmichApiException(ImmichErrorKind.keyRejected),
        ),
        'The server did not accept the API key',
      );
      expect(
        immichErrorText(l10n, const ImmichApiException(ImmichErrorKind.tooOld)),
        'This Immich version is too old for Submersion',
      );
      expect(
        immichErrorText(
          l10n,
          const ImmichApiException(ImmichErrorKind.badAnswer),
        ),
        'The address does not answer like an Immich server',
      );
      expect(
        immichErrorText(
          l10n,
          const ImmichApiException(ImmichErrorKind.status, statusCode: 503),
        ),
        'The server answered with error 503',
      );
      expect(
        immichErrorText(l10n, const ImmichApiException(ImmichErrorKind.status)),
        'The server answered with error 0',
      );
    });

    test('words any other error as unreachable, or as [other]', () {
      expect(
        immichErrorText(l10n, StateError('boom')),
        'The server could not be reached',
      );
      expect(immichErrorText(l10n, 'boom', other: 'Other'), 'Other');
    });
  });

  group('sign-in form', () {
    testWidgets('Test and save waits for an address and a key', (tester) async {
      await pumpPage(tester);

      expect(
        find.textContaining('Submersion links the photos'),
        findsOneWidget,
      );
      expect(tester.widget<FilledButton>(_saveButton()).onPressed, isNull);

      await tester.enterText(_field('Server address'), _server);
      await tester.pump();
      expect(tester.widget<FilledButton>(_saveButton()).onPressed, isNull);

      await tester.enterText(_field('API key'), _key);
      await tester.pump();
      expect(tester.widget<FilledButton>(_saveButton()).onPressed, isNotNull);
    });

    testWidgets('warns about an http address only', (tester) async {
      const warning = 'Without https, the API key travels unencrypted';
      await pumpPage(tester);

      await tester.enterText(_field('Server address'), 'http://immich.lan');
      await tester.pump();
      expect(find.text(warning), findsOneWidget);

      await tester.enterText(_field('Server address'), _server);
      await tester.pump();
      expect(find.text(warning), findsNothing);
    });

    testWidgets('rejects an address that is not http or https', (tester) async {
      await pumpPage(tester);
      await fillForm(tester, url: 'ftp://immich.example.test');

      await tester.tap(_saveButton());
      await settle(tester);

      expect(
        find.text('Enter an address that starts with https:// or http://'),
        findsOneWidget,
      );
      expect(requests, isEmpty);
    });

    testWidgets('an edit takes the error away and brings the help back', (
      tester,
    ) async {
      await pumpPage(tester);
      await fillForm(tester, url: 'ftp://immich.example.test');
      await tester.tap(_saveButton());
      await settle(tester);
      String? urlError() => tester
          .widget<TextField>(find.byType(TextField).first)
          .decoration
          ?.errorText;
      expect(urlError(), isNotNull);

      await tester.enterText(_field('Server address'), _server);
      await tester.pump();

      expect(urlError(), isNull);
      expect(
        find.text('Enter an address that starts with https:// or http://'),
        findsNothing,
      );
    });

    testWidgets('a key that answers clears the failure a check kept', (
      tester,
    ) async {
      // The id the save derives for Ada on this server.
      final id = accountIdFor(
        kind: AccountKind.immich,
        naturalKey: immichNaturalKey(_server, 'u1'),
      );
      final state = ImmichConnectorState(prefs: prefs, accountId: id);
      await tester.runAsync(
        () => state.setLastError(
          const ImmichApiException(ImmichErrorKind.keyRejected).toString(),
        ),
      );
      await pumpPage(tester);
      await fillForm(tester);

      await tester.tap(_saveButton());
      await settle(tester);
      await settle(tester);

      expect(await tester.runAsync(state.lastError), isNull);
    });

    testWidgets('a working key saves the account and its key', (tester) async {
      await pumpPage(tester);
      await fillForm(tester, url: '$_server/api/');

      await tester.tap(_saveButton());
      await settle(tester);
      await settle(tester);

      expect(requests.first.url.toString(), '$_server/api/users/me');
      expect(requests.first.headers['x-api-key'], _key);
      expect(find.text('Connected to Immich as Ada'), findsOneWidget);

      final rows = await tester.runAsync(
        () => ConnectedAccountsRepository().getAll(),
      );
      final account = rows!.single;
      expect(account.kind, AccountKind.immich);
      expect(account.accountIdentifier, _server);
      // Its user and server: two users on one server are two accounts.
      expect(account.label, 'Ada @ immich.example.test');
      expect(
        jsonDecode(
          keychain.values[AccountCredentialsStore.keyFor(account.id)]!,
        ),
        {'apiKey': _key},
      );

      // The page now shows the signed-in account.
      expect(find.text('Signed in as Ada'), findsOneWidget);
      expect(find.text('Server address'), findsNothing);
    });

    final failures = <String, _Respond>{
      'The server did not accept the API key': (_) async =>
          http.Response('', 401),
      'This Immich version is too old for Submersion': (_) async =>
          http.Response('', 404),
      'The server answered with error 500': (_) async => http.Response('', 500),
      'The address does not answer like an Immich server': (_) async =>
          http.Response('<html>login</html>', 200),
      'The server could not be reached': (_) async =>
          throw http.ClientException('no route to host'),
    };
    for (final MapEntry(key: message, value: respond) in failures.entries) {
      testWidgets('a failed test shows "$message" and saves nothing', (
        tester,
      ) async {
        await pumpPage(tester, respond: respond);
        await fillForm(tester);

        await tester.tap(_saveButton());
        await settle(tester);

        expect(find.text(message), findsOneWidget);
        // Under the field it is about, as a form field's error: a refused
        // key under the key, the rest under the address.
        final keyRefused = message == 'The server did not accept the API key';
        String? errorOf(Finder field) =>
            tester.widget<TextField>(field).decoration?.errorText;
        expect(
          errorOf(find.byType(TextField).first),
          keyRefused ? isNull : message,
        );
        expect(
          errorOf(find.byType(TextField).last),
          keyRefused ? message : isNull,
        );
        // The form stays, enabled again for another try.
        expect(tester.widget<FilledButton>(_saveButton()).onPressed, isNotNull);
        final rows = await tester.runAsync(
          () => ConnectedAccountsRepository().getAll(),
        );
        expect(rows, isEmpty);
        expect(keychain.values, isEmpty);
      });
    }

    testWidgets('offers the server of a synced account with no key here', (
      tester,
    ) async {
      await seedAccount(tester, signedIn: false);
      await pumpPage(tester);
      await settle(tester);

      final url = tester.widget<TextField>(_field('Server address'));
      expect(url.controller!.text, _server);
      expect(find.text('Signed in as Ada'), findsNothing);
    });

    testWidgets('opened to sign in, it pops with the saved account', (
      tester,
    ) async {
      domain.ConnectedAccount? result;
      var returned = false;
      await pumpPage(
        tester,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showImmichSignInPage(
                  context,
                  serverUrl: _server,
                );
                returned = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await settle(tester);
      // The page route's transition.
      await tester.pump(const Duration(seconds: 1));
      final url = tester.widget<TextField>(_field('Server address'));
      expect(url.controller!.text, _server);

      await tester.enterText(_field('API key'), _key);
      await tester.pump();
      await tester.tap(_saveButton());
      await settle(tester);
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));

      expect(returned, isTrue);
      expect(result?.accountIdentifier, _server);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('leaving while the server answers still saves the key', (
      tester,
    ) async {
      final answer = Completer<void>();
      await pumpPage(
        tester,
        respond: (request) async {
          await answer.future;
          return _ada(request);
        },
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showImmichSignInPage(context),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      await fillForm(tester);
      await tester.tap(_saveButton());
      await tester.pump();

      // The diver leaves before the server answers.
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byType(ImmichSettingsPage), findsNothing);
      answer.complete();
      await settle(tester);
      await settle(tester);

      // An account saved without its key would ask every device to sign in.
      final rows = await tester.runAsync(
        () => ConnectedAccountsRepository().getAll(),
      );
      expect(
        jsonDecode(
          keychain.values[AccountCredentialsStore.keyFor(rows!.single.id)]!,
        ),
        {'apiKey': _key},
      );
    });
  });

  test('an account with no name or email is named by its server', () {
    const nobody = ImmichUser(id: 'u1', name: ' ', email: '');
    expect(immichAccountLabel(_server, nobody), 'immich.example.test');
  });

  // Two servers on one host (a home lab's own and a test instance) must
  // not read as one account.
  test('an account on a server with its own port is named with it', () {
    const ada = ImmichUser(id: 'u1', name: 'Ada', email: '');
    expect(
      immichAccountLabel('http://192.168.1.5:2283', ada),
      'Ada @ 192.168.1.5:2283',
    );
    expect(
      immichAccountLabel('https://immich.example.test', ada),
      'Ada @ immich.example.test',
    );
  });

  group('signed in', () {
    testWidgets('opened for one account, shows that one, not the newest', (
      tester,
    ) async {
      final older = await seedAccount(tester);
      await tester.runAsync(() async {
        final newer = await ConnectedAccountsRepository().create(
          kind: AccountKind.immich,
          label: 'other.example.test',
          accountIdentifier: 'https://other.example.test',
        );
        await AccountCredentialsStore(
          storage: keychain,
        ).write(newer.id, jsonEncode({'apiKey': _key}));
      });
      await pumpPage(tester, home: ImmichSettingsPage(accountId: older.id));
      await settle(tester);

      expect(find.text(_server), findsOneWidget);
      expect(find.text('https://other.example.test'), findsNothing);
    });

    testWidgets('shows the server and the user', (tester) async {
      await seedAccount(tester);
      await pumpPage(tester);
      await settle(tester);

      expect(find.text(_server), findsOneWidget);
      expect(find.text('Signed in as Ada'), findsOneWidget);
      expect(find.text('Connected accounts'), findsOneWidget);
    });

    testWidgets("shows the server's error under the server", (tester) async {
      await seedAccount(tester);
      await pumpPage(tester, respond: (_) async => http.Response('', 403));
      await settle(tester);

      expect(find.text(_server), findsOneWidget);
      expect(
        find.text('The server did not accept the API key'),
        findsOneWidget,
      );
    });

    testWidgets('scans all dives and shows the summary', (tester) async {
      await seedAccount(tester);
      await pumpPage(tester);
      await settle(tester);

      await tester.tap(find.text('Scan all dives'));
      await settle(tester);
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));

      expect(scanService.scans, 1);
      expect(
        find.text('3 linked, 1 suggested, 2 already linked'),
        findsOneWidget,
      );
    });

    testWidgets('offers no scan where media cannot be linked', (tester) async {
      await seedAccount(tester);
      await pumpPage(tester, mediaAttach: false);
      await settle(tester);

      expect(find.text('Signed in as Ada'), findsOneWidget);
      expect(find.text('Scan all dives'), findsNothing);
    });

    testWidgets('chooses the albums a scan reads', (tester) async {
      final account = await seedAccount(tester);
      await pumpPage(tester);
      await settle(tester);
      expect(find.text('Your timeline and every shared album'), findsOneWidget);

      await tester.tap(find.text('Albums to scan'));
      await settle(tester);
      // Sorted by name, whoever owns them.
      expect(
        tester
            .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
            .map((t) => (t.title! as Text).data),
        ['Bonaire trip', 'Wrecks'],
      );
      await tester.tap(find.text('Bonaire trip'));
      await tester.pump();
      await tester.tap(find.text('OK'));
      await settle(tester);

      expect(find.text('1 album'), findsOneWidget);
      final chosen = await tester.runAsync(
        () => ImmichConnectorState(
          prefs: prefs,
          accountId: account.id,
        ).albumIds(),
      );
      expect(chosen, ['al1']);
    });

    testWidgets('turns the automatic check off', (tester) async {
      final account = await seedAccount(tester);
      await pumpPage(tester);
      await settle(tester);

      await tester.tap(find.text('Check for new photos automatically'));
      await settle(tester);

      final enabled = await tester.runAsync(
        () => ImmichConnectorState(
          prefs: prefs,
          accountId: account.id,
        ).autoPollEnabled(),
      );
      expect(enabled, isFalse);
    });

    group('partners', () {
      /// Ada's server, where [partners] share their library with her.
      _Respond withPartners(List<Map<String, Object?>> partners) =>
          (request) async => request.url.path == '/api/partners'
          ? http.Response(jsonEncode(partners), 200)
          : _ada(request);

      testWidgets('names the partners shown in the timeline and turns them '
          'off', (tester) async {
        final account = await seedAccount(tester);
        await pumpPage(
          tester,
          respond: withPartners([
            {'id': 'p2', 'name': 'Ben', 'inTimeline': true},
            {'id': 'p1', 'name': 'Ana', 'inTimeline': true},
            {'id': 'p3', 'name': 'Cy', 'inTimeline': false},
          ]),
        );
        await settle(tester);

        expect(find.text("Include partners' photos"), findsOneWidget);
        expect(find.text('From Ana, Ben'), findsOneWidget);

        await tester.tap(find.text("Include partners' photos"));
        await settle(tester);

        final include = await tester.runAsync(
          () => ImmichConnectorState(
            prefs: prefs,
            accountId: account.id,
          ).includePartners(),
        );
        expect(include, isFalse);
      });

      // Each language lists names its own way: Japanese with an ideographic
      // comma, not a Latin one.
      testWidgets('lists the partners with the language\'s own separator', (
        tester,
      ) async {
        await seedAccount(tester);
        await pumpPage(
          tester,
          locale: const Locale('ja'),
          respond: withPartners([
            {'id': 'p1', 'name': 'Ana', 'inTimeline': true},
            {'id': 'p2', 'name': 'Ben', 'inTimeline': true},
          ]),
        );
        await settle(tester);

        expect(find.textContaining('Ana\u3001Ben'), findsOneWidget);
        expect(find.textContaining('Ana, Ben'), findsNothing);
      });

      testWidgets('says how to include partners hidden from the timeline', (
        tester,
      ) async {
        await seedAccount(tester);
        await pumpPage(
          tester,
          respond: withPartners([
            {'id': 'p3', 'name': 'Cy', 'inTimeline': false},
          ]),
        );
        await settle(tester);

        expect(
          find.text(
            'Show a partner in your Immich timeline to include their photos',
          ),
          findsOneWidget,
        );
      });

      testWidgets('offers nothing when no one shares with the user', (
        tester,
      ) async {
        await seedAccount(tester);
        await pumpPage(tester, respond: withPartners(const []));
        await settle(tester);

        expect(find.text("Include partners' photos"), findsNothing);
      });
    });

    group('the automatic check mark', () {
      // Immich's finding names one account of all, the first refused.
      final refused = pickHealth(DataFeature.media, const [
        FeatureHealth(
          feature: DataFeature.media,
          level: HealthLevel.attention,
          reason: HealthReason.mediaImmichKeyRejected,
          subjectId: mediaSetupImmich,
          name: 'other.example.test',
        ),
      ]);

      Finder markOnCheckRow() => find.descendant(
        of: find.ancestor(
          of: find.text('Check for new photos automatically'),
          matching: find.byType(SwitchListTile),
        ),
        matching: find.byType(HealthSymbol),
      );

      testWidgets("another account's failure leaves this row alone", (
        tester,
      ) async {
        await seedAccount(tester);
        await pumpPage(tester, mediaHealth: refused);
        await settle(tester);

        expect(markOnCheckRow(), findsNothing);
      });

      testWidgets("this account's own failure marks the row", (tester) async {
        final account = await seedAccount(tester);
        await tester.runAsync(
          () => ImmichConnectorState(
            prefs: prefs,
            accountId: account.id,
          ).setLastError('ImmichApiException(keyRejected, null)'),
        );
        await pumpPage(tester, mediaHealth: refused);
        await settle(tester);

        expect(markOnCheckRow(), findsOneWidget);
      });
    });

    testWidgets('says when the last automatic check failed', (tester) async {
      final account = await seedAccount(tester);
      await tester.runAsync(
        () => ImmichConnectorState(
          prefs: prefs,
          accountId: account.id,
        ).setLastError('unreachable'),
      );
      await pumpPage(tester);
      await settle(tester);

      expect(find.text('The last automatic check failed'), findsOneWidget);
    });

    testWidgets("opens the account's page", (tester) async {
      final account = await seedAccount(tester);
      await pumpPage(tester);
      await settle(tester);

      await tester.tap(find.text('Connected accounts'));
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('detail ${account.id}'), findsOneWidget);
    });
  });
}
