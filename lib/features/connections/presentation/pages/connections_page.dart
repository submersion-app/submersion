import 'package:flutter/material.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/features/connections/presentation/connection_labels.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/connections/data/repositories/connections_repository.dart';
import 'package:submersion/features/connections/domain/entities/connection_graph.dart';
import 'package:submersion/features/connections/domain/entities/connection_kind.dart';
import 'package:submersion/features/connections/domain/entities/graph_selection.dart';
import 'package:submersion/features/connections/domain/entities/node_ref.dart';
import 'package:submersion/features/connections/domain/insights/graph_insights.dart';
import 'package:submersion/features/connections/domain/insights/label_propagation.dart';
import 'package:submersion/features/connections/domain/views/highlight_mode.dart';
import 'package:submersion/features/connections/domain/views/connections_view_state.dart';
import 'package:submersion/features/connections/presentation/canvas/connection_kind_colors.dart';
import 'package:submersion/features/connections/presentation/connections_links.dart';
import 'package:submersion/features/connections/presentation/pages/connections_graph_stack.dart';
import 'package:submersion/features/connections/presentation/pages/connections_table_area.dart';
import 'package:submersion/features/connections/presentation/views/view_mode_button.dart';
import 'package:submersion/features/connections/presentation/providers/connections_display_provider.dart';
import 'package:submersion/features/connections/domain/views/connections_display.dart';
import 'package:submersion/features/connections/presentation/panel/connections_panel.dart';
import 'package:submersion/features/connections/presentation/panel/view_tab.dart';
import 'package:submersion/features/connections/presentation/providers/connections_filter_provider.dart';
import 'package:submersion/features/connections/presentation/providers/connections_layout_controller.dart';
import 'package:submersion/features/connections/presentation/providers/connections_providers.dart';
import 'package:submersion/features/connections/presentation/providers/connections_selection_provider.dart';
import 'package:submersion/features/connections/presentation/providers/connections_timeline_provider.dart';
import 'package:submersion/features/connections/presentation/providers/connections_view_provider.dart';
import 'package:submersion/features/connections/presentation/providers/saved_connection_maps_provider.dart';
import 'package:submersion/features/connections/presentation/share/connections_share_action.dart';
import 'package:submersion/features/connections/presentation/share/connections_share_caption.dart';
import 'package:submersion/features/connections/presentation/share/connections_share_renderer.dart';
import 'package:submersion/features/connections/presentation/widgets/connections_caption_text.dart';
import 'package:submersion/features/connections/presentation/widgets/connections_empty_state.dart';
import 'package:submersion/features/connections/presentation/widgets/connections_legend.dart';
import 'package:submersion/features/connections/presentation/widgets/hidden_nodes_chip.dart';
import 'package:submersion/features/connections/presentation/widgets/insight_strip.dart';
import 'package:submersion/features/connections/presentation/widgets/timeline_control.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/features/connections/domain/layout/connections_layout.dart';

class ConnectionsPage extends ConsumerStatefulWidget {
  const ConnectionsPage({super.key, this.args = const ConnectionsRouteArgs()});

  final ConnectionsRouteArgs args;

  static const compactBudget = 80;
  static const wideBudget = 160;
  static const maxBudget = 400;
  static const double panelWidth = 340;

  @override
  ConsumerState<ConnectionsPage> createState() => _ConnectionsPageState();
}

