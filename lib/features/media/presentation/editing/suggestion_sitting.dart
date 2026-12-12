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
