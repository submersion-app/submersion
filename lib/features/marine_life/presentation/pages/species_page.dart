import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/window_fullscreen.dart';

import 'package:submersion/features/marine_life/domain/entities/seen_species.dart';
import 'package:submersion/features/marine_life/presentation/helpers/species_cover_folder_picker.dart';
import 'package:submersion/features/marine_life/presentation/providers/seen_species_providers.dart';
import 'package:submersion/features/marine_life/presentation/pages/species_detail_page.dart';
import 'package:submersion/features/marine_life/presentation/widgets/life_list_summary_pane.dart';
import 'package:submersion/features/marine_life/presentation/widgets/species_master_pane.dart';
import 'package:submersion/core/router/section_navigation.dart';
import 'package:submersion/shared/widgets/logbook_menu.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_scaffold.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/core/query/domain/query_subject.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_query_providers.dart';
import 'package:submersion/features/marine_life/query/species_query_entity.dart';
import 'package:submersion/features/query/presentation/widgets/entity_search_action.dart';
import 'package:submersion/features/query/presentation/widgets/entity_search_header.dart';
import 'package:submersion/features/query/presentation/widgets/query_chips_frame.dart';
import 'package:submersion/features/query/presentation/providers/query_id_set_providers.dart';
import 'package:submersion/features/query/presentation/widgets/query_filter_sheet.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_download_prompt.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_banner.dart';

/// The species the diver has seen across every dive, searchable and sortable,
/// as a photo-first life list (issue #5027): a header with the totals, cards
/// with each species' best picture and rarity, and Group by. On a wide
/// window the list sits beside the species it opens, or beside the life
/// list summary while none is open (issue #5531).
///
/// Reached at `/species` from the nav and from the Insights > Species
/// tab. Housekeeping
/// (edit, delete, reset the catalog) stays on the manager at
/// `/species/manage`, behind the app-bar action. Query, category and sort are
/// per-visit state, so they live here rather than in a provider.
class SpeciesPage extends ConsumerStatefulWidget {
  const SpeciesPage({super.key});

  @override
  ConsumerState<SpeciesPage> createState() => _SpeciesPageState();
}

class _SpeciesPageState extends ConsumerState<SpeciesPage> {
  /// Category, sort and filters for this visit. Held here, above the list
  /// and the split view, so opening a species keeps them.
  SpeciesBrowseState _browse = const SpeciesBrowseState();

  /// The species whose sitting is open in the details pane, if any.
  String? _sittingOpenFor;

  /// The species kept in view on its own after the window narrowed while
  /// it was being edited (Copilot review on PR #5532).
  String? _keptNarrow;

  /// The open species' page, under one key wherever it is laid out, so
  /// crossing the breakpoint moves its state (an unsaved edit included)
  /// rather than building it afresh.
  GlobalKey? _speciesKey;
  String? _speciesKeyFor;

  GlobalKey _keyFor(String id) {
    if (_speciesKeyFor != id) {
      _speciesKeyFor = id;
      _speciesKey = GlobalKey(debugLabel: 'species-$id');
    }
    return _speciesKey!;
  }

  /// The open species' page, in the pane or kept in view on its own.
  Widget _speciesPage(String id, {VoidCallback? onClose}) => SpeciesDetailPage(
    key: _keyFor(id),
    speciesId: id,
    embedded: true,
    onClose: onClose,
    onSittingOpenChanged: (open) {
      if (open) {
        _sittingOpenFor = id;
      } else if (_sittingOpenFor == id) {
        _sittingOpenFor = null;
      }
    },
    onDeleted: () {
      if (_keptNarrow == id) _keptNarrow = null;
      context.goInPlace(GoRouterState.of(context).uri.path);
    },
  );

  static const _coversPath = '/species/covers-from-folder';

