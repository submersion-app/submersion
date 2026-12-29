import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/features/media/data/services/network_credentials_service.dart';
import 'package:submersion/features/media/data/synology/synology_album_source.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/presentation/providers/manifest_tab_providers.dart';
import 'package:submersion/features/media/presentation/providers/network_sources_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/media/presentation/widgets/synology_password_dialog.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Asks for a Synology Photos share's password when fetching its link was
/// refused, saves it for this share (each share has its own) and fetches
/// again.
class SynologyPasswordForm extends ConsumerStatefulWidget {
  const SynologyPasswordForm({
    super.key,
    required this.tab,
    required this.url,
    required this.share,
    required this.subscribe,
    this.reason,
  });

  /// The panel's state, which reads [url] again.
  final ManifestTabProvider tab;
  final String url;
  final SynologyShareLink share;

  /// What the preview read again starts with.
  final bool subscribe;

  /// Why the share refused: no password yet, or a rejected one.
  final String? reason;

  @override
  ConsumerState<SynologyPasswordForm> createState() =>
      _SynologyPasswordFormState();
}

class _SynologyPasswordFormState extends ConsumerState<SynologyPasswordForm> {
  final TextEditingController _password = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final password = _password.text;
    if (password.isEmpty || _saving) return;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    setState(() => _saving = true);
    try {
      await ref
          .read(networkCredentialsServiceProvider)
          .save(
            hostname: NetworkCredentialsService.synologyShareKey(widget.share),
            authType: kSynologyShareAuthType,
            password: password,
            // No display name: the row is named after its album where one
            // reads the share, and a stored label would stay in one language.
          );
      if (!mounted) return;
      // The Saved hosts list reads the store once; show the new row.
      ref.invalidate(savedHostsProvider);
      await ref
          .read(widget.tab.notifier)
          .fetch(widget.url, subscribe: widget.subscribe);
    } catch (e) {
      // A keychain that refuses the write: say so, or the button simply
      // comes back and the share still asks for its password.
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.media_credentials_saveError('$e'))),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.media_sharePassword_needed,
            style: theme.textTheme.bodyMedium,
          ),
          if (widget.reason != null &&
              widget.reason != kSynologyPasswordMissingMessage) ...[
            const SizedBox(height: 4),
            Text(
              localizedPollError(l10n, widget.reason!),
              key: const Key('synologySharePasswordError'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            l10n.media_sharePassword_keychainNote,
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('synologySharePassword'),
            controller: _password,
            obscureText: true,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              labelText: l10n.media_sharePassword_title,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('synologySharePasswordSave'),
            icon: _saving
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.lock_open),
            label: Text(l10n.media_sharePassword_formSave),
            onPressed: _saving ? null : _save,
          ),
        ],
      ),
    );
  }
}
