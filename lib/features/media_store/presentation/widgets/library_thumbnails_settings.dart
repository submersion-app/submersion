import 'package:flutter/material.dart';

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/byte_format.dart';
import 'package:submersion/features/media_store/data/library_copy_removal.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';
import 'package:submersion/features/media_store/presentation/providers/library_copy_removal_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/library_thumbnails_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/photos_copies_provider.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// "Only keep thumbnails of ... items" (issue #5815), with the offer to
/// remove the full copies already in the store. Nothing where this device
/// has no photo library of its own, or cannot upload.
class LibraryThumbnailsSettings extends ConsumerStatefulWidget {
  const LibraryThumbnailsSettings({super.key});

  @override
  ConsumerState<LibraryThumbnailsSettings> createState() =>
      _LibraryThumbnailsSettingsState();
}

class _LibraryThumbnailsSettingsState
    extends ConsumerState<LibraryThumbnailsSettings> {
  /// The value being saved. The switch shows it and waits for it, so a
  /// second tap cannot race the first.
  bool? _saving;

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(photoLibraryKindProvider);
    final canWrite = ref.watch(deviceCapabilitiesProvider).mediaAttach;
    final rule = ref.watch(libraryThumbnailRuleProvider).value;
    if (library == null || !canWrite || rule == null) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final on = _saving ?? rule.ownIsOn;
    final apple = library == PhotoLibraryKind.apple;
    // Kept loaded: the dialog names the account.
    ref.watch(photosCopiesProvider);
    final left = rule.ownIsOn ? ref.watch(libraryFullCopiesProvider) : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SwitchListTile(
          key: const Key('media-library-thumbnails'),
          secondary: const Icon(Icons.photo_size_select_small),
          title: Text(
            apple
                ? l10n.settings_photos_thumbsOnly_titleApple
                : l10n.settings_photos_thumbsOnly_titleAndroid,
          ),
          subtitle: Text(
            apple
                ? l10n.settings_photos_thumbsOnly_subtitleApple
                : l10n.settings_photos_thumbsOnly_subtitleAndroid,
          ),
          value: on,
          onChanged: _saving != null
              ? null
              : (value) => _save(library, value: value),
        ),
        if (on && left != null && !left.isEmpty)
          _FullCopiesRow(
            left: left,
            apple: apple,
            onTap: () => _offerRemoval(library, left),
          ),
      ],
    );
  }

  Future<void> _save(PhotoLibraryKind library, {required bool value}) async {
    // Captured before the first await: the write, and the removals it
    // stops, must finish even when the page is left meanwhile.
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    void say(String message) {
      if (messenger.mounted) {
        messenger.showSnackBar(SnackBar(content: Text(message)));
      }
    }

    setState(() => _saving = value);
    FullCopiesLeft? left;
    try {
      await container.read(libraryThumbnailsPolicyProvider).set(library, value);
      final removal = container.read(libraryCopyRemovalProvider);
      try {
        if (value) {
          left = await removal.left();
        } else {
          await removal.stop();
        }
      } catch (e) {
        // The switch is saved. A removal asks it again before it deletes,
        // and the row under the switch offers what could not be counted.
        LoggerService.forClass(
          LibraryThumbnailsSettings,
        ).warning('Following up the thumbnail switch failed', error: e);
      }
      if (!value) {
        say(
          l10n.settings_photos_thumbsOnly_turnedOff(
            l10n.settings_photos_uploadAll,
          ),
        );
      }
    } catch (_) {
      say(l10n.settings_photos_thumbsOnly_saveFailed);
    }
    container.invalidate(libraryThumbnailRuleProvider);
    try {
      // Read before the switch lets go, or it would flash the old value.
      await container.read(libraryThumbnailRuleProvider.future);
    } catch (_) {
      // The switch shows the last value it knew.
    }
    if (!mounted) return;
    setState(() => _saving = null);
    if (left != null && left.count > 0) {
      await _offerRemoval(library, left);
    }
  }

  Future<void> _offerRemoval(
    PhotoLibraryKind library,
    FullCopiesLeft left,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = context.l10n.settings_photos_fullCopies_startFailed;
    void sayFailed() {
      if (messenger.mounted) {
        messenger.showSnackBar(SnackBar(content: Text(failed)));
      }
    }

    // Named only when it is where these copies are: the two load apart.
    final copies = ref.read(photosCopiesProvider).value;
    final account = copies?.store?.id == left.terms?.storeId
        ? copies?.label
        : null;
    final removal = ref.read(libraryCopyRemovalProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => _RemoveCopiesDialog(
        left: left,
        account: account,
        apple: library == PhotoLibraryKind.apple,
      ),
    );
    if (confirmed != true) {
      try {
        await removal.decline();
      } catch (e) {
        // Nothing is removed by this answer; only an earlier yes stays.
        LoggerService.forClass(
          LibraryThumbnailsSettings,
        ).warning('Recording the choice to keep copies failed', error: e);
      }
      return;
    }
    try {
      // Refused when the store or the switch changed while the dialog was
      // open. By the next tap the row offers what there is now.
      if (await removal.start(left.terms) == null) sayFailed();
    } catch (e) {
      LoggerService.forClass(
        LibraryThumbnailsSettings,
      ).warning('Queueing the removals failed', error: e);
      sayFailed();
    }
  }
}

