import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/platform/web/remember_credentials_provider.dart';
import 'package:submersion/core/platform/web_database_status.dart';
import 'package:submersion/core/providers/google_web_client_id_provider.dart';
import 'package:submersion/core/services/cloud_storage/google_drive/google_web_client_id_store.dart';
import 'package:submersion/features/settings/presentation/widgets/web/google_client_id_change.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../../support/fake_keychain_storage.dart';

class _Remember extends RememberCredentialsNotifier {
  _Remember(this._on);
  final bool _on;

  @override
  bool build() => _on;
}

/// Changing the client id a self-hosted site signs in to Google with (issue
/// #4167): Google's web sign-in takes one id per page, so a changed one may
/// need a reload, which is asked for and never just done.
void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  const first = '433819313354-abc123def.apps.googleusercontent.com';
  const second = '433819313354-other.apps.googleusercontent.com';

  late InMemoryKeychain keychain;
  late int reloads;
  late BuildContext context;

  setUp(() {
    keychain = InMemoryKeychain()..values[GoogleWebClientIdStore.key] = first;
    reloads = 0;
  });

  Future<void> pump(
    WidgetTester tester, {
    String? pageId,
    bool remember = false,
    WebDatabaseStorage storage = WebDatabaseStorage.opfsLocks,
  }) => tester.pumpWidget(
    ProviderScope(
      overrides: [
        googleWebClientIdStoreProvider.overrideWithValue(
          GoogleWebClientIdStore(storage: keychain),
        ),
        googlePageClientIdProvider.overrideWithValue(() => pageId),
        googleClientIdReloadProvider.overrideWithValue(() => reloads++),
        rememberCredentialsProvider.overrideWith(() => _Remember(remember)),
        webDatabaseStatusProvider.overrideWithValue(
          WebDatabaseStatus(storage: storage),
        ),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      ),
    ),
  );

  Future<void> changeTo(WidgetTester tester, String id) async {
    // Not awaited: some tests end with the reload question still open.
    unawaited(changeGoogleClientId(context));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), id);
    await tester.tap(find.text(en.common_action_save));
    await tester.pumpAndSettle();
  }

  final question = find.text(en.web_googleClientId_reloadTitle);

  testWidgets('asks to reload when Google started with another id', (
    tester,
  ) async {
    await pump(tester, pageId: first);
    await changeTo(tester, second);
    expect(question, findsOneWidget);
    expect(find.text(en.web_googleClientId_reloadBody), findsOneWidget);
    expect(reloads, 0);
    await tester.tap(find.text(en.settings_cloudSync_reloadPage));
    await tester.pumpAndSettle();
    expect(reloads, 1);
    expect(keychain.values[GoogleWebClientIdStore.key], second);
  });

  testWidgets('Later keeps the page and the new id', (tester) async {
    await pump(tester, pageId: first);
    await changeTo(tester, second);
    await tester.tap(find.text(en.web_googleClientId_reloadLater));
    await tester.pumpAndSettle();
    expect(question, findsNothing);
    expect(reloads, 0);
    expect(keychain.values[GoogleWebClientIdStore.key], second);
  });

  testWidgets('does not ask when Google has not started', (tester) async {
    await pump(tester);
    await changeTo(tester, second);
    expect(question, findsNothing);
    expect(keychain.values[GoogleWebClientIdStore.key], second);
  });

  testWidgets('does not ask when the id goes back to the one the page '
      'started with', (tester) async {
    await pump(tester, pageId: second);
    await changeTo(tester, second);
    expect(question, findsNothing);
  });

  testWidgets('with remember off it says the sign-ins go too', (tester) async {
    await pump(tester, pageId: first);
    await changeTo(tester, second);
    expect(find.text(en.web_googleClientId_reloadForgets), findsOneWidget);
    expect(find.text(en.web_googleClientId_reloadLosesDives), findsNothing);
  });

  testWidgets('with remember on nothing is lost, so nothing is said', (
    tester,
  ) async {
    await pump(tester, pageId: first, remember: true);
    await changeTo(tester, second);
    expect(question, findsOneWidget);
    expect(find.text(en.web_googleClientId_reloadForgets), findsNothing);
    expect(find.text(en.web_googleClientId_reloadLosesDives), findsNothing);
  });

  testWidgets('a browser that keeps no dives says they are lost', (
    tester,
  ) async {
    await pump(
      tester,
      pageId: first,
      remember: true,
      storage: WebDatabaseStorage.inMemory,
    );
    await changeTo(tester, second);
    expect(find.text(en.web_googleClientId_reloadLosesDives), findsOneWidget);
  });

  testWidgets('a sign-in is ready with the id the page started with, or '
      'before it started', (tester) async {
    await pump(tester, pageId: first);
    expect(await googleClientIdReady(context), isTrue);
    await pump(tester);
    expect(await googleClientIdReady(context), isTrue);
  });

  testWidgets('a sign-in waits for the reload a changed id needs', (
    tester,
  ) async {
    await pump(tester, pageId: second);
    final ready = googleClientIdReady(context);
    await tester.pumpAndSettle();
    expect(question, findsOneWidget);
    await tester.tap(find.text(en.web_googleClientId_reloadLater));
    await tester.pumpAndSettle();
    expect(await ready, isFalse);
    expect(reloads, 0);
  });
}
