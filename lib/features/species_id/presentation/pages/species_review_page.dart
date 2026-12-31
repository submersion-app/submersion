import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/app/app_exit_guard.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/species_id/domain/entities/species_review.dart';
import 'package:submersion/features/species_id/domain/value_objects/species_review_edits.dart';
import 'package:submersion/features/species_id/presentation/providers/species_review_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_another.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_preview.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_row.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_answer_menu.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_dive_header.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_progress.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_strip.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/app_bar_text_action.dart';
import 'package:submersion/shared/widgets/forms/discard_dialog.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

/// Species to review (issue #4727): what the app tagged on its own and what
/// it only suggests, for one dive or the whole log. Every decision is held
/// here until Save, which writes them as one History entry; Cancel or
/// leaving with decisions asks first. No unlock is needed: the page is a
/// deliberate mode with its own Save, like bulk edit.
/// How wide the column of species cards grows on a wide window (issue
/// #5996): past this a card's photos, name and buttons drift apart.
const double kReviewMaxWidth = 720;

/// A photo of a review row: the row's key and the photo's media id.
typedef _Photo = (String rowKey, String mediaId);

class SpeciesReviewPage extends ConsumerStatefulWidget {
  const SpeciesReviewPage({super.key, required this.scope});

  final ReviewScope scope;

  @override
  ConsumerState<SpeciesReviewPage> createState() => _SpeciesReviewPageState();
}

class _SpeciesReviewPageState extends ConsumerState<SpeciesReviewPage> {
  static final _log = LoggerService.forClass(SpeciesReviewPage);

  /// Every decision held until Save, shared with the preview so looking
  /// at a photo never loses one (issue #5340).
  final _edits = ValueNotifier(SpeciesReviewEdits.none);
  var _saving = false;

  bool get _dirty => !_edits.value.isEmpty;

  // Kept here, since dispose cannot read a provider.
  late final AppExitGuard _exitGuard = ref.read(appExitGuardProvider);

  /// Back is asked about by the PopScope; a section switch or a quit, which
  /// no PopScope sees, asks here.
  late final AppExitBlocker _exitBlocker = AppExitBlocker(
    hasUnsavedWork: () => _dirty && !_saving,
    confirmLeaving: _confirmLeaving,
  );

  @override
  void initState() {
    super.initState();
    _edits.addListener(_changed);
    _exitGuard.hold(_exitBlocker);
  }

  @override
  void dispose() {
    _exitGuard.release(_exitBlocker);
    _edits.dispose();
    super.dispose();
  }

