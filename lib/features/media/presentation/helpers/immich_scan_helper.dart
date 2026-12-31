import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/services/connector_scan_core.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/features/media/presentation/helpers/media_hold.dart';
import 'package:submersion/features/media/presentation/helpers/offer_site_review_after_import.dart';
import 'package:submersion/features/media/presentation/pages/immich_relink_page.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/lightroom_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/settings/presentation/pages/immich_settings_page.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

String _scanErrorText(AppLocalizations l10n, Object error) =>
    immichErrorText(l10n, error, other: l10n.settings_immich_scan_failed);

/// What [scans] could not read, or null when they read it all: photos may
/// be missing, which their counts alone do not say (issue #6299).
String? _incompleteText(
  AppLocalizations l10n,
  Iterable<ConnectorScanSummary> scans,
) {
  final albums = scans.fold(0, (sum, scan) => sum + scan.albumsNotRead);
  return _lines([
    if (albums > 0) l10n.settings_immich_scan_incomplete(albums),
    if (scans.any((scan) => scan.albumListNotRead))
      l10n.settings_immich_scan_incompleteList,
  ]);
}

/// The [texts] there are, one a line; null for none.
String? _lines(List<String?> texts) {
  final lines = texts.nonNulls;
  return lines.isEmpty ? null : lines.join('\n');
}

/// Scans [account] over [dives] with progress and summary snackbars.
Future<void> runImmichScan(
  BuildContext context,
  WidgetRef ref,
  ConnectedAccount account,
  List<Dive> dives,
) async {
  final service = ref.read(immichScanServiceProvider);
  final messenger = ScaffoldMessenger.of(context);
  // Outlives the page: the refresh below still lands if the diver has left.
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = context.l10n;

  messenger.showSnackBar(
    SnackBar(content: Text(l10n.settings_immich_scan_running)),
  );
  try {
    final state = ref.read(immichConnectorStateProvider(account.id));
    final summary = await service.scanDives(
      account: account,
      dives: dives,
      albumIds: await state.albumIds(),
      includePartners: await state.includePartners(),
    );
    // A full scan that reached the server clears a kept check failure. With
    // no dives it asked the server nothing, so the failure still stands, as
    // it does when the reads ended early.
    if (dives.isNotEmpty && summary.stoppedBy == null) {
      await state.setLastError(null);
      container.invalidate(immichPollProblemsProvider);
    }
    _replaceSnackBar(
      messenger,
      _lines([
        l10n.settings_immich_scan_summary(
          summary.attached,
          summary.suggested,
          summary.skippedExisting,
        ),
        _incompleteText(l10n, [summary]),
      ]),
    );
    for (final dive in dives) {
      container.invalidate(pendingSuggestionsForDiveProvider(dive.id));
      container.invalidate(mediaForDiveProvider(dive.id));
    }
    // Photos on their dives already, from the gallery or a file: for the
    // diver to relink (issue #6293). Left alone if the page has closed; the
    // next scan finds them again.
    if (summary.relinks.isNotEmpty && context.mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ImmichRelinkPage(
            account: account,
            relinks: summary.relinks,
            dives: dives,
          ),
        ),
      );
      for (final diveId in {for (final r in summary.relinks) r.diveId}) {
        container.invalidate(mediaForDiveProvider(diveId));
      }
    }
    if (context.mounted) {
      await offerSiteReviewAfterImport(context, ref, dives.map((d) => d.id));
    }
  } on Object catch (e) {
    // An Error too: worded like any failure, not thrown on past the scan
    // with its running notice left up.
    _replaceSnackBar(messenger, _scanErrorText(l10n, e));
  }
}

/// Scans every signed-in Immich account for the dive of [session] and holds
/// the rows in the sitting until Save (issue #4527). Makes no suggestions.
Future<void> runImmichScanInSitting(
  BuildContext context,
  WidgetRef ref,
  EditSession<Dive> session,
) => runImmichScanForDivesInSitting(context, ref, session, [session.working]);

/// Scans every signed-in Immich account for each of [dives] and holds the
/// confident matches in [session] (a dive's or a trip's) until Save.
/// Makes no suggestions.
Future<void> runImmichScanForDivesInSitting<T>(
  BuildContext context,
  WidgetRef ref,
  EditSession<T> session,
  List<Dive> dives,
) async {
  final accounts = await ref.read(immichAccountsProvider.future);
  final signedIn = await ref.read(immichSignedInIdsProvider.future);
  if (!context.mounted) return;
  // Everything the scan reads through [ref], read now: the page may close
  // while it runs, and a closed page's ref throws.
  final service = ref.read(immichScanServiceProvider);
  final scans = [
    for (final account in accounts)
      if (signedIn.contains(account.id))
        (
          account: account,
          state: ref.read(immichConnectorStateProvider(account.id)),
        ),
  ];
  final messenger = ScaffoldMessenger.of(context);
  final l10n = context.l10n;

  messenger.showSnackBar(
    SnackBar(content: Text(l10n.settings_immich_scan_running)),
  );
  // An asset two accounts see (a partner's, a shared album's) is one photo:
  // held once, under the account that found it first, or the sitting's.
  final inSitting = sittingMedia(session);
  final assetIds = <String>{
    for (final held in inSitting.added)
      if (held.preview.sourceType == MediaSourceType.serviceConnector)
        ?held.preview.remoteAssetId,
  };
  final rows = <PreparedMedia>[];
  // One account that fails, with an Error too, loses only its own photos.
  Object? failure;
  final finished = <ConnectorScanSummary>[];
  for (final (:account, :state) in scans) {
    try {
      final summary = ConnectorScanSummary();
      // The dives together, so a photo goes to the dive it was taken on.
      for (final row in await service.prepareForDives(
        account: account,
        dives: dives,
        albumIds: await state.albumIds(),
        includePartners: await state.includePartners(),
        held: [
          for (final add in inSitting.added) add.preview,
          // A trip's photos this edit puts on a dive: there after Save.
          ...inSitting.moved.values,
        ],
        unlinked: inSitting.unlinked,
        summary: summary,
      )) {
        final assetId = row.item.remoteAssetId;
        if (assetId == null || assetIds.add(assetId)) rows.add(row);
      }
      finished.add(summary);
    } on Object catch (e) {
      failure ??= e;
    }
  }
  final failed = failure == null ? null : _scanErrorText(l10n, failure);
  final incomplete = _incompleteText(l10n, finished);
  if (rows.isEmpty) {
    _replaceSnackBar(
      messenger,
      _lines([failed ?? l10n.media_diveScan_noPhotosFound, incomplete]),
    );
    return;
  }
  _replaceSnackBar(messenger, _lines([failed, incomplete]));
  if (session.isDisposed || session.isFrozen) return;
  addMediaToSitting(session, [for (final r in rows) HeldMediaRow(r)]);
}

/// Replaces the running scan's snackbar with [text], if any. Skips a
/// messenger that is gone: the scan outlives its page.
void _replaceSnackBar(ScaffoldMessengerState messenger, String? text) {
  if (!messenger.mounted) return;
  messenger.hideCurrentSnackBar();
  if (text != null) messenger.showSnackBar(SnackBar(content: Text(text)));
}
