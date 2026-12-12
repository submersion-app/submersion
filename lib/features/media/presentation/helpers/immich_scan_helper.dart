import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/features/media/presentation/helpers/media_hold.dart';
import 'package:submersion/features/media/presentation/helpers/offer_site_review_after_import.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/lightroom_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/settings/presentation/pages/immich_settings_page.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

String _scanErrorText(AppLocalizations l10n, Object error) =>
    immichErrorText(l10n, error, other: l10n.settings_immich_scan_failed);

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
    // no dives it asked the server nothing, so the failure still stands.
    if (dives.isNotEmpty) {
      await state.setLastError(null);
      container.invalidate(immichPollProblemsProvider);
    }
    _replaceSnackBar(
      messenger,
      l10n.settings_immich_scan_summary(
        summary.attached,
        summary.suggested,
        summary.skippedExisting,
      ),
    );
    for (final dive in dives) {
      container.invalidate(pendingSuggestionsForDiveProvider(dive.id));
      container.invalidate(mediaForDiveProvider(dive.id));
    }
    if (context.mounted) {
      await offerSiteReviewAfterImport(context, ref, dives.map((d) => d.id));
    }
  } on Exception catch (e) {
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
  final service = ref.read(immichScanServiceProvider);
  final messenger = ScaffoldMessenger.of(context);
  final l10n = context.l10n;

  messenger.showSnackBar(
    SnackBar(content: Text(l10n.settings_immich_scan_running)),
  );
  try {
    final rows = [
      for (final account in accounts)
        if (signedIn.contains(account.id))
          for (final dive in dives)
            ...await service.prepareForDive(
              account: account,
              dive: dive,
              albumIds: await ref
                  .read(immichConnectorStateProvider(account.id))
                  .albumIds(),
              includePartners: await ref
                  .read(immichConnectorStateProvider(account.id))
                  .includePartners(),
            ),
    ];
    if (rows.isEmpty) {
      _replaceSnackBar(messenger, l10n.media_diveScan_noPhotosFound);
      return;
    }
    _replaceSnackBar(messenger, null);
    if (session.isDisposed || session.isFrozen) return;
    addMediaToSitting(session, [for (final r in rows) HeldMediaRow(r)]);
  } on Exception catch (e) {
    _replaceSnackBar(messenger, _scanErrorText(l10n, e));
  }
}

/// Replaces the running scan's snackbar with [text], if any. Skips a
/// messenger that is gone: the scan outlives its page.
void _replaceSnackBar(ScaffoldMessengerState messenger, String? text) {
  if (!messenger.mounted) return;
  messenger.hideCurrentSnackBar();
  if (text != null) messenger.showSnackBar(SnackBar(content: Text(text)));
}