  Future<bool> _confirmLeaving() async {
    if (!mounted) return true;
    final leave = await showDiscardDialog(context);
    if (leave && mounted) _edits.value = SpeciesReviewEdits.none;
    return leave;
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // A reload can settle a row elsewhere or move a photo to another
    // species' row: decisions on what is no longer listed go, so Save and
    // the leave check follow what the page shows.
    ref.listen(speciesReviewProvider(widget.scope), (_, next) {
      final groups = next.value;
      if (groups == null) return;
      final pruned = _edits.value.prunedTo(groups);
      if (!identical(pruned, _edits.value)) _edits.value = pruned;
    });
    final groupsAsync = ref.watch(speciesReviewProvider(widget.scope));
    final groups = groupsAsync.value ?? const <ReviewGroup>[];
    final heading = widget.scope is DiveReviewScope && groups.isNotEmpty
        ? _heading(l10n, groups.first)
        : null;
    // One dive's review is that dive: its answers sit in the app bar and
    // its cards need no heading. The log heads each dive, with its own
    // menu, and the app bar answers every dive.
    final headed = widget.scope is LogReviewScope || groups.length > 1;
    final rows = [for (final group in groups) ..._rowsOf(group)];
    final done = rows.where(_edits.value.isRowSettled).length;

    return PopScope(
      canPop: !_dirty && !_saving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _saving) return;
        if (await showDiscardDialog(context) && context.mounted) {
          _edits.value = SpeciesReviewEdits.none;
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leadingWidth: _dirty ? 96 : null,
          leading: _dirty
              ? AppBarTextAction(
                  key: const ValueKey('species_review_cancel'),
                  label: l10n.common_action_cancel,
                  onPressed: _saving ? null : () => Navigator.maybePop(context),
                )
              : null,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.speciesReview_title),
              if (heading != null)
                Text(heading, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
          actions: [
            SpeciesReviewAnswerMenu(
              key: const ValueKey('species_review_answer_menu'),
              answers: _saving || groups.isEmpty
                  ? const []
                  : headed
                  ? _acrossDives(l10n, groups)
                  : _answers(l10n, groups.single),
            ),
            AppBarTextAction(
              key: const ValueKey('species_review_save'),
              label: l10n.common_action_save,
              busy: _saving,
              onPressed: _dirty && !_saving ? () => _save(groups) : null,
            ),
          ],
          bottom: rows.isEmpty
              ? null
              : SpeciesReviewProgress(
                  done: done,
                  total: rows.length,
                  height: SpeciesReviewProgress.heightFor(context),
                ),
        ),
        body: groupsAsync.isLoading && groupsAsync.value == null
            ? const Center(child: CircularProgressIndicator())
            // A failed read is not "nothing to review".
            : groupsAsync.hasError && groupsAsync.value == null
            ? Center(child: Text(l10n.common_error_tryAgain))
            : groups.isEmpty
            ? Center(child: Text(l10n.speciesReview_nothing))
            : LayoutBuilder(
                builder: (context, constraints) {
                  // A column a card can be read in at any width: on a wide
                  // window the cards keep to the middle.
                  final side = math.max(
                    Spacing.s12,
                    (constraints.maxWidth - kReviewMaxWidth) / 2,
                  );
                  return ListView(
                    padding: EdgeInsets.fromLTRB(
                      side,
                      Spacing.s8,
                      side,
                      Spacing.s24,
                    ),
                    children: [
                      for (final group in groups)
                        ..._group(context, group, headed: headed),
                    ],
                  );
                },
              ),
      ),
    );
  }

  /// [group]'s rows in the order its cards show: the app's tags by the
  /// names shown (the rules order them by their stored English names,
  /// issue #656), then its suggestions as listed.
  List<ReviewRow> _rowsOf(ReviewGroup group) => [
    ..._tagsOf(group),
    ...group.suggested,
  ];

  List<ReviewRow> _tagsOf(ReviewGroup group) => sortedByText(
    group.tagged,
    (row) => reviewRowName(context.l10n, row, packNamesNow(ref)),
  );

  List<Widget> _group(
    BuildContext context,
    ReviewGroup group, {
    required bool headed,
  }) {
    final tags = _tagsOf(group);
    final rows = [...tags, ...group.suggested];
    Widget card(ReviewRow row, {required bool tagged}) => Padding(
      padding: const EdgeInsets.only(bottom: Spacing.s8),
      // Nothing is answered while a save runs: the answers are cleared
      // once it is over, so one given meanwhile would be lost unwritten.
      // Neither a tap nor the keyboard reaches a card, and [_row] guards
      // its answers too; the list still scrolls.
      child: ExcludeFocus(
        excluding: _saving,
        child: IgnorePointer(
          ignoring: _saving,
          child: _row(group, row, tagged: tagged),
        ),
      ),
    );
    return [
      if (headed)
        SpeciesReviewDiveHeader(
          key: ValueKey('species_review_dive_${reviewGroupId(group)}'),
          title: _heading(context.l10n, group),
          done: rows.where(_edits.value.isRowSettled).length,
          total: rows.length,
          answers: _saving ? const [] : _answers(context.l10n, group),
        ),
      for (final row in tags) card(row, tagged: true),
      for (final row in group.suggested) card(row, tagged: false),
    ];
  }

  /// [group]'s answers at once, each held until Save like any decision:
  /// Yes to the app's tags, Yes or No to its suggestions (issues #5127 and
  /// #5762). No only dismisses; a photo already answered keeps its answer.
  /// Those with nothing left to answer are left out.
  List<ReviewAnswerAll> _answers(AppLocalizations l10n, ReviewGroup group) {
    final id = reviewGroupId(group);
    final tags = _open([group], tags: true);
    final suggestions = _open([group], tags: false);
    return [
      if (tags.isNotEmpty)
        ReviewAnswerAll(
          key: ValueKey('species_review_confirm_all_$id'),
          label: l10n.speciesReview_yesToTags,
          onSelected: () => _decide(tags, tags: true, keep: true, groupId: id),
        ),
      if (suggestions.isNotEmpty) ...[
        ReviewAnswerAll(
          key: ValueKey('species_review_add_all_$id'),
          label: l10n.speciesReview_yesToSuggestions,
          onSelected: () =>
              _decide(suggestions, tags: false, keep: true, groupId: id),
        ),
        ReviewAnswerAll(
          key: ValueKey('species_review_dismiss_all_$id'),
          label: l10n.speciesReview_noToSuggestions,
          onSelected: () =>
              _decide(suggestions, tags: false, keep: false, groupId: id),
        ),
      ],
    ];
  }

  /// The photos of [groups] not yet answered that the app tagged ([tags])
  /// or only suggests. Counted by photo, not by row: a species tagged on
  /// some photos and only suggested on others is one row, under the tags,
  /// and an answer to the tags must leave its suggested photos alone.
  Set<_Photo> _open(Iterable<ReviewGroup> groups, {required bool tags}) => {
    for (final group in groups)
      for (final row in [...group.tagged, ...group.suggested])
        for (final item in row.items)
          if (item.isTagged == tags &&
              _edits.value.decisionFor(row.key, item.media.id) == null)
            (row.key, item.media.id),
  };

  /// Says Yes ([keep]) or No to the [offered] photos, those the app tagged
  /// ([tags]) or only suggests, held until Save like any decision: on the
  /// group [groupId] names, or on every dive when null. A menu answers
  /// what it was opened over, so only those still listed there now, and
  /// still of that kind, are answered: a reload while it was open can take
  /// a row away, move a photo to another dive, or turn a suggestion into
  /// the app's tag, and answered anyway it would turn Save on with nothing
  /// to write, answer another dive through this one's menu, or remove a
  /// tag through No to suggestions. And nothing is answered while a save
  /// runs, which would clear it unwritten.
  void _decide(
    Set<_Photo> offered, {
    required bool tags,
    required bool keep,
    String? groupId,
  }) {
    if (_saving) return;
    final listed = ref.read(speciesReviewProvider(widget.scope)).value;
    var edits = _edits.value;
    for (final group in listed ?? const <ReviewGroup>[]) {
      if (groupId == null
          ? group.kind != ReviewGroupKind.dive
          : reviewGroupId(group) != groupId) {
        continue;
      }
      for (final row in [...group.tagged, ...group.suggested]) {
        final items = [
          for (final item in row.items)
            if (item.isTagged == tags &&
                offered.contains((row.key, item.media.id)))
              item,
        ];
        if (items.isEmpty) continue;
        edits = edits.decideRow(row.copyWith(items: items), keep: keep);
      }
    }
    _edits.value = edits;
  }

  /// One answer over every dive, in the app bar, where the app tagged or
  /// suggests species in more than one dive (issue #5762). Each dive keeps
  /// its own on its heading, and so do the photos outside any dive: "every
  /// dive" leaves them out.
  List<ReviewAnswerAll> _acrossDives(
    AppLocalizations l10n,
    List<ReviewGroup> groups,
  ) {
    final dives = [
      for (final group in groups)
        if (group.kind == ReviewGroupKind.dive) group,
    ];
    // Counted by what is still open, so a dive answered in full no longer
    // makes "every dive" of the one dive left.
    Set<_Photo> left({required bool tags}) {
      final open = [
        for (final dive in dives) _open([dive], tags: tags),
      ].where((photos) => photos.isNotEmpty).toList();
      return open.length < 2 ? const {} : {for (final p in open) ...p};
    }

    final tags = left(tags: true);
    final suggestions = left(tags: false);
    return [
      if (tags.isNotEmpty)
        ReviewAnswerAll(
          key: const ValueKey('species_review_confirm_all_dives'),
          label: l10n.speciesReview_yesToTagsAllDives,
          onSelected: () => _decide(tags, tags: true, keep: true),
        ),
      if (suggestions.isNotEmpty) ...[
        ReviewAnswerAll(
          key: const ValueKey('species_review_add_all_dives'),
          label: l10n.speciesReview_yesToSuggestionsAllDives,
          onSelected: () => _decide(suggestions, tags: false, keep: true),
        ),
        ReviewAnswerAll(
          key: const ValueKey('species_review_dismiss_all_dives'),
          label: l10n.speciesReview_noToSuggestionsAllDives,
          onSelected: () => _decide(suggestions, tags: false, keep: false),
        ),
      ],
    ];
  }

  Widget _row(ReviewGroup group, ReviewRow row, {required bool tagged}) =>
      SpeciesReviewRowTile(
        row: row,
        tagged: tagged,
        edits: _edits.value,
        onRow: (keep) {
          if (_saving) return;
          _edits.value = keep == null
              ? _edits.value.undoRow(row)
              : _edits.value.decideRow(row, keep: keep);
        },
        onAnother: () {
          if (!_saving) _nameRow(row);
        },
        // Looking closer keeps every decision: the preview holds the same
        // ones, so it is not opened while a save runs either.
        onOpen: (index) {
          if (_saving) return;
          openSpeciesReviewPreview(
            context,
            scope: widget.scope,
            groupId: reviewGroupId(group),
            rowKey: row.key,
            initialMediaId: reviewOrder(row)[index].media.id,
            where: _heading(context.l10n, group),
            edits: _edits,
          );
        },
      );

  /// The row's Another species (issue #5854): what the diver names is held
  /// for every photo of [row] not yet answered, until Save.
  Future<void> _nameRow(ReviewRow row) async {
    final named = await pickAnotherSpecies(
      context,
      ref,
      row: row,
      items: row.items,
    );
    if (named == null || !mounted || _saving) return;
    _edits.value = _edits.value.nameRow(row, named);
  }

  Future<void> _save(List<ReviewGroup> groups) async {
    setState(() => _saving = true);
    try {
      await ref.read(speciesReviewSaverProvider).save(_edits.value, groups);
      // The answers stay on their cards until the review has read what
      // was saved: the save holds the review's reload until it is over, so
      // cleared at once every answered card stood unanswered again until
      // the reload came (issue #5996).
      await _readAgain();
      if (mounted) _edits.value = SpeciesReviewEdits.none;
    } on Object catch (e, stack) {
      // The decisions stay, so Save can be tried again.
      _log.error('Species review save failed', error: e, stackTrace: stack);
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(context.l10n.speciesReview_saveFailed)),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// The review read again after a save. A read that fails is the page's
  /// to show; the save itself is done.
  Future<void> _readAgain() async {
    if (!mounted) return;
    final review = speciesReviewProvider(widget.scope);
    ref.invalidate(review);
    try {
      await ref.read(review.future);
    } on Object catch (e, stack) {
      _log.warning(
        'Species review not read again after a save',
        error: e,
        stackTrace: stack,
      );
    }
  }

  static String _heading(AppLocalizations l10n, ReviewGroup group) =>
      switch (group.kind) {
        ReviewGroupKind.sitePhotos => l10n.speciesReview_sitePhotos,
        ReviewGroupKind.otherPhotos => l10n.speciesReview_otherPhotos,
        ReviewGroupKind.dive => [
          if (group.diveNumber != null)
            l10n.speciesReview_diveNumber(group.diveNumber!),
          group.diveName ?? l10n.diveLog_listPage_unknownSite,
        ].join(', '),
      };
}
