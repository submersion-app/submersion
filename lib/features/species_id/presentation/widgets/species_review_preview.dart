import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/media/presentation/editing/photo_viewer_unlink.dart';
import 'package:submersion/features/media/presentation/pages/media_viewer_page.dart';
import 'package:submersion/features/species_id/domain/entities/species_review.dart';
import 'package:submersion/features/species_id/domain/value_objects/species_review_edits.dart';
import 'package:submersion/features/species_id/presentation/providers/species_review_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_another.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_photo.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_row.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_strip.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/app_bar_text_action.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

/// The largest a desktop preview dialog grows; a smaller window clamps it.
const Size kReviewPreviewDialogSize = Size(960, 720);

/// The most of the screen's width Open in viewer's label may take in the
/// bar; past it the action is an icon, leaving the title its room.
const double kReviewViewerActionShare = 0.4;

/// How long stepping to the next or previous photo takes.
const Duration kReviewPreviewStep = Duration(milliseconds: 200);

/// Opens the preview of one review row's photos at [initialMediaId]
/// (issue #5340): full screen on a phone, a large dialog on a desktop.
/// It reads and changes the page's held [edits], so nothing is lost by
/// opening it.
Future<void> openSpeciesReviewPreview(
  BuildContext context, {
  required ReviewScope scope,
  required String groupId,
  required String rowKey,
  required String initialMediaId,
  required String? where,
  required ValueNotifier<SpeciesReviewEdits> edits,
}) {
  final preview = SpeciesReviewPreview(
    scope: scope,
    groupId: groupId,
    rowKey: rowKey,
    initialMediaId: initialMediaId,
    where: where,
    edits: edits,
  );
  final view = MediaQuery.sizeOf(context);
  if (view.width < ResponsiveBreakpoints.desktop) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => preview),
    );
  }
  return showDialog<void>(
    context: context,
    // The page's own navigator, as on a phone: a route that replaces the
    // page takes the preview with it, rather than leaving it open over
    // another screen with the page's decisions gone.
    useRootNavigator: false,
    builder: (_) => Dialog(
      clipBehavior: Clip.antiAlias,
      // The dialog's own insets keep it inside a smaller window.
      child: SizedBox.fromSize(size: kReviewPreviewDialogSize, child: preview),
    ),
  );
}

/// One review row's photos, one at a time and large, each answered with
/// Yes or No on its own (issue #5340).
class SpeciesReviewPreview extends ConsumerStatefulWidget {
  const SpeciesReviewPreview({
    super.key,
    required this.scope,
    required this.groupId,
    required this.rowKey,
    required this.initialMediaId,
    required this.where,
    required this.edits,
  });

  final ReviewScope scope;

  /// The row's group, by [reviewGroupId].
  final String groupId;
  final String rowKey;
  final String initialMediaId;

  /// Where the photos are from, as the page heads their group.
  final String? where;
  final ValueNotifier<SpeciesReviewEdits> edits;

  @override
  ConsumerState<SpeciesReviewPreview> createState() =>
      _SpeciesReviewPreviewState();
}

class _SpeciesReviewPreviewState extends ConsumerState<SpeciesReviewPreview> {
  late String _mediaId = widget.initialMediaId;

  /// Where the shown photo was, so a reload that removes it lands next to it.
  int _index = 0;
  PageController? _pages;

  /// The photos the pages were built for: a reload that changes them
  /// rebuilds the pages at the right photo, never showing a neighbour first.
  String? _pageIds;

  /// The photo an arrow or chevron is moving to, until it gets there: a
  /// second press during the move steps on from it, not from the photo the
  /// move began on.
  int? _goingTo;
  var _closing = false;

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  ReviewRow? _rowIn(List<ReviewGroup> groups) {
    for (final group in groups) {
      if (reviewGroupId(group) != widget.groupId) continue;
      for (final row in [...group.tagged, ...group.suggested]) {
        if (row.key == widget.rowKey) return row;
      }
    }
    return null;
  }

