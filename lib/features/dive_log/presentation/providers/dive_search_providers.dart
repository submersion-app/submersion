import 'package:flutter/widgets.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/query/dive_filter_query.dart';
import 'package:submersion/features/dive_log/query/dive_number_query.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/query/presentation/providers/query_cache_awaits.dart';
import 'package:submersion/features/query/presentation/widgets/save_query_flow.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// How long typing rests before the dive list re-runs the search (#2773).
const Duration kDiveSearchDebounce = Duration(milliseconds: 300);

/// Rows in the inline jump-to-dive list under the search field.
const int kDiveJumpResultLimit = 5;

const _log = LoggerService('DiveSearch');

/// The diver opened the search row (the search icon, Cmd/Ctrl+K, or
/// focusing the field). The row also shows whenever anything is filtered;
/// see [diveSearchBarVisibleProvider].
final diveSearchBarOpenProvider = StateProvider<bool>((ref) => false);

/// Set by whatever opens the row and wants the caret in it; the row takes
/// the request (and clears it) once it is built.
final diveSearchFocusPendingProvider = StateProvider<bool>((ref) => false);

/// Bumped by every close or clear of the search ([closeDiveSearch]), so
/// the row drops text still waiting on its debounce, which would otherwise
/// land after the clear. Clear all, Close, Esc and the empty state's Clear
/// filters all go through it.
final diveSearchClearTickProvider = StateProvider<int>((ref) => 0);

/// Whether the search row is on screen: opened, or anything filtered, so a
/// search is never active out of sight.
final diveSearchBarVisibleProvider = Provider<bool>(
  (ref) =>
      ref.watch(diveSearchBarOpenProvider) ||
      ref.watch(diveFilterProvider).hasActiveFilters,
);

/// The jump-to-dive rows for [query]: the typed query ALONE over every dive
/// of the diver the list shows, ignoring the list's other axes, newest first.
/// A query of only a number puts the dives with that number first (#3455). A
/// failure hides the rows rather than surfacing an error over the list.
final diveJumpResultsProvider = FutureProvider.autoDispose
    .family<List<DiveSummary>, QueryNode>((ref, query) async {
      final diverId =
          ref.watch(otherDiveListOwnerProvider) ??
          await ref.watch(validatedCurrentDiverIdProvider.future);
      final repository = ref.watch(diveRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchDivesChanges());
      final disabledRules = ref.watch(safetyReviewDisabledRulesProvider);
      try {
        // A query naming `deco` or `gear.serviceDue` reads a cache of engine
        // verdicts (#2365, #4461): wait for it, and re-run when it is
        // written. Inside the try, so a failed cache write hides the rows
        // like any other failure.
        final touched = diveFilterTablesTouched(DiveFilterState(query: query));
        final prepared = await prepareDiveListQuery(
          ref,
          repository,
          diverId,
          touched,
        );
        final caches = touched.intersection(queryCacheTables);
        if (caches.isNotEmpty) {
          ref.invalidateSelfWhen(repository.watchTables(caches));
        }
        Future<List<DiveSummary>> fetch(QueryNode node) =>
            prepared.getDiveSummaries(
              diverId: diverId,
              filter: DiveFilterState(query: node),
              limit: kDiveJumpResultLimit,
              disabledSafetyRules: disabledRules,
            );
        final number = bareDiveNumber(query);
        if (number == null) return await fetch(query);
        final (numbered, text) = await (
          _numberedOrNone(fetch, number),
          fetch(query),
        ).wait;
        final seen = {for (final d in numbered) d.id};
        return [
          ...numbered,
          ...text.where((d) => !seen.contains(d.id)),
        ].take(kDiveJumpResultLimit).toList();
      } catch (e, stackTrace) {
        _log.error(
          'Jump-to-dive query failed',
          error: e,
          stackTrace: stackTrace,
        );
        return const <DiveSummary>[];
      }
    });

/// The dives numbered [number], or none when that lookup fails: the text
/// matches still show, as they did before a number had rows of its own.
Future<List<DiveSummary>> _numberedOrNone(
  Future<List<DiveSummary>> Function(QueryNode node) fetch,
  int number,
) async {
  try {
    return await fetch(diveNumberQuery(number));
  } catch (e, stackTrace) {
    _log.error('Dive number lookup failed', error: e, stackTrace: stackTrace);
    return const <DiveSummary>[];
  }
}

/// Saves the whole dive search (#2773, spec 5.4) as one saved query under a
/// name the diver gives; a provider so tests can stand in for the dialog
/// and the repository.
final diveSearchSaverProvider =
    Provider<
      Future<void> Function(BuildContext context, WidgetRef ref, QueryNode node)
    >(
      (ref) =>
          (context, widgetRef, node) => saveQueryFromEditor(
            context,
            widgetRef,
            subject: QuerySubject.dives,
            node: node,
          ),
    );
