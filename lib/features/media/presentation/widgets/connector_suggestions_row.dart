import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/providers/account_providers.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart'
    as domain;
import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/features/media/presentation/helpers/media_hold.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/lightroom_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The connector account [suggestion] came from: the Lightroom account when
/// it names that one or none (rows from before accounts), else the library
/// row it names. Null when that account is gone.
Future<ConnectedAccount?> _accountFor(
  WidgetRef ref,
  domain.PendingPhotoSuggestion suggestion,
) async {
  final lightroom = await ref.read(lightroomAccountProvider.future);
  final id = suggestion.connectorAccountId;
  if (id == null || id == lightroom?.id) return lightroom;
  return ref.read(connectedAccountsRepositoryProvider).getById(id);
}

/// Ambiguous connector matches for a dive (Lightroom and Immich): a
/// horizontal row of suggestion cards with per-card accept and dismiss.
/// Renders nothing when there are no live connector suggestions.
///
/// Shown only in the open Media card (issue #4527): Accept holds the photo
/// in [session] until its Save, as the card's scans do. Dismiss writes at
/// once: it changes no dive, only what is offered.
class ConnectorSuggestionsRow extends ConsumerWidget {
  const ConnectorSuggestionsRow({
    required this.diveId,
    required this.session,
    this.includeLightroom = true,
    super.key,
  });

  final String diveId;

  /// The dive's sitting, which holds accepted photos until Save.
  final EditSession<Dive> session;

  /// Whether Lightroom suggestions show; without, only Immich ones do
  /// (Lightroom is hidden pending Adobe review, `lightroomUiEnabled`).
  final bool includeLightroom;

  Future<void> _accept(
    WidgetRef ref,
    domain.PendingPhotoSuggestion suggestion,
  ) async {
    final account = await _accountFor(ref, suggestion);
    if (account == null) return;
    final dive = session.working;
    // The row a suggestion becomes names its own account, so each service
    // later reads the asset from the right server.
    final row = await switch (account.kind) {
      AccountKind.immich =>
        ref
            .read(immichScanServiceProvider)
            .prepareSuggestion(
              account: account,
              suggestion: suggestion,
              dive: dive,
            ),
      _ =>
        ref
            .read(lightroomScanServiceProvider)
            .prepareSuggestion(
              account: account,
              suggestion: suggestion,
              dive: dive,
            ),
    };
    if (row == null || session.isDisposed || session.isFrozen) return;
    addMediaToSitting(session, [HeldMediaRow(row)]);
  }

  Future<void> _dismiss(
    WidgetRef ref,
    domain.PendingPhotoSuggestion suggestion,
  ) async {
    await ref
        .read(mediaRepositoryProvider)
        .dismissPendingSuggestion(suggestion.id);
    ref.invalidate(pendingSuggestionsForDiveProvider(diveId));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListenableBuilder(
    // Rebuilt as the sitting changes: an accepted card leaves the row.
    listenable: session,
    builder: (context, _) => _build(context, ref),
  );

  Widget _build(BuildContext context, WidgetRef ref) {
    final held = {
      for (final add in sittingMedia(session).added) ?add.preview.remoteAssetId,
    };
    final immichIds = {
      for (final account
          in ref.watch(immichAccountsProvider).value ??
              const <ConnectedAccount>[])
        account.id,
    };
    if (!includeLightroom && immichIds.isEmpty) return const SizedBox.shrink();
    // .value keeps showing the previous list during reloads instead of
    // flashing empty (AsyncValue reload-flicker trap).
    final suggestions =
        ref
            .watch(pendingSuggestionsForDiveProvider(diveId))
            .value
            ?.where(
              (s) =>
                  s.remoteAssetId != null &&
                  !held.contains(s.remoteAssetId) &&
                  (includeLightroom ||
                      immichIds.contains(s.connectorAccountId)),
            )
            .toList() ??
        const <domain.PendingPhotoSuggestion>[];
    if (suggestions.isEmpty) return const SizedBox.shrink();

    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        Text(
          context.l10n.media_connector_suggestions_title,
          style: textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 132,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: suggestions.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final suggestion = suggestions[index];
              return _SuggestionCard(
                suggestion: suggestion,
                onAccept: () => _accept(ref, suggestion),
                onDismiss: () => _dismiss(ref, suggestion),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SuggestionCard extends ConsumerWidget {
  const _SuggestionCard({
    required this.suggestion,
    required this.onAccept,
    required this.onDismiss,
  });

  final domain.PendingPhotoSuggestion suggestion;
  final VoidCallback onAccept;
  final VoidCallback onDismiss;

  Future<Uint8List?> _thumbnail(WidgetRef ref) async {
    final assetId = suggestion.remoteAssetId;
    if (assetId == null) return null;
    try {
      final account = await _accountFor(ref, suggestion);
      if (account == null) return null;
      if (account.kind == AccountKind.immich) {
        final client = await ref
            .read(immichAccountAdapterProvider)
            .clientFor(account);
        return await client?.thumbnail(assetId);
      }
      final catalogId = account.accountIdentifier;
      if (catalogId == null) return null;
      return await ref
          .read(lightroomApiClientProvider)
          .getRendition(
            catalogId: catalogId,
            assetId: assetId,
            size: 'thumbnail2x',
          );
    } on Exception {
      return null;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 120,
      child: Column(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: FutureBuilder<Uint8List?>(
                future: _thumbnail(ref),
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
                onPressed: onAccept,
              ),
              IconButton(
                icon: Icon(Icons.close, color: colorScheme.outline),
                visualDensity: VisualDensity.compact,
                tooltip: context.l10n.media_lightroom_suggestion_dismiss,
                onPressed: onDismiss,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
