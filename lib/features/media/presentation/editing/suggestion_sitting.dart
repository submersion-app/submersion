import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The held change that dismisses connector suggestions at Save.
const String suggestionDismissKey = 'media.suggestions.dismissed';

/// The suggestion ids dismissed in [session] and not yet saved.
Set<String> dismissedSuggestionsInSitting<T>(EditSession<T> session) =>
    (session.isDisposed
        ? null
        : session.recall<Set<String>>(suggestionDismissKey)) ??
    const {};

/// Dismisses suggestion [id] in [session]: the row hides it at once and
/// [dismiss] runs for every dismissed id at Save (issue #4527), under the
/// media card, so Cancel brings the suggestion back.
void dismissSuggestionInSitting<T>(
  EditSession<T> session,
  String id, {
  required Future<void> Function(String id) dismiss,
}) {
  if (session.isDisposed || session.isFrozen) return;
  final cardId = sittingMediaCardId(session);
  if (cardId == null) return;
  final next = {...dismissedSuggestionsInSitting(session), id};
  session
    ..remember(suggestionDismissKey, next)
    ..holdChange(
      suggestionDismissKey,
      cardId: cardId,
      write: () async {
        for (final dismissed in next) {
          await dismiss(dismissed);
        }
      },
    );
}

/// The held change that clears accepted assets' suggestions at Save.
const String suggestionAcceptKey = 'media.suggestions.accepted';

/// Holds, beside an accepted suggestion's row, the removal at Save of every
/// suggestion for its asset (an ambiguous match makes one per candidate
/// dive), so none comes back once the photo is unlinked again. Runs only
/// for an asset whose row the sitting still holds when it saves: a row
/// taken out before Save keeps its suggestions.
void clearAcceptedSuggestionsAtSave<T>(
  EditSession<T> session, {
  required String? connectorAccountId,
  required String remoteAssetId,
  required Future<void> Function(String remoteAssetId) clear,
}) {
  if (session.isDisposed || session.isFrozen) return;
  final cardId = sittingMediaCardId(session);
  if (cardId == null) return;
  // Keyed as the sitting keys its rows ([mediaSameFileKey]).
  final accepted = <String, String>{
    ...?session.recall<Map<String, String>>(suggestionAcceptKey),
    'remote:$connectorAccountId:$remoteAssetId': remoteAssetId,
  };
  session
    ..remember(suggestionAcceptKey, accepted)
    ..holdChange(
      suggestionAcceptKey,
      cardId: cardId,
      write: () async {
        final held = {
          for (final a in sittingMedia(session).added)
            ?mediaSameFileKey(a.preview),
        };
        for (final MapEntry(key: key, value: assetId) in accepted.entries) {
          if (held.contains(key)) await clear(assetId);
        }
      },
    );
}
