import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_type_label_resolver.dart';
import 'package:submersion/features/dive_log/presentation/navigation/open_dive_list.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_item.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_dives_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_dives/site_profile_overlay.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Rows the collapsed list shows.
const int kSiteDivesCollapsedRows = 5;

/// Rows each Show all or Show more adds.
const int kSiteDivesPageRows = 50;

/// The dives at a site, on the site page's "Dives at this Site" card
/// (issue #5365): the profile overlay, the newest dives as the Dives list's
/// detailed cards, and a footer to see more or open them in Dives.
///
/// Built by the page only when the site has dives. Every visit opens
/// collapsed. The rows are always the detailed card, whatever the Dives
/// list's view mode, because the mini profile is why the list is here.
/// Hovering a row highlights its dive on the chart, whose label names it;
/// the rows keep the Dives list's leading stripe for the dive open in a
/// pane, so they carry no mark of their own for this.
class SiteDivesSection extends ConsumerStatefulWidget {
  const SiteDivesSection({
    super.key,
    required this.siteId,
    required this.totalCount,
  });

  final String siteId;

  /// How many dives the logbook holds at the site.
  final int totalCount;

  @override
  ConsumerState<SiteDivesSection> createState() => _SiteDivesSectionState();
}

class _SiteDivesSectionState extends ConsumerState<SiteDivesSection> {
  String? _highlighted;
  int _shown = kSiteDivesCollapsedRows;

  /// The last list read, kept while a longer one loads so the rows and the
  /// chart do not blank on Show more.
  List<DiveSummary>? _lastSummaries;

  bool get _expanded => _shown > kSiteDivesCollapsedRows;

  /// The dives the chart may draw, so a hover over a planned, excluded or
  /// draft dive's row leaves the chart and the list agreeing. A candidate
  /// without samples is checked against the profile cache at hover time.
  Set<String> _candidateIds = const {};

  void _highlight(String id) {
    if (_highlighted != id) setState(() => _highlighted = id);
  }

  void _hover(String id) {
    if (!_candidateIds.contains(id)) return;
    final line = ref.read(batchProfileCacheProvider)[id];
    if (line == null || line.isEmpty) return;
    _highlight(id);
  }

  void _openDive(String id) => context.push('/dives/$id');

  @override
  Widget build(BuildContext context) {
    final limit = math.max(kSiteOverlayMaxDives, _shown);
    final summariesAsync = ref.watch(
      siteDiveSummariesProvider((siteId: widget.siteId, limit: limit)),
    );
    final summaries = summariesAsync.value ?? _lastSummaries;
    if (summaries == null) {
      // A read that failed with nothing to show still leaves the way
      // through to Dives; a spinner there would never resolve.
      if (summariesAsync.hasError) return _footer(context, showPaging: false);
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: Spacing.s16),
        child: LinearProgressIndicator(),
      );
    }
    _lastSummaries = summaries;

    final candidates = overlayCandidates(summaries);
    _candidateIds = {for (final s in candidates) s.id};
    final eligibleCount =
        ref.watch(siteDiveStatisticsProvider(widget.siteId)).value?.diveCount ??
        candidates.length;
    final rows = summaries.take(_shown).toList(growable: false);

    final l10n = context.l10n;
    final labelResolver = watchDiveTypeLabelResolver(ref, l10n);
    final shortLabelResolver = watchDiveTypeShortLabelResolver(ref, l10n);
    final visibility = watchDiveTypeListVisibilityPredicate(ref);
    final typeOrder = watchDiveTypeIdOrder(ref);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (candidates.isNotEmpty) ...[
          const SizedBox(height: Spacing.s12),
          SiteProfileOverlay(
            candidates: candidates,
            eligibleCount: eligibleCount,
            highlightedDiveId: _highlighted,
            onHighlight: _highlight,
            onOpen: _openDive,
          ),
        ],
        const SizedBox(height: Spacing.s8),
        for (final (index, summary) in rows.indexed)
          MouseRegion(
            onEnter: (_) => _hover(summary.id),
            child: DiveListItem(
              summary: summary,
              diveNumber: summary.diveNumber ?? index + 1,
              viewMode: ListViewMode.detailed,
              margin: const EdgeInsets.symmetric(vertical: Spacing.s4),
              diveTypeLabelResolver: labelResolver,
              diveTypeShortLabelResolver: shortLabelResolver,
              diveTypeListVisibilityPredicate: visibility,
              diveTypeIdOrder: typeOrder,
              onTap: () => _openDive(summary.id),
            ),
          ),
        _footer(context, showPaging: true),
      ],
    );
  }

  /// See more, see less, and Open in Dives. [showPaging] false leaves only
  /// Open in Dives, for when no rows could be read.
  Widget _footer(BuildContext context, {required bool showPaging}) {
    final l10n = context.l10n;
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: Spacing.s8,
      children: [
        if (showPaging &&
            !_expanded &&
            widget.totalCount > kSiteDivesCollapsedRows)
          TextButton(
            key: const ValueKey('siteShowAllDivesButton'),
            onPressed: () => setState(() => _shown = kSiteDivesPageRows),
            child: Text(l10n.diveSites_detail_dives_showAll(widget.totalCount)),
          ),
        if (showPaging && _expanded && _shown < widget.totalCount)
          TextButton(
            onPressed: () => setState(() => _shown += kSiteDivesPageRows),
            child: Text(l10n.diveSites_detail_dives_showMore),
          ),
        if (showPaging && _expanded)
          TextButton(
            onPressed: () => setState(() => _shown = kSiteDivesCollapsedRows),
            child: Text(l10n.diveSites_detail_dives_showLess),
          ),
        TextButton.icon(
          key: const ValueKey('siteOpenInDivesButton'),
          onPressed: () => openDiveList(
            context,
            ref,
            DiveFilterState(siteId: widget.siteId),
          ),
          icon: const Icon(Icons.list_alt),
          label: Text(l10n.diveSites_detail_dives_openInDives),
        ),
      ],
    );
  }
}
