import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/services/accounts/connected_account.dart'
    as accounts;
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart'
    as domain;
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/features/media/presentation/editing/suggestion_sitting.dart';
import 'package:submersion/features/media/presentation/helpers/media_hold.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/lightroom_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/settings/presentation/pages/immich_settings_page.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// Where a suggestion came from; each source gets a strip of its own.
enum _Source { immich, lightroom }

/// Ambiguous connector matches for a dive (a scan of every dive found a
/// photo that fits more than one): a strip of cards per source, each with
/// Accept and Dismiss. Both are held in the dive's sitting until Save
/// (issue #4527), so the row shows only while the dive is unlocked.
///
/// Immich suggestions show where the account has its key; Lightroom ones
/// only while [lightroomUiEnabled]. A suggestion whose asset is already
/// linked (accepted on another dive, or found by a scan) is not shown.
class ConnectorSuggestionsRow extends ConsumerWidget {
  const ConnectorSuggestionsRow({
    required this.diveId,
    required this.session,
    super.key,
  });

  final String diveId;
  final EditSession<Dive> session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // .value keeps showing the previous list during reloads instead of
    // flashing empty (AsyncValue reload-flicker trap).
    final suggestions =
        ref.watch(pendingSuggestionsForDiveProvider(diveId)).value ??
        const <domain.PendingPhotoSuggestion>[];
    final linked =
        ref.watch(connectorLinkedAssetIdsProvider).value ?? const <String>{};
    final immichIds = ref.watch(immichAccountIdsProvider);
    final immichSignedIn =
        ref.watch(immichSignedInIdsProvider).value ?? const <String>{};
    final lightroomId = ref.watch(lightroomAccountProvider).value?.id;
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final dismissed = dismissedSuggestionsInSitting(session);
        // An asset the sitting holds, under whichever account: a
        // suggestion from before accounts names none, while its held row
        // names the Lightroom account it was prepared under.
        final held = {
          for (final a in sittingMedia(session).added)
            if (a.preview.sourceType == MediaSourceType.serviceConnector)
              ?a.preview.remoteAssetId,
        };
        final bySource = <_Source, List<domain.PendingPhotoSuggestion>>{};
        for (final s in suggestions) {
          final assetId = s.remoteAssetId;
          if (assetId == null ||
              linked.contains(assetId) ||
              dismissed.contains(s.id) ||
              held.contains(assetId)) {
            continue;
          }
          // Lightroom's only when it names no account (from before
          // accounts) or the Lightroom one: a removed Immich account's
          // suggestion must never be read as a Lightroom asset.
          final accountId = s.connectorAccountId;
          final source = immichIds.contains(accountId)
              ? _Source.immich
              : accountId == null || accountId == lightroomId
              ? _Source.lightroom
              : null;
          final shown = switch (source) {
            _Source.immich => immichSignedIn.contains(accountId),
            _Source.lightroom => lightroomUiEnabled,
            null => false,
          };
          if (shown) (bySource[source!] ??= []).add(s);
        }
        if (bySource.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final MapEntry(key: source, value: list) in bySource.entries)
              _SuggestionStrip(
                title: switch (source) {
                  _Source.immich => context.l10n.media_immich_suggestions_title,
                  _Source.lightroom =>
                    context.l10n.media_lightroom_suggestions_title,
                },
                suggestions: list,
                thumbnail: (s) => _thumbnail(ref, source, s),
                onAccept: (s) => _accept(context, ref, source, s),
                onDismiss: (s) => _dismiss(ref, s),
              ),
          ],
        );
      },
    );
  }

  // Each method below reads what it needs through [ref] before its first
  // await: the row may close while it runs (Save locks the dive, or the
  // diver leaves), and a closed widget's ref throws.

  Future<Uint8List?> _thumbnail(
    WidgetRef ref,
    _Source source,
    domain.PendingPhotoSuggestion suggestion,
  ) async {
    final assetId = suggestion.remoteAssetId;
    if (assetId == null) return null;
    try {
      switch (source) {
        case _Source.immich:
          final adapter = ref.read(immichAccountAdapterProvider);
          final account = await _immichAccount(
            ref.read(immichAccountsProvider.future),
            suggestion,
          );
          if (account == null) return null;
          final client = await adapter.clientFor(account);
          return await client?.thumbnail(assetId);
        case _Source.lightroom:
          final api = ref.read(lightroomApiClientProvider);
          final account = await ref.read(lightroomAccountProvider.future);
          final catalogId = account?.accountIdentifier;
          if (catalogId == null) return null;
          return await api.getRendition(
            catalogId: catalogId,
            assetId: assetId,
            size: 'thumbnail2x',
          );
      }
    } on Exception {
      return null;
    }
  }

  static Future<accounts.ConnectedAccount?> _immichAccount(
    Future<List<accounts.ConnectedAccount>> all,
    domain.PendingPhotoSuggestion suggestion,
  ) async {
    for (final account in await all) {
      if (account.id == suggestion.connectorAccountId) return account;
    }
    return null;
  }

  /// The row accepting [suggestion] would write; null when its account is
  /// gone or the server no longer has the asset.
  static Future<PreparedMedia?> _prepare(
    WidgetRef ref,
    _Source source,
    domain.PendingPhotoSuggestion suggestion,
  ) {
    switch (source) {
      case _Source.immich:
        final service = ref.read(immichScanServiceProvider);
        final all = ref.read(immichAccountsProvider.future);
        return () async {
          final account = await _immichAccount(all, suggestion);
          return account == null
              ? null
              : await service.prepareSuggestion(
                  account: account,
                  suggestion: suggestion,
                );
        }();
      case _Source.lightroom:
        final service = ref.read(lightroomScanServiceProvider);
        final lightroom = ref.read(lightroomAccountProvider.future);
        return () async {
          final account = await lightroom;
          return account == null
              ? null
              : await service.prepareSuggestion(
                  account: account,
                  suggestion: suggestion,
                );
        }();
    }
  }

  /// Builds the row the suggestion becomes and holds it in the sitting.
  /// One whose asset the server no longer has is dismissed instead.
  Future<void> _accept(
    BuildContext context,
    WidgetRef ref,
    _Source source,
    domain.PendingPhotoSuggestion suggestion,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final repository = ref.read(mediaRepositoryProvider);
    final preparing = _prepare(ref, source, suggestion);
    final PreparedMedia? prepared;
    try {
      prepared = await preparing;
    } on Exception catch (e) {
      if (messenger.mounted) {
        // Each source in its own words, as its scan words a failure.
        final text = switch (source) {
          _Source.immich => immichErrorText(l10n, e),
          _Source.lightroom =>
            e is CloudStorageException ? e.displayMessage : e.toString(),
        };
        messenger.showSnackBar(SnackBar(content: Text(text)));
      }
      return;
    }
    if (prepared == null) {
      _dismissWith(repository, suggestion);
      return;
    }
    addMediaToSitting(session, [HeldMediaRow(prepared)]);
    // Keyed by the held row, whose account may name what an older
    // suggestion left out.
    final assetId = prepared.item.remoteAssetId;
    if (assetId == null) return;
    clearAcceptedSuggestionsAtSave(
      session,
      connectorAccountId: prepared.item.connectorAccountId,
      remoteAssetId: assetId,
      clear: repository.deleteSuggestionsForRemoteAsset,
    );
  }

  void _dismiss(WidgetRef ref, domain.PendingPhotoSuggestion suggestion) =>
      _dismissWith(ref.read(mediaRepositoryProvider), suggestion);

  void _dismissWith(
    MediaRepository repository,
    domain.PendingPhotoSuggestion suggestion,
  ) => dismissSuggestionInSitting(
    session,
    suggestion.id,
    dismiss: repository.dismissPendingSuggestion,
  );
}

