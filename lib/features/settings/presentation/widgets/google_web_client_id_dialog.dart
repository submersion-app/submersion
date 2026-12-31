import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/providers/google_web_client_id_provider.dart';
import 'package:submersion/core/services/cloud_storage/google_drive/google_web_client_id_store.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/utils/browser_launch.dart';
import 'package:submersion_google_sign_in_web/deferred_google_sign_in.dart';

/// The user guide's walkthrough of creating the client in Google Cloud.
final Uri kGoogleWebClientIdGuide = Uri.parse(
  'https://github.com/submersion-app/submersion/blob/main/docs/user/web-app.md#google-drive',
);

/// Asks a browser user for the Google client id of their own Google Cloud
/// project before the first Google sign-in, on a site that does not carry
/// Submersion's own (issue #4121). Says first that such a client cannot see
/// the Drive library the installed apps sync, checks the id's shape, stores
/// it in the browser and pops `true`.
///
/// With [currentId] it changes that stored id instead (issue #4167): filled
/// in, warning when the new one is from another Google Cloud project, and
/// popping `false` when nothing changed.
///
/// [openUri] is injectable for widget tests; production uses [openInBrowser].
class GoogleWebClientIdDialog extends ConsumerStatefulWidget {
  const GoogleWebClientIdDialog({super.key, this.currentId, this.openUri});

  final String? currentId;
  final Future<bool> Function(Uri uri)? openUri;

  @override
  ConsumerState<GoogleWebClientIdDialog> createState() =>
      _GoogleWebClientIdDialogState();
}

class _GoogleWebClientIdDialogState
    extends ConsumerState<GoogleWebClientIdDialog> {
  late final _controller = TextEditingController(text: widget.currentId);
  String? _errorText;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // Loaded while the id is typed: the sign-in that follows opens a popup,
    // which a browser allows only shortly after a tap (issue #4168).
    warmUpGoogleSignIn();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Whether the id typed so far would open another Drive library than the
  /// stored one does.
  bool _opensAnotherLibrary(String text) {
    final current = widget.currentId;
    final typed = GoogleWebClientIdStore.normalize(text);
    return current != null &&
        typed != null &&
        !GoogleWebClientIdStore.sameProject(current, typed);
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    final clientId = GoogleWebClientIdStore.normalize(_controller.text);
    if (clientId == null) {
      setState(() => _errorText = l10n.web_googleClientId_invalid);
      return;
    }
    if (clientId == widget.currentId) {
      Navigator.of(context).pop(false);
      return;
    }
    // The page may close the dialog while the write runs; what shows the
    // stored id must still hear of it.
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() {
      _saving = true;
      _errorText = null;
    });
    try {
      await ref.read(googleWebClientIdStoreProvider).write(clientId);
      container.invalidate(storedGoogleWebClientIdProvider);
    } catch (e) {
      // Browser storage can refuse a write; the dialog stays usable.
      if (mounted) {
        setState(() {
          _saving = false;
          _errorText = '$e';
        });
      }
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.web_googleClientId_title),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.web_googleClientId_body),
          const SizedBox(height: 12),
          _Warning(l10n.web_googleClientId_ownProjectNote),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            // With a screen reader on, the browser's input can lose this
            // focus as the dialog opens and then drop what is typed; it
            // also reads the explanation first this way.
            autofocus: !SemanticsBinding.instance.semanticsEnabled,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              hintText: l10n.web_googleClientId_hint,
              errorText: _errorText,
              errorMaxLines: 3,
            ),
            onSubmitted: (_) => _save(),
          ),
          ValueListenableBuilder(
            valueListenable: _controller,
            builder: (context, value, _) => _opensAnotherLibrary(value.text)
                ? Padding(
                    padding: const EdgeInsets.only(top: Spacing.s12),
                    // It appears while the user types.
                    child: Semantics(
                      liveRegion: true,
                      child: _Warning(l10n.web_googleClientId_otherProject),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () =>
                  (widget.openUri ?? openInBrowser)(kGoogleWebClientIdGuide),
              icon: const Icon(Icons.open_in_new, size: 18),
              label: Text(l10n.web_googleClientId_help),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(l10n.common_action_save),
        ),
      ],
    );
  }
}

/// A sentence behind a warning sign.
class _Warning extends StatelessWidget {
  const _Warning(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(
        Icons.warning_amber_rounded,
        size: 20,
        color: Theme.of(context).colorScheme.error,
      ),
      const SizedBox(width: Spacing.s8),
      Expanded(child: Text(text)),
    ],
  );
}