  /// Asks for the folder first, so cancelling leaves the diver here.
  Future<void> _coversFromFolder() async {
    final folder = await pickSpeciesCoverFolder(context, ref);
    if (folder == null || !mounted) return;
    unawaited(context.push(_coversPath, extra: folder));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final entriesAsync = ref.watch(filteredSeenSpeciesProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.marineLife_speciesPage_title),
        actions: [
          // Search opens from here and closes when empty, as on every other
          // list.
          EntitySearchAction(
            subject: QuerySubject.species,
            active: ref.watch(seenSpeciesQueryProvider) != null,
          ),
          QueryFilterAction(
            provider: seenSpeciesQueryProvider,
            subject: QuerySubject.species,
            root: speciesQueryEntity,
          ),
          // Practice, the map and the manager, each with its name rather
          // than an icon alone (issue #5905).
          PopupMenuButton<String>(
            key: const ValueKey('species_more_menu'),
            onSelected: (path) =>
                path == _coversPath ? _coversFromFolder() : context.push(path),
            itemBuilder: (context) => logbookMenuEntries(
              [
                for (final (key, path, icon, label) in [
                  (
                    'species_practice',
                    '/species/practice',
                    Icons.quiz_outlined,
                    l10n.marineLife_speciesPage_practiceTooltip,
                  ),
                  (
                    'species_map',
                    '/species/map',
                    Icons.map_outlined,
                    l10n.speciesMap_openTooltip,
                  ),
                  (
                    'manage_catalog',
                    '/species/manage',
                    Icons.library_books_outlined,
                    l10n.marineLife_speciesPage_manageCatalogTooltip,
                  ),
                  // A folder is a desktop idea: phones offer no such dialog
                  // (issue #5694).
                  if (hasDesktopWindow())
                    (
                      'species_covers_from_folder',
                      _coversPath,
                      Icons.photo_library_outlined,
                      l10n.marineLife_coverFolder_title,
                    ),
                ])
                  PopupMenuItem(
                    key: ValueKey(key),
                    value: path,
                    child: ListTile(
                      leading: Icon(icon),
                      title: Text(label),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
              ],
              changing: const {
                '/species/practice',
                '/species/manage',
                _coversPath,
              },
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          // What the app tagged on its own, to confirm (issue #4727).
          const SpeciesReviewBanner(),
          // With no model, the offer to download one (issue #4773).
          const SpeciesDownloadPrompt(banner: true),
          EntitySearchHeader(
            subject: QuerySubject.species,
            root: speciesQueryEntity,
            query: ref.watch(seenSpeciesQueryProvider),
            onChanged: (q) =>
                ref.read(seenSpeciesQueryProvider.notifier).state = q,
            hintText: l10n.marineLife_speciesPage_searchHint,
          ),
          Expanded(child: _buildContent(entriesAsync)),
        ],
      ),
    );
  }

  /// The list's own states under its query's chips: loading, an error,
  /// nothing seen, a query that keeps nothing, or [list] of the species it
  /// keeps.
  Widget _states(
    AsyncValue<List<SeenSpecies>> entriesAsync,
    Widget Function(List<SeenSpecies> entries) list,
  ) => QueryChipsFrame(
    root: speciesQueryEntity,
    query: ref.watch(seenSpeciesQueryProvider),
    onChanged: (q) => ref.read(seenSpeciesQueryProvider.notifier).state = q,
    child: _stateOf(entriesAsync, list),
  );

  Widget _stateOf(
    AsyncValue<List<SeenSpecies>> entriesAsync,
    Widget Function(List<SeenSpecies> entries) list,
  ) {
    final l10n = context.l10n;
    // A write to sightings or species refreshes the list and keeps it on
    // screen; a diver switch reloads it and shows the spinner, never the
    // last diver's species.
    return entriesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => _ErrorState(
        message: l10n.marineLife_speciesPage_error(error.toString()),
        retryLabel: l10n.marineLife_speciesPage_retry,
        onRetry: () {
          // An id-set error shows here too: run the query again.
          ref.invalidate(entityQueryIdsProvider);
          ref.invalidate(seenSpeciesProvider);
        },
      ),
      data: (entries) {
        // A query that hid every sighted species is not "nothing seen yet".
        if (entries.isEmpty && ref.watch(seenSpeciesQueryProvider) != null) {
          return QueryNoMatchState(
            onClear: () =>
                ref.read(seenSpeciesQueryProvider.notifier).state = null,
          );
        }
        if (entries.isEmpty) {
          return _EmptyState(
            title: l10n.marineLife_speciesPage_emptyTitle,
            hint: l10n.marineLife_speciesPage_emptyHint,
          );
        }
        return list(entries);
      },
    );
  }

  Widget _buildContent(AsyncValue<List<SeenSpecies>> entriesAsync) {
    Widget list(
      List<SeenSpecies> entries, {
      required bool split,
      required ValueChanged<String> onOpen,
      String? selectedId,
    }) => SpeciesMasterPane(
      entries: entries,
      split: split,
      selectedId: selectedId,
      onOpen: onOpen,
      state: _browse,
      onState: (state) => setState(() => _browse = state),
    );
    if (!ResponsiveBreakpoints.isMasterDetail(context)) {
      // A species being edited in the pane when the window narrowed stays in
      // view on its own, with its unsaved edit, rather than giving way to
      // the list; back returns to the list, asking about the edit first.
      final selected = GoRouterState.of(
        context,
      ).uri.queryParameters['selected'];
      if (selected != null &&
          (selected == _sittingOpenFor || selected == _keptNarrow)) {
        _keptNarrow = selected;
        return _speciesPage(
          selected,
          onClose: () =>
              context.goInPlaceGuarded(GoRouterState.of(context).uri.path),
        );
      }
      _keptNarrow = null;
      return _states(
        entriesAsync,
        (entries) => list(
          entries,
          split: false,
          onOpen: (id) => context.push('/species/$id'),
        ),
      );
    }
    // A wide window: the list beside the species it opens, as Dives and
    // Sites are (issue #5531). The section opens on the life list summary;
    // it does not reopen the species last looked at. The split stays up
    // whatever the list is doing (loading a new search, finding nothing),
    // and the query's chips sit over the list alone, so the species open
    // beside it, and any unsaved edit there, stays.
    // Its addresses change in place: a Species pushed over Insights or the
    // dashboard keeps its way back (#3292).
    String here(BuildContext context) => GoRouterState.of(context).uri.path;
    return MasterDetailScaffold(
      sectionId: 'species',
      masterBuilder: (context, onItemSelected, selectedId) => _states(
        entriesAsync,
        (entries) => list(
          entries,
          split: true,
          selectedId: selectedId,
          onOpen: onItemSelected,
        ),
      ),
      detailBuilder: (context, id) => _speciesPage(id),
      summaryBuilder: (context) => LifeListSummaryPane(
        onOpen: (id) => context.goInPlace('${here(context)}?selected=$id'),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final String title;
  final String hint;

  const _EmptyState({required this.title, required this.hint});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.visibility_off_outlined,
                size: 48,
                color: theme.colorScheme.onSurface.withAlpha(77),
              ),
            ),
            const SizedBox(height: 12),
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              hint,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withAlpha(128),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  const _ErrorState({
    required this.message,
    required this.retryLabel,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.tonal(onPressed: onRetry, child: Text(retryLabel)),
          ],
        ),
      ),
    );
  }
}