class _SuggestionStrip extends StatelessWidget {
  const _SuggestionStrip({
    required this.title,
    required this.suggestions,
    required this.thumbnail,
    required this.onAccept,
    required this.onDismiss,
  });

  final String title;
  final List<domain.PendingPhotoSuggestion> suggestions;
  final Future<Uint8List?> Function(domain.PendingPhotoSuggestion) thumbnail;
  final void Function(domain.PendingPhotoSuggestion) onAccept;
  final void Function(domain.PendingPhotoSuggestion) onDismiss;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: Spacing.s16),
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: Spacing.s8),
        SizedBox(
          height: 132,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: suggestions.length,
            separatorBuilder: (_, _) => const SizedBox(width: Spacing.s8),
            itemBuilder: (context, index) {
              final suggestion = suggestions[index];
              return _SuggestionCard(
                key: ValueKey(suggestion.id),
                thumbnail: () => thumbnail(suggestion),
                onAccept: () => onAccept(suggestion),
                onDismiss: () => onDismiss(suggestion),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SuggestionCard extends StatefulWidget {
  const _SuggestionCard({
    required this.thumbnail,
    required this.onAccept,
    required this.onDismiss,
    super.key,
  });

  final Future<Uint8List?> Function() thumbnail;
  final VoidCallback onAccept;
  final VoidCallback onDismiss;

  @override
  State<_SuggestionCard> createState() => _SuggestionCardState();
}

class _SuggestionCardState extends State<_SuggestionCard> {
  /// Fetched once: the sitting rebuilds the row on every change.
  late final Future<Uint8List?> _bytes = widget.thumbnail();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 120,
      child: Column(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Radii.r8),
              child: FutureBuilder<Uint8List?>(
                future: _bytes,
                builder: (context, snapshot) {
                  final bytes = snapshot.data;
                  if (bytes == null) {
                    return ColoredBox(
                      color: colorScheme.surfaceContainerHighest,
                      child: const Center(child: Icon(Icons.photo_outlined)),
                    );
                  }
                  return Image.memory(
                    bytes,
                    fit: BoxFit.cover,
                    width: double.infinity,
                  );
                },
              ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton(
                icon: Icon(Icons.check, color: colorScheme.primary),
                visualDensity: VisualDensity.compact,
                tooltip: context.l10n.media_lightroom_suggestion_accept,
                onPressed: widget.onAccept,
              ),
              IconButton(
                icon: Icon(Icons.close, color: colorScheme.outline),
                visualDensity: VisualDensity.compact,
                tooltip: context.l10n.media_lightroom_suggestion_dismiss,
                onPressed: widget.onDismiss,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
