import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/data/repositories/manifest_subscription_repository.dart';
import 'package:submersion/features/media/data/services/network_credentials_service.dart';
import 'package:submersion/features/media/data/synology/synology_album_source.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/network_sources_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/media/presentation/widgets/synology_password_dialog.dart';

/// The keychain refused a share password [resolveSharePassword] was saving,
/// told apart from its other failures (reading the subscription, polling)
/// so a caller can say "save failed" only when a save failed.
class SharePasswordSaveException implements Exception {
  const SharePasswordSaveException(this.cause);

  final Object cause;

  @override
  String toString() => '$cause';
}

/// The subscription whose share password opens [url], a shared album's photo
/// that belongs to [ownSubscriptionId].
///
/// Mostly its own. A photo that album dropped can be shown through another
/// album's link while it stays its own album's (issue #5983), and then only
/// the other album's password opens it. A link no album here has falls back
/// to the photo's own album.
Future<String> subscriptionOpening(
  WidgetRef ref,
  Uri url, {
  required String ownSubscriptionId,
}) async {
  final share = SynologyShareLink.tryParseApiUri(url);
  if (share == null) return ownSubscriptionId;
  final opening = [
    for (final sub
        in await ref.read(manifestSubscriptionRepositoryProvider).listAll())
      if (SynologyShareLink.tryParseShareUrl(sub.manifestUrl) case final link?)
        if (link.nasKey == share.nasKey && link.code == share.code) sub,
  ];
  if (opening.isEmpty || opening.any((s) => s.id == ownSubscriptionId)) {
    return ownSubscriptionId;
  }
  // One that polls first: a paused album's photos are not kept up to date.
  return (opening.where((s) => s.isActive).firstOrNull ?? opening.first).id;
}

/// Asks for a shared album's password while its subscription's last poll
/// says it wants one, saves each answer for that share and polls again,
/// until the poll gets past the password or the user cancels.
///
/// [polled] is what the caller's own poll returned; returned unchanged when
/// nothing was asked, else what the last poll here returned. Shared by the
/// subscription card's Poll now and the Set up this device card, so both
/// fix a missing password the same way.
Future<bool> resolveSharePassword(
  BuildContext context,
  WidgetRef ref, {
  required String subscriptionId,
  bool polled = true,
  bool askFirst = false,
}) async {
  final repo = ref.read(manifestSubscriptionRepositoryProvider);
  final credentials = ref.read(networkCredentialsServiceProvider);
  final poller = ref.read(subscriptionPollerProvider);
  // Held, not ref: the caller (a sheet) may be dismissed while this awaits.
  final container = ProviderScope.containerOf(context, listen: false);
  // [askFirst]: the caller already knows the password is wanted (a photo
  // check found no session), though the last poll may not have said so yet.
  var ask = askFirst;
  while (context.mounted) {
    final sub = await repo.getById(subscriptionId);
    if (sub == null) break;
    final share = SynologyShareLink.tryParseShareUrl(sub.manifestUrl);
    final error = sub.lastError;
    if (share == null ||
        !(ask || synologyNeedsPassword(error)) ||
        !context.mounted) {
      break;
    }
    ask = false;
    final password = await showSynologyPasswordDialog(
      context,
      shareLabel: sub.label,
      rejected: error == kSynologyPasswordRejectedMessage,
    );
    if (password == null) break;
    try {
      await credentials.save(
        hostname: NetworkCredentialsService.synologyShareKey(share),
        authType: kSynologyShareAuthType,
        password: password,
        // No display name: the row is named after its album where one
        // reads the share, and a stored label would stay in one language.
      );
    } catch (e) {
      throw SharePasswordSaveException(e);
    }
    // The Saved hosts list reads the store once; show the new row.
    container.invalidate(savedHostsProvider);
    polled = await poller.pollNow(subscriptionId, clock.now().toUtc());
  }
  return polled;
}
