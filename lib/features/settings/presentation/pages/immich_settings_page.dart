import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/account_providers.dart';
import 'package:submersion/core/services/accounts/account_identity.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/connected_account.dart'
    as domain;
import 'package:submersion/core/services/immich/immich_api_client.dart';
import 'package:submersion/core/services/immich/immich_models.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/media/data/services/immich_scan_service.dart';
import 'package:submersion/features/media/presentation/helpers/immich_scan_helper.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/media/presentation/widgets/immich_scan_icon.dart';
import 'package:submersion/features/settings/presentation/pages/connected_accounts_page.dart';
import 'package:submersion/features/settings/presentation/providers/account_group_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/settings_pane_navigator.dart';
import 'package:submersion/features/settings/presentation/widgets/immich_scan_settings.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/tile_subtitle_action.dart';

/// Returns the saved account, or null when the diver leaves without saving.
Future<domain.ConnectedAccount?> showImmichSignInPage(
  BuildContext context, {
  String? serverUrl,
}) => Navigator.of(context).push<domain.ConnectedAccount>(
  MaterialPageRoute(
    builder: (_) =>
        ImmichSettingsPage(initialServerUrl: serverUrl, popOnSave: true),
  ),
);

/// The name a new Immich account is listed under: its user and server, as
/// WebDAV names its accounts, since two users on one server are two
/// accounts. The server alone when the user has no name or email. The port
/// is kept: two servers on one host are two accounts.
String immichAccountLabel(String serverUrl, ImmichUser user) {
  final host = Uri.parse(serverUrl).authority;
  final name = user.displayName.trim();
  return name.isEmpty ? host : '$name @ $host';
}

/// A non-Immich error reads as [other], by default an unreachable server.
String immichErrorText(AppLocalizations l10n, Object error, {String? other}) =>
    switch (error) {
      ImmichApiException(kind: ImmichErrorKind.unreachable) =>
        l10n.settings_immich_error_unreachable,
      ImmichApiException(kind: ImmichErrorKind.keyRejected) =>
        l10n.settings_immich_error_keyRejected,
      ImmichApiException(kind: ImmichErrorKind.tooOld) =>
        l10n.settings_immich_error_tooOld,
      ImmichApiException(kind: ImmichErrorKind.badAnswer) =>
        l10n.settings_immich_error_badAnswer,
      ImmichApiException(:final statusCode) =>
        l10n.settings_immich_error_status(statusCode ?? 0),
      ImmichAlbumsUnreadableException() =>
        l10n.settings_immich_error_albumsUnreadable,
      _ => other ?? l10n.settings_immich_error_unreachable,
    };

/// Immich connector settings: the sign-in form, or the signed-in account.
class ImmichSettingsPage extends ConsumerStatefulWidget {
  const ImmichSettingsPage({
    super.key,
    this.initialServerUrl,
    this.popOnSave = false,
    this.accountId,
  });

  final String? initialServerUrl;

  /// The account shown, from its own page; null shows the newest signed in
  /// here ([immichPageAccountProvider]).
  final String? accountId;

  /// Pops with the saved account as the result.
  final bool popOnSave;

  @override
  ConsumerState<ImmichSettingsPage> createState() => _ImmichSettingsPageState();
}

class _ImmichSettingsPageState extends ConsumerState<ImmichSettingsPage> {
  late final _url = TextEditingController(text: widget.initialServerUrl);
  final _key = TextEditingController();
  bool _busy = false;
  bool _scanning = false;

  /// Shown under the field it is about, as a form field's error: a refused
  /// key under the key, anything else (address, server) under the address.
  String? _urlError;
  String? _keyError;

  /// The account this page is about: see [ImmichSettingsPage.accountId].
  FutureProvider<ImmichPageAccount?> get _account => switch (widget.accountId) {
    final id? => immichAccountPageProvider(id),
    null => immichPageAccountProvider,
  };

