import 'package:flutter/foundation.dart';

import 'package:collection/collection.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// A trip page as a photo dropped on its trip finds it (issue #1746): the
/// trip it shows and its open sitting, null while the trip is locked. The
/// trip counterpart of `openGearSittingsProvider`.
@immutable
class OpenTripSitting {
  const OpenTripSitting({
    required this.page,
    required this.tripId,
    required this.session,
    required this.showPhotos,
  });

  /// The page this entry is for: each page has at most one.
  final Object page;

  final String tripId;

  /// The open sitting, or null while the trip is locked.
  final EditSession<Trip>? session;

  /// Brings the Photos tab into view, so a held drop shows.
  final VoidCallback showPhotos;
}

/// Every trip page alive, oldest first, locked or not, each keeping its own
/// entry ([withTripPage]) from the time it is built until it goes.
final openTripSittingsProvider = StateProvider<List<OpenTripSitting>>(
  (ref) => const [],
);

/// [pages] once [page] shows [entry]: its entry replaced where it stands,
/// added at the end if it had none, or taken away when [entry] is null.
List<OpenTripSitting> withTripPage(
  List<OpenTripSitting> pages, {
  required Object page,
  required OpenTripSitting? entry,
}) {
  final at = pages.indexWhere((p) => identical(p.page, page));
  if (entry == null) {
    return at < 0 ? pages : [...pages.take(at), ...pages.skip(at + 1)];
  }
  if (at < 0) return [...pages, entry];
  return [...pages.take(at), entry, ...pages.skip(at + 1)];
}

/// The newest page on [tripId] in [pages], the one on top, or null.
OpenTripSitting? openTripSittingFor(
  List<OpenTripSitting> pages,
  String tripId,
) => pages.lastWhereOrNull((p) => p.tripId == tripId);

/// The sitting a photo dropped on [tripId] is held in, given the newest
/// [open] page on it, or null when the drop is refused (the trip is locked,
/// being saved, or no page shows it).
EditSession<Trip>? tripDropSitting({
  required OpenTripSitting? open,
  required String tripId,
}) {
  if (open == null || open.tripId != tripId) return null;
  final session = open.session;
  if (session == null || session.isDisposed || session.isFrozen) return null;
  return session;
}
