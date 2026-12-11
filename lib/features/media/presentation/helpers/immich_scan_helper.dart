import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/immich/immich_api_client.dart';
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

/// A failed Immich scan in the diver's words.
String immichScanErrorText(AppLocalizations l10n, Object error) =>
    error is ImmichApiException
    ? immichErrorText(l10n, error)
    : l10n.settings_immich_scan_failed;

/// Runs an Immich scan of [account] over [dives] with progress and summary
/// snackbars, and records it on the account's scan state.
Future<void> runImmichScan(
  BuildContext context,
  WidgetRef ref,
  ConnectedAccount account,
  List<Dive> dives,
) async {
  final state = ref.read(immichScanStateProvider(account.id));
  final service = ref.read(immichScanServiceProvider);
  final messenger = ScaffoldMessenger.of(context);
  // Outlives the page: the refresh below still lands if the diver has left.
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = context.l10n;

  messenger.showSnackBar(
    SnackBar(content: Text(l10n.settings_immich_scan_running)),
  );
  try {
    final summary = await state.record(
      () => service.scanDives(account: account, dives: dives),
    );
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
    _replaceSnackBar(messenger, immichScanErrorText(l10n, e));
  }
}

/// The open Media card's Immich scan (issue #4527): the photos every Immich
/// account signed in on this device holds for the dive of [session] are
/// found and placed as a scan does, then held in it until Save, which
/// writes them and queues their uploads. It makes no pending suggestion.
Future<void> runImmichScanInSitting(
  BuildContext context,
  WidgetRef ref,
  EditSession<Dive> session,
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
          ...await service.prepareForDive(
            account: account,
            dive: session.working,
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
    _replaceSnackBar(messenger, immichScanErrorText(l10n, e));
  }
}

/// Takes down the running scan's snackbar and shows [text] in its place, or
/// nothing when [text] is null. The scan outlives the page that started it,
/// so a messenger that has gone since is left alone.
void _replaceSnackBar(ScaffoldMessengerState messenger, String? text) {
  if (!messenger.mounted) return;
  messenger.hideCurrentSnackBar();
  if (text != null) messenger.showSnackBar(SnackBar(content: Text(text)));
}
