import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/species_id/domain/entities/species_batch.dart';
import 'package:submersion/features/species_id/domain/entities/species_review.dart';
import 'package:submersion/features/species_id/presentation/providers/species_batch_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_review_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_batch_end_notice.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// What the app root tells about Find species over many dives (issue
/// #5127), whatever screen the diver is on: a run carried on at the start,
/// and the end of a run.
class SpeciesBatchAppNotices {
  SpeciesBatchAppNotices({
    required WidgetRef ref,
    required GlobalKey<ScaffoldMessengerState> messenger,
    required VoidCallback openReview,
  }) : _ref = ref,
       _messenger = messenger,
       _openReview = openReview;

  final WidgetRef _ref;
  final GlobalKey<ScaffoldMessengerState> _messenger;
  final VoidCallback _openReview;

  /// Carries on a run the app was closed in, and says so: it starts without
  /// the diver asking.
  Future<void> resume() async {
    final int? dives;
    try {
      dives = await _ref.read(speciesBatchResumerProvider)();
    } on Object {
      return;
    }
    if (dives == null) return;
    final ctx = _messenger.currentContext;
    if (ctx == null || !ctx.mounted) return;
    final l10n = AppLocalizations.of(ctx);
    _messenger.currentState?.showSnackBar(
      SnackBar(
        content: Text(
          l10n.speciesBatch_resumed(l10n.speciesBatch_inDives(dives)),
        ),
      ),
    );
  }

  /// Tells the end of a run, with Review when there is something to review.
  Future<void> onChanged(
    SpeciesBatchRunState? previous,
    SpeciesBatchRunState? next,
  ) async {
    if (next == null || !speciesBatchEnded(previous, next)) return;
    // Held while it is read: the count disposes itself unwatched.
    const count = LogReviewScope();
    final held = _ref.listenManual(
      speciesReviewCountProvider(count),
      (_, _) {},
    );
    int toReview;
    try {
      toReview = await _ref.read(speciesReviewCountProvider(count).future);
    } on Object {
      toReview = 0;
    } finally {
      held.close();
    }
    final ctx = _messenger.currentContext;
    if (ctx == null || !ctx.mounted) return;
    _messenger.currentState?.showSnackBar(
      speciesBatchEndSnackBar(
        AppLocalizations.of(ctx),
        next,
        toReview: toReview,
        onReview: _openReview,
      ),
    );
  }
}
