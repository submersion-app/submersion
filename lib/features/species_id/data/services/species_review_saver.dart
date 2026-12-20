import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/media/data/services/species_tagging_service.dart';
import 'package:submersion/features/species_id/data/services/review_save_gate.dart';
import 'package:submersion/features/species_id/data/services/suggestion_acceptor.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/pack_candidate.dart';
import 'package:submersion/features/species_id/domain/entities/species_review.dart';
import 'package:submersion/features/species_id/domain/services/identification_rules.dart';
import 'package:submersion/features/species_id/domain/value_objects/species_review_edits.dart';

/// Writes what the diver decided on Species to review (issue #4727), all
/// as one History entry. The page holds its decisions until Save, like
/// bulk edit, so nothing here needs the record unlocked.
class SpeciesReviewSaver {
  SpeciesReviewSaver({
    ReviewSaveGate? gate,
    required SpeciesTaggingService tagging,
    required SuggestionAcceptor acceptor,
    required Future<void> Function(String mediaId, List<String> ids) dismiss,
    required Future<void> Function(
      String mediaId,
      List<String> ids,
      String speciesId,
    )
    claim,
    required Future<void> Function(
      String mediaId,
      String fromSpeciesId,
      String toSpeciesId,
    )
    reclaim,
    required Future<void> Function(String mediaId) reconcile,
    required Future<List<TaggedSpecies>> Function(String mediaId) taggedSpecies,
  }) : _gate = gate ?? ReviewSaveGate(),
       _tagging = tagging,
       _acceptor = acceptor,
       _dismiss = dismiss,
       _claim = claim,
       _reclaim = reclaim,
       _reconcile = reconcile,
       _taggedSpecies = taggedSpecies;

  /// Holds the review's reloads back while a save writes (issue #5996).
  final ReviewSaveGate _gate;
  final SpeciesTaggingService _tagging;
  final SuggestionAcceptor _acceptor;
  final Future<void> Function(String, List<String>) _dismiss;

  /// Claims a suggestion's animals for the species the diver named.
  final Future<void> Function(String, List<String>, String) _claim;

  /// Claims the animals the app accepted as one species for another.
  final Future<void> Function(String, String, String) _reclaim;
  final Future<void> Function(String) _reconcile;

  /// The species tagged on a media item now, to find the tag a suggestion's
  /// species has there.
  final Future<List<TaggedSpecies>> Function(String) _taggedSpecies;

  Future<void> save(SpeciesReviewEdits edits, List<ReviewGroup> groups) {
    if (edits.isEmpty) return Future.value();
    return _gate.during(
      () => ChangeLogScope.bulk(
        DatabaseService.instance.databaseOrNull,
        label: ChangeLogLabels.speciesReview,
        body: () => _writeAll(edits, groups),
      ),
    );
  }

  Future<void> _writeAll(
    SpeciesReviewEdits edits,
    List<ReviewGroup> groups,
  ) async {
    final touched = <String>{};
    for (final group in groups) {
      for (final row in [...group.tagged, ...group.suggested]) {
        for (final item in row.items) {
          final decision = edits.decisionFor(row.key, item.media.id);
          if (decision == null) continue;
          await _write(
            row,
            item,
            decision,
            edits.namedFor(row.key, item.media.id),
          );
          touched.add(item.media.id);
        }
      }
    }
    for (final mediaId in touched) {
      await _reconcile(mediaId);
    }
  }

  /// Writes what the diver meant, keep or drop, against the media item's
  /// tag of the species as it stands now. The page holds decisions while
  /// the app or a sync may tag that species meanwhile (an auto-apply turns
  /// a suggestion into the app's tag), and Save may come before the page
  /// has read it: a held Add then confirms the app's tag, and a held
  /// Dismiss removes it.
  Future<void> _write(
    ReviewRow row,
    ReviewItem item,
    ReviewDecision decision,
    NamedSpecies? named,
  ) async {
    final mediaId = item.media.id;
    final suggestion = item.suggestion;
    final speciesId =
        item.tag?.speciesId ??
        row.speciesId ??
        await _taggedMatching(mediaId, suggestion!.top.candidate);
    final current = speciesId == null
        ? null
        : await _tagging.findTag(mediaId, speciesId);
    final appTag = current != null && current.unconfirmed;
    // Another species names its species now, as the sheet's Add does. One
    // that comes out as the row's own species (a match under a synonym's
    // key) is its Yes: rejecting the tag first could take the species the
    // app made for it, before the same species is tagged again.
    final rightId = decision == ReviewDecision.another && named != null
        ? named.species?.id ?? (await _acceptor.resolve(named.candidate!)).id
        : null;
    if (decision.keeps || (rightId != null && rightId == speciesId)) {
      if (appTag) {
        await _tagging.confirmTag(mediaId: mediaId, speciesId: speciesId!);
      } else if (current == null && suggestion != null) {
        // A row of suggestions only resolves its candidate, as the sheet's
        // Add does; a row the app tagged already names its species.
        final species =
            speciesId ?? (await _acceptor.resolve(suggestion.top.candidate)).id;
        await _tagging.tagPhoto(mediaId: mediaId, speciesId: species);
      }
      // A tag the diver confirmed meanwhile is theirs already.
      return;
    }
    if (rightId != null) {
      await _another(mediaId, speciesId, suggestion, rightId, appTag: appTag);
      return;
    }
    // Only the app's tag goes: one confirmed elsewhere since is the
    // diver's now, whatever was held here, and a suggestion's Dismiss never
    // takes a tag.
    if (appTag) {
      await _tagging.rejectTag(mediaId: mediaId, speciesId: speciesId!);
    }
    if (suggestion != null) {
      await _dismiss(mediaId, suggestion.identificationIds);
    }
  }

  /// The item is [rightId], not the row's species [wrongId] (issue #5854).
  /// The app's tag of that species goes, its animals and the suggestion's
  /// are claimed for the species named rather than dismissed, so the
  /// reconcile after Save labels them with it, and the species named is
  /// tagged as the diver's own. A tag of the wrong species confirmed
  /// elsewhere since stays, as with Remove: the diver's now.
  Future<void> _another(
    String mediaId,
    String? wrongId,
    SpeciesSuggestion? suggestion,
    String rightId, {
    required bool appTag,
  }) async {
    if (appTag) {
      await _reclaim(mediaId, wrongId!, rightId);
      await _tagging.rejectTag(mediaId: mediaId, speciesId: wrongId);
    }
    if (suggestion != null) {
      await _claim(mediaId, suggestion.identificationIds, rightId);
    }
    final right = await _tagging.findTag(mediaId, rightId);
    if (right == null) {
      await _tagging.tagPhoto(mediaId: mediaId, speciesId: rightId);
    } else if (right.unconfirmed) {
      await _tagging.confirmTag(mediaId: mediaId, speciesId: rightId);
    }
  }

  /// The species tagged on [mediaId] that [candidate] names, or null.
  Future<String?> _taggedMatching(
    String mediaId,
    PackCandidate candidate,
  ) async {
    for (final tagged in await _taggedSpecies(mediaId)) {
      if (candidateMatches(candidate, tagged)) return tagged.speciesId;
    }
    return null;
  }
}