  /// Closes this preview, and only it: the media viewer may be open on top.
  void _close() {
    if (_closing) return;
    _closing = true;
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (route == null || !route.isActive) return;
      if (route.isCurrent) {
        navigator.pop();
      } else {
        navigator.removeRoute(route);
      }
    });
  }

  /// Moves [delta] photos on from the one shown, or from the one a move
  /// under way is heading for.
  void _step(int delta, List<ReviewItem> items) {
    final pages = _pages;
    final to = (_goingTo ?? _index) + delta;
    if (pages == null || to < 0 || to >= items.length) return;
    _goingTo = to;
    pages
        .animateToPage(to, duration: kReviewPreviewStep, curve: Curves.easeOut)
        .whenComplete(() {
          if (_goingTo == to) _goingTo = null;
        });
  }

  @override
  Widget build(BuildContext context) {
    final review = ref.watch(speciesReviewProvider(widget.scope));
    final groups = review.value;
    final row = groups == null ? null : _rowIn(groups);
    if (row == null) {
      // Gone from the review, or a review that cannot be read: nothing to
      // show, so the diver is back on the page rather than left waiting.
      if (groups != null || review.hasError) _close();
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final items = reviewOrder(row);
    var index = items.indexWhere((i) => i.media.id == _mediaId);
    if (index < 0) {
      // The photo on screen went: the one now in its place, else the last.
      index = math.min(_index, items.length - 1);
      _mediaId = items[index].media.id;
    }
    _index = index;
    final ids = [for (final i in items) i.media.id].join('|');
    if (ids != _pageIds) {
      final old = _pages;
      _pages = PageController(initialPage: index);
      _pageIds = ids;
      _goingTo = null;
      if (old != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      }
    }
    final pages = _pages!;
    final l10n = context.l10n;
    final item = items[index];
    final name = reviewRowName(l10n, row, packNamesNow(ref));
    final source = item.isTagged
        ? l10n.speciesReview_previewTagged
        : l10n.speciesReview_previewSuggested;
    // The arrows follow the screen: in a right-to-left language the next
    // photo lies to the left.
    final forward = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _step(-forward, items),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _step(forward, items),
        // Escape goes back, as it does from a dialog: a full-screen route
        // does not take it on its own.
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.maybePop(context),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // One line each, so a long dive name never outgrows the
                // bar on a phone.
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(
                  [?widget.where, source].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
            actions: [
              _viewerAction(
                context,
                l10n.speciesReview_openInViewer,
                () => _openViewer(items, item),
              ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: PageView.builder(
                  key: ValueKey(ids),
                  controller: pages,
                  itemCount: items.length,
                  onPageChanged: (i) => setState(() {
                    _mediaId = items[i].media.id;
                    _index = i;
                  }),
                  itemBuilder: (_, i) => Padding(
                    padding: const EdgeInsets.all(Spacing.s8),
                    child: SpeciesReviewPhoto(item: items[i]),
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Spacing.s8,
                    vertical: Spacing.s4,
                  ),
                  child: _bar(row, items, index),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The photo's answer over the way to the next and previous photos: on
  /// two lines, so neither crowds the other on a phone or in a long
  /// language.
  Widget _bar(ReviewRow row, List<ReviewItem> items, int index) {
    final l10n = context.l10n;
    final item = items[index];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ValueListenableBuilder(
          valueListenable: widget.edits,
          builder: (context, edits, _) => _answer(edits, row, item),
        ),
        Row(
          children: [
            IconButton(
              key: const ValueKey('species_review_preview_previous'),
              tooltip: l10n.speciesReview_previous,
              icon: const Icon(Icons.chevron_left),
              onPressed: index > 0 ? () => _step(-1, items) : null,
            ),
            Expanded(
              child: Text(
                l10n.speciesReview_position(index + 1, items.length),
                key: const ValueKey('species_review_preview_position'),
                textAlign: TextAlign.center,
              ),
            ),
            IconButton(
              key: const ValueKey('species_review_preview_next'),
              tooltip: l10n.speciesReview_next,
              icon: const Icon(Icons.chevron_right),
              onPressed: index < items.length - 1
                  ? () => _step(1, items)
                  : null,
            ),
          ],
        ),
      ],
    );
  }

  /// Yes, No and Another species for the photo, or its answer and Undo
  /// once it has one.
  Widget _answer(SpeciesReviewEdits edits, ReviewRow row, ReviewItem item) {
    final l10n = context.l10n;
    final decision = edits.decisionFor(row.key, item.media.id);
    if (decision != null) {
      final named = edits.namedFor(row.key, item.media.id);
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              named != null
                  ? l10n.speciesReview_resultNamedAs(
                      namedSpeciesName(l10n, named, packNamesNow(ref)),
                    )
                  : decision.keeps
                  ? l10n.speciesReview_resultTagged
                  : l10n.speciesReview_resultNotTagged,
              key: const ValueKey('species_review_preview_answer'),
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ),
          TextButton(
            key: const ValueKey('species_review_preview_undo'),
            onPressed: () => widget.edits.value = edits.undoItem(row, item),
            child: Text(l10n.speciesReview_undo),
          ),
        ],
      );
    }
    final name = reviewRowName(l10n, row, packNamesNow(ref));
    return Row(
      children: [
        Expanded(
          child: FilledButton.tonal(
            key: const ValueKey('species_review_preview_yes'),
            onPressed: () =>
                widget.edits.value = edits.decideItem(row, item, keep: true),
            child: Text(l10n.speciesReview_yes),
          ),
        ),
        const SizedBox(width: Spacing.s8),
        Expanded(
          child: Tooltip(
            message: l10n.speciesReview_notSpecies(name),
            child: OutlinedButton(
              key: const ValueKey('species_review_preview_no'),
              onPressed: () =>
                  widget.edits.value = edits.decideItem(row, item, keep: false),
              child: Text(l10n.speciesReview_no),
            ),
          ),
        ),
        const SizedBox(width: Spacing.s8),
        Expanded(
          child: Tooltip(
            message: l10n.speciesReview_anotherTooltip(name),
            child: OutlinedButton(
              key: const ValueKey('species_review_preview_another'),
              onPressed: () => _nameItem(row, item),
              // A long translation wraps rather than squeezing Yes and No.
              child: Text(
                l10n.speciesReview_another,
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The photo's Another species (issue #5854): what the diver names is
  /// held for it until the page's Save.
  Future<void> _nameItem(ReviewRow row, ReviewItem item) async {
    final named = await pickAnotherSpecies(
      context,
      ref,
      row: row,
      items: [item],
    );
    if (named == null || !mounted) return;
    widget.edits.value = widget.edits.value.nameItem(row, item, named);
  }

  /// Open in viewer: its label while it fits in [kReviewViewerActionShare]
  /// of the screen, else an icon that reads the label as its tooltip. A
  /// long translation ("Ouvrir dans la visionneuse") overflowed the bar of
  /// a small phone (issue #5854).
  Widget _viewerAction(
    BuildContext context,
    String label,
    VoidCallback onPressed,
  ) {
    const key = ValueKey('species_review_preview_open_viewer');
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: Theme.of(context).textTheme.labelLarge,
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final fits =
        painter.width + 2 * Spacing.s12 <=
        MediaQuery.sizeOf(context).width * kReviewViewerActionShare;
    painter.dispose();
    if (fits) {
      return AppBarTextAction(key: key, label: label, onPressed: onPressed);
    }
    return IconButton(
      key: key,
      tooltip: label,
      icon: const Icon(Icons.open_in_new),
      onPressed: onPressed,
    );
  }

  /// The species' photos in the media viewer, at the one shown. The held
  /// decisions stay: a change the viewer makes reloads the review, and the
  /// page drops the decisions it makes stale. Go to dive is hidden, since
  /// it could close the review past its Save or Discard check.
  Future<void> _openViewer(List<ReviewItem> items, ReviewItem item) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => MediaViewerPage(
            mediaList: [for (final i in items) i.media],
            initialMediaId: item.media.id,
            unlinkScope: ViewerUnlinkScope.dive,
          ),
        ),
      );
}
