import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/cloud_storage/git/git_config.dart';
import 'package:submersion/core/services/cloud_storage/git/git_credentials_store.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';
import 'package:submersion/core/services/cloud_storage/git_storage_provider.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/settings/presentation/pages/git_config_page.dart';
import 'package:submersion/features/settings/presentation/providers/git_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/accounts/cors_help_sheet.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../helpers/global_test_defaults.dart';
import '../../../support/fake_keychain_storage.dart';

class _FakeGit extends GitStorageProvider {
  _FakeGit() : super(store: GitCredentialsStore(storage: InMemoryKeychain()));

  Object? failWith;

  @override
  Future<GitConnectionReport> testConnection(GitConfig config) async {
    if (failWith case final error?) throw error;
    return const GitConnectionReport(
      branchExists: false,
      willBecomeDefault: false,
      isPublic: false,
    );
  }
}

/// The Git form in a browser (issue #4163).
void main() {
  const origin = 'https://dives.example.com';
  final en = AppLocalizationsEn();
  late _FakeGit git;

  setUp(() => git = _FakeGit());
  tearDown(applyGlobalTestDefaults);

  Future<void> check(
    WidgetTester tester,
    String url, {
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          deviceCapabilitiesProvider.overrideWithValue(DeviceCapabilities.web),
          gitStorageProviderInstanceProvider.overrideWithValue(git),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: GitConfigPage(browserOrigin: origin),
        ),
      ),
    );
    await tester.enterText(find.byKey(const Key('git-repo-url')), url);
    await tester.enterText(find.byKey(const Key('git-username')), 'you');
    await tester.enterText(find.byKey(const Key('git-token')), 'secret');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('git-test')));
    await tester.tap(find.byKey(const Key('git-test')));
    await tester.pumpAndSettle();
  }

  GitException blocked(String host) => GitException(
    'Could not reach $host.',
    code: GitErrorCode.unreachable,
    host: host,
    cause: http.ClientException('XMLHttpRequest error.'),
  );

  testWidgets('each host\'s note says what a browser needs', (tester) async {
    await check(tester, 'https://gitlab.com/you/r');
    expect(find.text(en.settings_gitConfig_host_gitlab_browser), findsOne);

    Future<void> type(String url) async {
      await tester.enterText(find.byKey(const Key('git-repo-url')), url);
      await tester.pump();
    }

    await type('https://github.com/you/r');
    expect(find.text(en.settings_gitConfig_host_github), findsOne);
    await type('https://git.example.org/you/r');
    expect(find.text(en.settings_gitConfig_host_other_browser), findsOne);
    await type('https://bitbucket.org/you/r');
    expect(find.text(en.settings_gitConfig_error_hostNotInBrowser), findsOne);
    expect(find.byKey(const Key('git-token-help')), findsNothing);
  });

  testWidgets('a GitLab token without the api scope is told which it needs', (
    tester,
  ) async {
    git.failWith = GitException(
      'no',
      code: GitErrorCode.forbidden,
      serverReason: '{"error":"insufficient_scope"}',
    );
    await check(tester, 'https://git.example.org/you/r');
    expect(
      find.textContaining(en.settings_gitConfig_host_gitlab_browser),
      findsOne,
    );
    expect(
      find.textContaining(en.settings_gitConfig_error_forbidden),
      findsNothing,
    );
  });

  testWidgets('a blocked request shows the rule to add', (tester) async {
    git.failWith = blocked('git.example.org');
    await check(tester, 'https://git.example.org/you/r');
    expect(find.text(en.web_cors_title_blockedByCors), findsOne);
    expect(find.textContaining('ALLOW_DOMAIN = $origin'), findsOne);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('saving to a server that blocks the site shows the rule too', (
    tester,
  ) async {
    await check(tester, 'https://git.example.org/you/r');
    git.failWith = blocked('git.example.org');
    await tester.ensureVisible(find.byKey(const Key('git-save')));
    await tester.tap(find.byKey(const Key('git-save')));
    await tester.pumpAndSettle();
    expect(find.text(en.web_cors_title_blockedByCors), findsOne);
    expect(find.byType(GitConfigPage), findsOne);
  });

  testWidgets('the rule replaces the last check\'s message', (tester) async {
    git.failWith = GitException('no', code: GitErrorCode.hostNotInBrowser);
    await check(tester, 'https://bitbucket.org/you/r');
    expect(find.byType(SnackBar), findsOne);
    git.failWith = blocked('git.example.org');
    await tester.enterText(
      find.byKey(const Key('git-repo-url')),
      'https://git.example.org/you/r',
    );
    await tester.tap(find.byKey(const Key('git-test')));
    await tester.pumpAndSettle();
    expect(find.byType(CorsHelpSheet), findsOne);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a private address shows the certificate advice and the rule', (
    tester,
  ) async {
    git.failWith = blocked('gitea.home.lan');
    await check(
      tester,
      'https://gitea.home.lan/you/r',
      size: const Size(1280, 900),
    );
    expect(find.text(en.web_cors_explain_blockedOrUntrusted), findsOne);
    expect(find.textContaining('ALLOW_DOMAIN = $origin'), findsOne);
  });

  testWidgets('a host that allows every site is only unreachable', (
    tester,
  ) async {
    git.failWith = blocked('api.github.com');
    await check(tester, 'https://github.com/you/r');
    expect(find.byType(CorsHelpSheet), findsNothing);
    expect(
      find.text(en.settings_gitConfig_error_unreachable('api.github.com')),
      findsOne,
    );
  });

  testWidgets('a view-only check never promises to create the branch', (
    tester,
  ) async {
    ViewOnlyMode.instance.debugActive = true;
    await check(tester, 'https://github.com/you/r');
    expect(find.text(en.viewOnly_noLogbook), findsOne);
    expect(find.textContaining('will create the branch'), findsNothing);
  });
}