/// How many full copies are still in the store, or how many are to go, and
/// what a removal left there.
class _FullCopiesRow extends StatelessWidget {
  const _FullCopiesRow({
    required this.left,
    required this.apple,
    required this.onTap,
  });

  final FullCopiesLeft left;
  final bool apple;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final lines = [
      if (left.removing > 0)
        l10n.settings_photos_fullCopies_rowRemoving(left.removing)
      else ...[
        l10n.settings_photos_fullCopies_rowSubtitle(
          left.count,
          formatBytes(left.bytes),
        ),
        if (left.notFound > 0)
          apple
              ? l10n.settings_photos_fullCopies_keptNotFoundApple(left.notFound)
              : l10n.settings_photos_fullCopies_keptNotFoundAndroid(
                  left.notFound,
                ),
        if (left.noAccess > 0)
          l10n.settings_photos_fullCopies_keptNoAccess(left.noAccess),
        if (left.changed > 0)
          l10n.settings_photos_fullCopies_keptChanged(left.changed),
      ],
    ];
    return ListTile(
      key: const Key('media-library-full-copies'),
      leading: const Icon(Icons.cleaning_services_outlined),
      title: Text(l10n.settings_photos_fullCopies_rowTitle),
      subtitle: Text(lines.join('\n')),
      onTap: left.removing > 0 ? null : onTap,
    );
  }
}

class _RemoveCopiesDialog extends StatelessWidget {
  const _RemoveCopiesDialog({
    required this.left,
    required this.account,
    required this.apple,
  });

  final FullCopiesLeft left;
  final String? account;
  final bool apple;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final size = formatBytes(left.bytes);
    return AlertDialog(
      scrollable: true,
      title: Text(switch (account) {
        final account? when account.isNotEmpty =>
          l10n.settings_photos_fullCopies_dialogTitle(account),
        _ => l10n.settings_photos_fullCopies_dialogTitleUnnamed,
      }),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Spacing.s12,
        children: [
          Text(
            apple
                ? l10n.settings_photos_fullCopies_dialogBodyApple(
                    left.count,
                    size,
                  )
                : l10n.settings_photos_fullCopies_dialogBodyAndroid(
                    left.count,
                    size,
                  ),
          ),
          Text(
            apple
                ? l10n.settings_photos_fullCopies_dialogCheckedApple
                : l10n.settings_photos_fullCopies_dialogCheckedAndroid,
          ),
          Text(
            apple
                ? l10n.settings_photos_fullCopies_warnApple
                : l10n.settings_photos_fullCopies_warnAndroid,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.settings_photos_fullCopies_keep),
        ),
        TextButton(
          key: const Key('media-library-remove-copies'),
          onPressed: () => Navigator.pop(context, true),
          child: Text(l10n.settings_photos_fullCopies_remove),
        ),
      ],
    );
  }
}