class _ConnectionsPageState extends ConsumerState<ConnectionsPage>
    with SingleTickerProviderStateMixin {
  late final ConnectionsLayoutController _layout = ConnectionsLayoutController(
    vsync: this,
  );
  final DraggableScrollableController _sheet = DraggableScrollableController();
  int? _budgetOverride;
  ConnectionGraph? _laidOut;
  NodeRef? _laidOutFocus;
  bool _focusWarned = false;

  /// False until the first graph is laid out; that one never animates.
  bool _hadGraph = false;

  /// The canvas caption's height, as it last reported it; 0 before then.
  double _captionHeight = 0;

  /// The last graph shown, held while a different budget loads (a new family
  /// key has no previous value of its own), so the canvas never unmounts.
  ConnectionGraph? _lastGraph;

  /// The last graph localized, keyed by source graph and localizations, so
  /// a rebuild hands the layout the same instance (it relays out on a new
  /// one).
  ConnectionGraph? _localizedFrom;
  AppLocalizations? _localizedIn;
  ConnectionGraph? _localized;

  ConnectionGraph _localize(ConnectionGraph source, AppLocalizations l10n) {
    if (identical(source, _localizedFrom) && identical(l10n, _localizedIn)) {
      return _localized!;
    }
    _localizedFrom = source;
    _localizedIn = l10n;
    return _localized = localizeGraph(source, l10n);
  }

  /// Groups and insights for the last graph and focus, so a rebuild reuses
  /// them (label propagation runs once per laid-out graph).
  ConnectionGraph? _storyFrom;
  NodeRef? _storyFocus;
  GraphGroups _groups = GraphGroups.empty;
  List<InsightTile> _insights = const [];

  void _story(ConnectionGraph graph, NodeRef? focus) {
    if (identical(graph, _storyFrom) && focus == _storyFocus) return;
    _storyFrom = graph;
    _storyFocus = focus;
    _groups = LabelPropagation.communities(graph);
    _insights = GraphInsights.of(graph, focus: focus, groups: _groups);
  }

  /// The phone sheet's height as a fraction of the body; the canvas fits
  /// the graph into the space above it. It opens tall enough to show the
  /// mode, its hint and the first map cards ([_openingFor]); a diver who
  /// wants more map drags it down to [_sheetLow].
  double _sheetExtent = _sheetInitial;
  static const double _sheetInitial = 0.38;
  static const double _sheetLow = 0.22;
  static const double _sheetHalf = 0.5;

  /// How far into the sheet the first row of map cards ends, at text scale
  /// 1: handle, tabs, heading, mode switch, its hint and one card row.
  static const double _sheetToFirstCards = 300;

  /// The opening size, fixed on the first phone layout: [_sheetInitial] on
  /// a typical phone, taller on a short one so the first map cards still
  /// show without a drag, never past [_sheetHalf].
  double? _sheetOpening;

  /// The first row of map cards and the sheet's body, measured once after the
  /// first phone layout: [_sheetToFirstCards] is only a guess, and a longer
  /// translated hint or a larger text size pushes the cards further down.
  final List<GlobalKey> _firstMapsKeys = [GlobalKey(), GlobalKey()];
  final GlobalKey _sheetBodyKey = GlobalKey();
  bool _sheetFitScheduled = false;

  /// Fits the sheet, once, to just show the first row of maps: never below
  /// [_sheetInitial] or past [_sheetHalf]. The measure replaces the opening
  /// estimate either way, since a large text size can make the estimate
  /// overshoot. When the cards are not showing yet (the page opened in
  /// Around mode or on another tab), a later build tries again. Only a sheet
  /// still where it opened is fitted: a diver who has moved it keeps the
  /// size they chose.
  void _fitSheetToFirstMaps(double bodyHeight) {
    if (!mounted || !_sheet.isAttached || bodyHeight <= 0) return;
    final opening = _sheetOpening ?? _sheetInitial;
    if ((_sheet.size - opening).abs() >= 0.005) return;
    void retryLater() => _sheetFitScheduled = false;

    final body = _sheetBodyKey.currentContext?.findRenderObject();
    if (body is! RenderBox || !body.hasSize) return retryLater();
    // Cards in a row keep their own heights, so the row ends at the lowest.
    double? cardBottom;
    for (final key in _firstMapsKeys) {
      final card = key.currentContext?.findRenderObject();
      if (card is! RenderBox || !card.hasSize) continue;
      final bottom = card.localToGlobal(Offset(0, card.size.height)).dy;
      if (cardBottom == null || bottom > cardBottom) cardBottom = bottom;
    }
    if (cardBottom == null) return retryLater();
    final needed = cardBottom - body.localToGlobal(Offset.zero).dy + Spacing.s8;
    final fit = (needed / bodyHeight)
        .clamp(_sheetInitial, _sheetHalf)
        .toDouble();
    if ((fit - opening).abs() < 0.005) return;
    setState(() => _sheetOpening = fit);
    _sheet.jumpTo(fit);
  }

  /// The sheet's snap sizes, built once per opening size. The sheet compares
  /// the list by identity and snaps again whenever it changes, which cancels
  /// a drag in progress; the page rebuilds on every frame of a drag, so each
  /// build must hand it the same list.
  List<double> _snapSizes = const [];
  double? _snapSizesFor;

  List<double> _snapSizesAt(double opening) {
    if (opening != _snapSizesFor) {
      _snapSizesFor = opening;
      _snapSizes = List.unmodifiable([
        _sheetLow,
        if (opening < _sheetHalf) opening,
        _sheetHalf,
      ]);
    }
    return _snapSizes;
  }

  static double _openingFor(double bodyHeight, TextScaler scaler) =>
      (scaler.scale(_sheetToFirstCards) / bodyHeight)
          .clamp(_sheetInitial, _sheetHalf)
          .toDouble();

  /// True until a deep link has been written to the view. Riverpod forbids
  /// provider writes inside initState, so the write waits for the first
  /// frame, and the first graph watch waits with it (no wasted load).
  late bool _deepLinkPending = !widget.args.isEmpty;

  @override
  void initState() {
    super.initState();
    _sheet.addListener(_onSheetMoved);
    if (!_deepLinkPending) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _applyDeepLink();
      if (mounted) setState(() => _deepLinkPending = false);
    });
  }

  void _applyDeepLink() {
    if (!mounted) return;
    ref.read(connectionsViewProvider.notifier).update(widget.args.apply);
    final focus = NodeRef.parse(widget.args.focus);
    if (focus != null) {
      ref.read(connectionsSelectionProvider.notifier).state = NodeSelection(
        focus,
      );
    }
  }

  void _warnFocusMissing() {
    if (!mounted) return;
    // The reset always runs: a centre can vanish more than once in one page
    // lifetime (a deep link, then an entity deleted while the page is open).
    ref
        .read(connectionsViewProvider.notifier)
        .update((s) => s.copyWith(clearFocus: true));
    ref.read(connectionsSelectionProvider.notifier).state = null;
    if (_focusWarned) return;
    _focusWarned = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.connections_focusMissing)),
      );
    });
  }

  void _onSheetMoved() {
    if (!mounted || !_sheet.isAttached) return;
    final size = _sheet.size;
    if ((size - _sheetExtent).abs() > 0.001) {
      setState(() => _sheetExtent = size);
    }
  }

  @override
  void dispose() {
    _sheet.removeListener(_onSheetMoved);
    _layout.dispose();
    _sheet.dispose();
    super.dispose();
  }

  ConnectionsLayout? _laidOutLayout;
  double? _laidOutSpacing;

  /// The canvas graph for the last source, keyed like [_localize], so the
  /// layout sees the same instance on a rebuild.
  ConnectionGraph? _canvasFrom;
  bool _canvasHide = false;
  NodeRef? _canvasKeep;
  ConnectionGraph? _canvasGraph;

  ConnectionGraph _canvasGraphFor(
    ConnectionGraph graph, {
    required bool hide,
    NodeRef? keep,
  }) {
    if (identical(graph, _canvasFrom) &&
        hide == _canvasHide &&
        keep == _canvasKeep) {
      return _canvasGraph!;
    }
    _canvasFrom = graph;
    _canvasHide = hide;
    _canvasKeep = keep;
    return _canvasGraph = hide ? graph.withoutUnconnected(keep: keep) : graph;
  }

  void _syncLayout(
    ConnectionGraph graph,
    NodeRef? focus, {
    required ConnectionsLayout layout,
    required double spacing,
    required bool animate,
    GraphGroups? groups,
  }) {
    if (identical(_laidOut, graph) &&
        _laidOutFocus == focus &&
        _laidOutLayout == layout &&
        _laidOutSpacing == spacing) {
      return;
    }
    _laidOut = graph;
    _laidOutFocus = focus;
    _laidOutLayout = layout;
    _laidOutSpacing = spacing;
    _layout.setGraph(
      graph,
      layout: layout,
      focus: focus,
      spacing: spacing,
      animate: animate,
      groups: groups,
    );
    _hadGraph = true;
  }

  /// Raises the node budget to [ConnectionsPage.maxBudget]. Only a graph
  /// larger than the ceiling asks first, because only then can the layout
  /// get slow.
  Future<void> _showAll(int total) async {
    if (total > ConnectionsPage.maxBudget &&
        !await confirmShowAll(context, total)) {
      return;
    }
    if (mounted) {
      setState(() => _budgetOverride = ConnectionsPage.maxBudget);
    }
  }

  /// Shares the map in view as an image: the layout as it stands, in the
  /// current highlight mode, captioned with the map's name and range.
  Future<void> _share(
    ConnectionGraph graph,
    ConnectionGraph drawn,
    ConnectionsViewState view,
    ConnectionsDisplay display,
    BuildContext button,
  ) {
    final caption = ConnectionsShareCaption.of(
      l10n: context.l10n,
      units: UnitFormatter(ref.read(settingsProvider)),
      view: view,
      graph: graph,
      filter: ref.read(connectionsFilterProvider),
      span: switch (ref.read(connectionsDateSpanProvider).value) {
        null => null,
        final s => (first: s.start.year, last: s.end.year),
      },
      savedMapNames: {
        for (final m in ref.read(savedConnectionMapsProvider).value ?? const [])
          m.id: m.name,
      },
    );
    // The image is the map at rest, never nodes caught mid-move.
    final frame = _layout.settleNow();
    final groups = _groups;
    final fontFamily = Theme.of(context).textTheme.bodyMedium?.fontFamily;
    final direction = Directionality.of(context);
    final l10n = context.l10n;
    final names = kindNames(l10n);
    return shareConnectionsImage(
      context,
      anchorContext: button,
      // The image draws what the canvas draws, so node sizes match it.
      render: () => ConnectionsShareRenderer.renderWithAssets(
        graph: drawn,
        frame: frame,
        highlight: view.highlight,
        groups: groups,
        caption: caption,
        fontFamily: fontFamily,
        direction: direction,
        labels: display.labels,
        nodeSize: display.nodeSize,
        edges: display.edges,
        kindNames: names,
      ),
    );
  }

  /// Clears a selection the newly loaded graph no longer contains, so a
  /// view change never leaves the canvas dimmed around a missing node or the
  /// Details tab describing an entity that is not on the map.
  void _dropStaleSelection(ConnectionGraph graph) {
    final selection = ref.read(connectionsSelectionProvider);
    final present = switch (selection) {
      null => true,
      NodeSelection(:final ref) => graph.nodeFor(ref) != null,
      EdgeSelection(:final a, :final b) => graph.edges.any(
        (e) => e.touches(a) && e.touches(b),
      ),
    };
    if (!present) ref.read(connectionsSelectionProvider.notifier).state = null;
  }

  void _onSelection(GraphSelection? previous, GraphSelection? next) {
    if (next == null || previous != null || !_sheet.isAttached) return;
    if (_sheet.size < 0.5) {
      _sheet.animateTo(
        0.5,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (_deepLinkPending) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.connections_title)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final wide =
        MediaQuery.sizeOf(context).width >= ResponsiveBreakpoints.masterDetail;
    final budget =
        _budgetOverride ??
        (wide ? ConnectionsPage.wideBudget : ConnectionsPage.compactBudget);
    final graphAsync = ref.watch(connectionGraphProvider(budget));
    final view = ref.watch(connectionsViewProvider);
    final selection = ref.watch(connectionsSelectionProvider);
    final hasActiveFilter = ref
        .watch(connectionsFilterProvider)
        .hasActiveFilters;
    final colors = ConnectionKindColors.of(context);
    final focus = view.mode == ConnectionsMode.around ? view.focus : null;
    // Whether Appearance is open is the panel's business; leaving it out
    // keeps a tap on that row from rebuilding the page and the canvas.
    final display = ref.watch(
      connectionsDisplayProvider.select(
        (d) => d.copyWith(appearanceOpen: false),
      ),
    );
    final layoutChoice = display.layoutFor(
      around: view.mode == ConnectionsMode.around,
    );
    // Select, so a play sweep moving the range does not rebuild the page.
    final timelineInset =
        ref.watch(connectionsTimelineRangeProvider.select((r) => r != null))
        ? ConnectionsTimelineBar.reserveOf(context)
        : 0.0;

    // The listener below misses an initial load, so each build reports it.
    ref
        .read(connectionsTimelineProvider.notifier)
        .syncLoading(graphAsync.isLoading);
    ref.listen(connectionGraphProvider(budget), (_, next) {
      if (next.hasError && next.error is FocusNotFoundException) {
        _warnFocusMissing();
      }
      if (!next.isLoading && next.hasValue) _dropStaleSelection(next.value!);
      // The timeline writes its next range only once the last has loaded.
      final timeline = ref.read(connectionsTimelineProvider.notifier);
      if (next.isLoading) {
        timeline.loadStarted();
      } else {
        timeline.loadSettled(failed: next.hasError);
      }
    });
    ref.listen<GraphSelection?>(connectionsSelectionProvider, _onSelection);
    // The timeline lives as long as the page, not only while its bar shows:
    // an empty range swaps the canvas out, and play must carry on past it.
    ref.listen<TimelineState>(connectionsTimelineProvider, (_, _) {});
    // A saved map edited or deleted elsewhere (sync, another device) must
    // not leave its card selected over a stale drawing.
    ref.listen(savedConnectionMapsProvider, (_, next) {
      final maps = next.value;
      if (maps == null) return;
      ref
          .read(connectionsViewProvider.notifier)
          .update((s) => s.withSavedMaps({for (final m in maps) m.id: m.spec}));
    });

    // A reload keeps the previous value; a new budget key has none, so the
    // page holds the last graph itself while any load is running.
    final held = graphAsync.value ?? (graphAsync.isLoading ? _lastGraph : null);
    if (graphAsync.hasValue) _lastGraph = graphAsync.value;
    // Built-in species and dive types read in the diver's language.
    final graph = held == null ? ConnectionGraph.empty : _localize(held, l10n);
    // Who dives where loads only sites dived with a buddy, so with none of
    // them, shown or hidden by the budget, it has nothing to say and shows
    // the empty state. Sites without a line are there because the budget
    // cut their buddies; they stay.
    final shared = view.mapSharedWith.keys.toSet();
    final nothingShared =
        shared.isNotEmpty &&
        graph.edges.isEmpty &&
        !graph.nodes.any((n) => shared.contains(n.ref.kind)) &&
        !shared.any((k) => (graph.hiddenByKind[k] ?? 0) > 0);
    final showCanvas =
        held != null &&
        !view.isAroundWithoutFocus &&
        !graph.isEmpty &&
        !nothingShared;
    final animate = _hadGraph && !MediaQuery.disableAnimationsOf(context);
    final canvasGraph = _canvasGraphFor(
      graph,
      hide: display.hideUnconnected,
      keep: focus,
    );
    if (showCanvas) {
      // Groups first: the clusters layout reuses them. Hiding unconnected
      // nodes never changes them, since a node with no edge is in no group.
      _story(graph, focus);
      if (display.view == ConnectionsViewKind.graph) {
        _syncLayout(
          canvasGraph,
          focus,
          layout: layoutChoice,
          spacing: display.spacing,
          animate: animate,
          groups: _groups,
        );
      }
    }
    final VoidCallback? showAll = budget >= ConnectionsPage.maxBudget
        ? null
        : () => _showAll(graph.nodes.length + graph.hiddenNodeCount);
    final reloadFailed =
        held != null &&
        graphAsync.hasError &&
        graphAsync.error is! FocusNotFoundException;

    Widget canvasArea(double bottomInset) {
      // The strip sits 8 px down and grows with the reader's text size;
      // overlays start below it, or at the top when it has nothing to say.
      // The caption sits 8 px down; the strip and overlays start below it.
      final captionInset = _captionHeight == 0 ? 0.0 : _captionHeight + 8;
      final stripHeight =
          captionInset +
          (_insights.isEmpty ? 0.0 : InsightStrip.heightOf(context) + 8);
      final belowStrip = stripHeight + (_insights.isEmpty ? 12 : 8);
      // Shown over the canvas, the tables and an empty played range alike.
      final timelineBar = Positioned(
        left: 12,
        right: 12,
        bottom: bottomInset + 12,
        child: const ConnectionsTimelineBar(),
      );
      if (held == null && graphAsync.hasError) {
        return graphAsync.error is FocusNotFoundException
            ? const Center(child: CircularProgressIndicator())
            : Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l10n.connections_error_load),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: () =>
                          ref.invalidate(connectionGraphProvider(budget)),
                      child: Text(l10n.common_action_retry),
                    ),
                  ],
                ),
              );
      }
      if (held == null) {
        return const Center(child: CircularProgressIndicator());
      }
      if (!showCanvas) {
        // Around mode with no centre prompts for one even while the
        // previous map is still held for the reload.
        final empty = ConnectionsEmptyState(
          view: view,
          hasAnyDives: ref.watch(connectionsDateSpanProvider).value != null,
          allDivesExcluded:
              ref.watch(logbookDiveCountsProvider).valueOrNull?.allExcluded ??
              false,
          hasActiveFilter: hasActiveFilter,
          buddiesWithoutSites:
              nothingShared &&
              graph.nodes.any((n) => n.ref.kind == ConnectionKind.buddy),
        );
        // Kept above the sheet, like the empty map below.
        if (view.isAroundWithoutFocus) {
          return Padding(
            padding: EdgeInsets.only(bottom: bottomInset),
            child: empty,
          );
        }
        // A played year can be empty; the pill stays so play can be paused.
        return Stack(
          children: [
            // Centred in the canvas above the sheet and the bar.
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.only(bottom: bottomInset + timelineInset),
                child: empty,
              ),
            ),
            timelineBar,
          ],
        );
      }
      if (display.view != ConnectionsViewKind.graph) {
        return ConnectionsTableArea(
          view: display.view,
          graph: graph,
          colors: colors,
          selection: selection,
          onSelect: (s) =>
              ref.read(connectionsSelectionProvider.notifier).state = s,
          onShowAll: showAll,
          bottomInset: bottomInset + timelineInset,
          timelineBar: timelineBar,
          loading: graphAsync.isLoading,
        );
      }
      return ConnectionsGraphStack(
        graph: graph,
        canvasGraph: canvasGraph,
        controller: _layout,
        colors: colors,
        selection: selection,
        animate: animate,
        bottomInset: bottomInset + timelineInset,
        stripHeight: stripHeight,
        belowStrip: belowStrip,
        caption: ConnectionsCaptionText.of(
          l10n: l10n,
          view: view,
          graph: graph,
          edges: display.edges,
          savedMapNames: {
            for (final m
                in ref.watch(savedConnectionMapsProvider).value ?? const [])
              m.id: m.name,
          },
        ),
        captionInset: captionInset,
        onCaptionHeight: (h) {
          if (mounted && h != _captionHeight) {
            setState(() => _captionHeight = h);
          }
        },
        highlight: view.highlight,
        groups: _groups,
        insights: _insights,
        wide: wide,
        display: display,
        onSelect: (s) =>
            ref.read(connectionsSelectionProvider.notifier).state = s,
        onFocus: (node) {
          ref
              .read(connectionsViewProvider.notifier)
              .update((s) => s.centreOn(node));
          ref.read(connectionsSelectionProvider.notifier).state = NodeSelection(
            node,
          );
        },
        onGroups: () => ref
            .read(connectionsViewProvider.notifier)
            .update((s) => s.withHighlight(HighlightMode.groups)),
        onShowAll: showAll,
        reloadFailed: reloadFailed,
        onRetry: () => ref.invalidate(connectionGraphProvider(budget)),
        timelineBar: timelineBar,
        loading: graphAsync.isLoading,
      );
    }

    Widget panel({ScrollController? scrollController, bool compact = false}) =>
        ConnectionsPanel(
          viewTab: ViewTab(
            graph: graph,
            groupCount: _groups.count,
            firstMapsKeys: _firstMapsKeys,
          ),
          graph: graph,
          scrollController: scrollController,
          compact: compact,
        );

    final body = wide
        ? Row(
            children: [
              Expanded(child: canvasArea(0)),
              SizedBox(width: ConnectionsPage.panelWidth, child: panel()),
            ],
          )
        : LayoutBuilder(
            builder: (context, constraints) {
              final opening = _sheetOpening ??= _openingFor(
                constraints.maxHeight,
                MediaQuery.textScalerOf(context),
              );
              // Until the sheet reports its size, the canvas makes room for
              // the size it opens at.
              if (!_sheet.isAttached) _sheetExtent = opening;
              if (!_sheetFitScheduled) {
                _sheetFitScheduled = true;
                final bodyHeight = constraints.maxHeight;
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => _fitSheetToFirstMaps(bodyHeight),
                );
              }
              return Stack(
                children: [
                  Positioned.fill(
                    child: canvasArea(_sheetExtent * constraints.maxHeight),
                  ),
                  DraggableScrollableSheet(
                    key: const ValueKey('connections-sheet'),
                    controller: _sheet,
                    initialChildSize: opening,
                    minChildSize: 0.12,
                    maxChildSize: 0.85,
                    snap: true,
                    snapSizes: _snapSizesAt(opening),
                    builder: (context, scrollController) => ClipRRect(
                      key: _sheetBodyKey,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(16),
                      ),
                      child: panel(
                        scrollController: scrollController,
                        compact: true,
                      ),
                    ),
                  ),
                ],
              );
            },
          );

    return Scaffold(
      appBar: AppBar(
        // The title gives way before the labelled view button does.
        title: Text(l10n.connections_title, overflow: TextOverflow.ellipsis),
        actions: [
          const ViewModeButton(),
          // A Builder gives the button its own context for the iPad popover.
          if (display.view == ConnectionsViewKind.graph)
            Builder(
              builder: (button) => IconButton(
                key: const ValueKey('connections-share'),
                icon: const Icon(Icons.ios_share),
                tooltip: l10n.connections_share_tooltip,
                onPressed: showCanvas
                    ? () => _share(graph, canvasGraph, view, display, button)
                    : null,
              ),
            ),
          if (display.view == ConnectionsViewKind.graph)
            ListenableBuilder(
              listenable: _layout.canRelayout,
              builder: (context, _) => _layout.canRelayout.value
                  ? IconButton(
                      icon: const Icon(Icons.refresh),
                      tooltip: l10n.connections_tooltip_relayout,
                      onPressed: _layout.relayout,
                    )
                  : const SizedBox.shrink(),
            ),
        ],
      ),
      body: body,
    );
  }
}