  @override
  void initState() {
    super.initState();
    // A synced account this device has no key for: offer its server.
    ref.read(_account.future).then((state) {
      final url = state?.account.accountIdentifier;
      if (!mounted || url == null || _url.text.isNotEmpty) return;
      setState(() => _url.text = url);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _url.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    final url = normalizeImmichBaseUrl(_url.text);
    if (url == null) {
      setState(() {
        _urlError = l10n.settings_immich_serverUrlInvalid;
        _keyError = null;
      });
      return;
    }
    final apiKey = _key.text.trim();
    setState(() {
      _busy = true;
      _urlError = null;
      _keyError = null;
    });
    // Everything the save reads, read now: the diver may leave while the
    // server answers, and a closed page's ref throws, which would keep the
    // synced account without its key.
    final container = ProviderScope.containerOf(context, listen: false);
    final accounts = ref.read(connectedAccountsRepositoryProvider);
    final adapter = ref.read(immichAccountAdapterProvider);
    final httpClient = ref.read(httpClientProvider);
    try {
      final user = await ImmichApiClient(url, apiKey, client: httpClient).me();
      final account = await accounts.ensureById(
        id: accountIdFor(
          kind: AccountKind.immich,
          naturalKey: immichNaturalKey(url, user.id),
        ),
        kind: AccountKind.immich,
        label: immichAccountLabel(url, user),
        accountIdentifier: url,
      );
      await adapter.saveApiKey(account.id, apiKey);
      // The new key answered: a refusal or failure kept from an earlier
      // check no longer stands, so its health mark goes too.
      await container
          .read(immichConnectorStateProvider(account.id))
          .setLastError(null);
      container.invalidate(immichPollProblemsProvider);
      // A key save changes no account row, so refresh by hand.
      refreshAccountState(container.invalidate);
      if (!mounted) return;
      _key.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.settings_immich_connectedAs(user.displayName)),
        ),
      );
      if (widget.popOnSave) Navigator.of(context).pop(account);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          final text = immichErrorText(l10n, e);
          if (e case ImmichApiException(kind: ImmichErrorKind.keyRejected)) {
            _keyError = text;
          } else {
            _urlError = text;
          }
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(_account);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settings_immich_title)),
      body: state.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(e.toString())),
        // Opened to sign in to one account: show the form.
        data: (state) => state != null && state.signedIn && !widget.popOnSave
            ? _connectedBody(l10n, state.account)
            : _signInBody(l10n),
      ),
    );
  }

  Widget _signInBody(AppLocalizations l10n) {
    final plainHttp = _url.text.trim().toLowerCase().startsWith('http://');
    return ListView(
      padding: const EdgeInsets.all(Spacing.s16),
      children: [
        Text(l10n.settings_immich_description),
        const SizedBox(height: Spacing.s16),
        TextField(
          controller: _url,
          enabled: !_busy,
          keyboardType: TextInputType.url,
          autocorrect: false,
          enableSuggestions: false,
          // An edit answers the error, so the helper comes back.
          onChanged: (_) => setState(() => _urlError = null),
          decoration: InputDecoration(
            labelText: l10n.settings_immich_serverUrl,
            hintText: 'https://photos.example.com',
            helperText: plainHttp ? l10n.settings_immich_httpWarning : null,
            helperMaxLines: 2,
            errorText: _urlError,
            errorMaxLines: 3,
          ),
        ),
        const SizedBox(height: Spacing.s12),
        TextField(
          controller: _key,
          enabled: !_busy,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (_) => setState(() => _keyError = null),
          decoration: InputDecoration(
            labelText: l10n.settings_immich_apiKey,
            helperText: l10n.settings_immich_apiKeyHelp,
            helperMaxLines: 4,
            errorText: _keyError,
            errorMaxLines: 3,
          ),
        ),
        const SizedBox(height: Spacing.s16),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: FilledButton.icon(
            onPressed:
                _busy || _url.text.trim().isEmpty || _key.text.trim().isEmpty
                ? null
                : _save,
            icon: _busy
                ? const SizedBox.square(
                    dimension: Spacing.s16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.link),
            label: Text(l10n.settings_immich_save),
          ),
        ),
      ],
    );
  }

  Widget _connectedBody(
    AppLocalizations l10n,
    domain.ConnectedAccount account,
  ) {
    final user = ref.watch(immichUserProvider(account.id));
    return ListView(
      children: [
        ListTile(
          leading: const Icon(Icons.dns_outlined),
          title: Text(account.accountIdentifier ?? account.displayName),
          subtitle: switch (user) {
            AsyncData(value: final user?) => Text(
              l10n.settings_immich_signedInAs(user.displayName),
            ),
            AsyncError(:final error) => Text(immichErrorText(l10n, error)),
            _ => null,
          },
        ),
        // A browser cannot link media (mediaAttach), so it gets no scan.
        if (ref.watch(deviceCapabilitiesProvider).mediaAttach) ...[
          const Divider(),
          ListTile(
            leading: _scanning
                ? const SizedBox.square(
                    dimension: Spacing.s24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const ImmichScanIcon(),
            title: Text(l10n.settings_immich_scanAll),
            enabled: !_scanning,
            onTap: () => _scanAll(account),
          ),
          ImmichScanSettings(account: account),
        ],
        // Opened from the account's own page, Back returns there: no row
        // leading to it again, and no other account.
        if (widget.accountId == null) ...[
          ..._accountsToSignIn(l10n, shown: account),
          const Divider(),
          // Sign out and remove live on the account's page, which warns
          // first.
          ListTile(
            leading: const Icon(Icons.manage_accounts_outlined),
            title: Text(l10n.settings_connectedAccounts_title),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.pushSettingsPage(
              ConnectedAccountsPage.detailRoute(account.id),
            ),
          ),
        ],
      ],
    );
  }

  /// The library's other Immich accounts without a key on this device, each
  /// with its sign-in. This page shows one account, and the Immich card's
  /// finish-setup mark, which brings the diver here, may be about another.
  List<Widget> _accountsToSignIn(
    AppLocalizations l10n, {
    required domain.ConnectedAccount shown,
  }) {
    final signedIn = ref.watch(immichSignedInIdsProvider).value;
    if (signedIn == null) return const [];
    final waiting = [
      for (final account
          in ref.watch(immichAccountsProvider).value ??
              const <domain.ConnectedAccount>[])
        if (account.id != shown.id && !signedIn.contains(account.id)) account,
    ];
    if (waiting.isEmpty) return const [];
    return [
      const Divider(),
      for (final account in waiting)
        ListTile(
          leading: const Icon(Icons.dns_outlined),
          title: Text(account.displayName),
          // The action under the state, not in trailing, where a long
          // translation would squeeze the account's name.
          subtitle: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.settings_accounts_state_notSignedIn),
              TileSubtitleAction(
                label: l10n.settings_setUpDevice_item_signInAction,
                onPressed: () => showImmichSignInPage(
                  context,
                  serverUrl: account.accountIdentifier,
                ),
              ),
            ],
          ),
        ),
    ];
  }

  Future<void> _scanAll(domain.ConnectedAccount account) async {
    setState(() => _scanning = true);
    try {
      final dives = await ref.read(diveRepositoryProvider).getAllDives();
      if (mounted) await runImmichScan(context, ref, account, dives);
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }
}
