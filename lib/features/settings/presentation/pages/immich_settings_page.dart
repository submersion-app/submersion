import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/providers/account_providers.dart';
import 'package:submersion/core/services/accounts/account_identity.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/connected_account.dart'
    as domain;
import 'package:submersion/core/services/immich/immich_api_client.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/media/presentation/helpers/immich_scan_helper.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/settings/presentation/pages/connected_accounts_page.dart';
import 'package:submersion/features/settings/presentation/providers/account_group_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/settings_pane_navigator.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Opens the Immich page to sign in to [serverUrl]'s account on this device.
/// Returns the account saved, or null when the diver leaves without saving.
Future<domain.ConnectedAccount?> showImmichSignInPage(
  BuildContext context, {
  String? serverUrl,
}) => Navigator.of(context).push<domain.ConnectedAccount>(
  MaterialPageRoute(
    builder: (_) =>
        ImmichSettingsPage(initialServerUrl: serverUrl, popOnSave: true),
  ),
);

/// [error] in the diver's words. An error that is not the server's reads as
/// [other], by default as an unreachable server.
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
      _ => other ?? l10n.settings_immich_error_unreachable,
    };

/// Settings page for the Immich connector: server URL and API key while
/// this device is not signed in; server, user, scan and a way to the
/// account's own page once it is.
class ImmichSettingsPage extends ConsumerStatefulWidget {
  const ImmichSettingsPage({
    super.key,
    this.initialServerUrl,
    this.popOnSave = false,
  });

  /// Prefills the server URL field (signing in to a synced account).
  final String? initialServerUrl;

  /// Closes the page with the saved account after a successful save.
  final bool popOnSave;

  @override
  ConsumerState<ImmichSettingsPage> createState() => _ImmichSettingsPageState();
}

class _ImmichSettingsPageState extends ConsumerState<ImmichSettingsPage> {
  late final _url = TextEditingController(text: widget.initialServerUrl);
  final _key = TextEditingController();
  bool _busy = false;
  bool _scanning = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // A synced account this device has no key for: offer its server.
    ref.read(immichPageAccountProvider.future).then((state) {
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
      setState(() => _error = l10n.settings_immich_serverUrlInvalid);
      return;
    }
    final apiKey = _key.text.trim();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final user = await ImmichApiClient(
        url,
        apiKey,
        client: ref.read(httpClientProvider),
      ).me();
      final account = await ref
          .read(connectedAccountsRepositoryProvider)
          .ensureById(
            id: accountIdFor(
              kind: AccountKind.immich,
              naturalKey: immichNaturalKey(url, user.id),
            ),
            kind: AccountKind.immich,
            label: Uri.parse(url).host,
            accountIdentifier: url,
          );
      await ref
          .read(immichAccountAdapterProvider)
          .saveApiKey(account.id, apiKey);
      // A key saved for an account already in the roster ticks nothing.
      refreshAccountState(ref.invalidate);
      _key.clear();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.settings_immich_connectedAs(user.displayName)),
        ),
      );
      if (widget.popOnSave) Navigator.of(context).pop(account);
    } on Object catch (e) {
      if (mounted) setState(() => _error = immichErrorText(l10n, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(immichPageAccountProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settings_immich_title)),
      body: state.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(e.toString())),
        // Opened to sign in to one account: the form, whatever else this
        // device is signed in to.
        data: (state) => state != null && state.signedIn && !widget.popOnSave
            ? _connectedBody(l10n, state.account)
            : _signInBody(l10n),
      ),
    );
  }

  Widget _signInBody(AppLocalizations l10n) {
    final plainHttp = _url.text.trim().toLowerCase().startsWith('http://');
    final error = _error;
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
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: l10n.settings_immich_serverUrl,
            hintText: 'https://photos.example.com',
            helperText: plainHttp ? l10n.settings_immich_httpWarning : null,
            helperMaxLines: 2,
          ),
        ),
        const SizedBox(height: Spacing.s12),
        TextField(
          controller: _key,
          enabled: !_busy,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: l10n.settings_immich_apiKey,
            helperText: l10n.settings_immich_apiKeyHelp,
            helperMaxLines: 4,
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: Spacing.s12),
          Row(
            children: [
              Icon(
                Icons.error_outline,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(width: Spacing.s8),
              Expanded(child: Text(error)),
            ],
          ),
        ],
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
        const Divider(),
        ListTile(
          leading: _scanning
              ? const SizedBox.square(
                  dimension: Spacing.s24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.cloud_sync_outlined),
          title: Text(l10n.settings_immich_scanAll),
          enabled: !_scanning,
          onTap: () => _scanAll(account),
        ),
        const Divider(),
        // Sign out and remove live on the account's page, which warns
        // about what uses the account first.
        ListTile(
          leading: const Icon(Icons.manage_accounts_outlined),
          title: Text(l10n.settings_connectedAccounts_title),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.pushSettingsPage(
            ConnectedAccountsPage.detailRoute(account.id),
          ),
        ),
      ],
    );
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
