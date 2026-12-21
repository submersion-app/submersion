import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/app_bar_tab_metrics.dart';
import 'package:submersion/shared/widgets/master_detail/pane_header_bar.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/shared/widgets/section_header_title.dart';
import 'package:submersion/shared/widgets/section_title_toggle.dart';

/// The Media section's tabs, in the order they are shown: the places to
/// browse. Import, Transfers and Sources are actions, so they are
/// [MediaConsoleAction] buttons in the header instead (#4587).
///
/// Nothing persists an ordinal: the selection lives in [MediaSectionPage]'s
/// State as a value, and the `index`/`values[i]` pair below is a round trip
/// through one TabController.
enum MediaConsoleSection { library, gear }

/// The buttons at the end of a Media header row: the tab row on a phone, the
/// switch's row at desktop widths (#4777). Declaration order is display
/// order.
enum MediaConsoleAction { importMedia, identify, transfers, sources }

/// The buttons a device with [caps] offers: a browser can neither import
/// files nor watch folders, so it has only Transfers (issue #4121).
/// Identify (issue #5122) shows only while marine life identification is on.
List<MediaConsoleAction> mediaConsoleActionsFor(DeviceCapabilities caps) =>
    caps.mediaAttach
    ? [
        for (final action in MediaConsoleAction.values)
          if (action != MediaConsoleAction.identify || marineLifeIdEnabled)
            action,
      ]
    : const [MediaConsoleAction.transfers];

/// The Media section's page chrome: [headerTitle] over the section's tabs
/// and action buttons, over [child] at the full width of the page.
///
/// The tabs sit on their own row under the title, so they do not read as
/// part of the Photos/Videos and Documents switch (#3631), and the first tab
/// starts under the switch's first name. The one exception is compact height
/// (a phone in landscape, see [isCompactHeaderHeight]): there every header
/// row is taken from the library, so the tabs and the buttons join the
/// switch's row, after it, when both whole tabs fit beside it; buttons that
/// do not fit after the tabs go into the "more" menu there too (#5947).
///
/// Below the master-detail breakpoint, at normal height, the tab row is the
/// app bar's bottom, and the [MediaConsoleAction] buttons close it, so a
/// phone gets no extra header row for them (#4587). The buttons that do not
/// fit after the tabs go into a "more" menu at the row's end, so a tab is
/// never clipped to make room for them (#5947).
///
/// At master-detail widths the title and tabs sit in a [PaneHeaderBar], the
/// bar Documents' list pane shows, so the switch stays at the same place and
/// size across a switch between the two tabs. There the buttons close the
/// switch's row, as Documents' own do, and [tabRowTrailing] fills the tab
/// row after the tabs, so the header is two rows with no empty band at its
/// top right (#4777).
///
/// There is no sidebar at any width, so the library grid and the other views
/// always get the whole page.
class MediaConsoleScaffold extends ConsumerStatefulWidget {
  const MediaConsoleScaffold({
    super.key,
    required this.headerTitle,
    required this.selected,
    required this.onSelect,
    required this.onAction,
    required this.child,
    this.badgeCounts = const {},
    this.tabRowTrailing,
  });

  /// Whether a [MediaConsoleScaffold] built in [context] uses its
  /// master-detail [PaneHeaderBar] layout, the one that shows
  /// [tabRowTrailing]. A page whose trailing widget stands in for a row of
  /// its body asks this to leave that row out; the scaffold asks it too, so
  /// the two can never disagree.
  static bool hostsTabRowTrailing(BuildContext context) =>
      ResponsiveBreakpoints.isMasterDetail(context);

  /// How wide the section tabs lay out as the phone app bar's inline row at
  /// compact height (#5947): both labels whole in the tab style at the
  /// window's text scale, which the bar keeps for them, with a tab's padding
  /// either side. A count badge overhangs its tab rather than widening it,
  /// so it is left out, and the host can measure the row without the counts.
  static double inlineTabsWidth(BuildContext context) {
    final l10n = context.l10n;
    final style = Theme.of(context).textTheme.titleSmall ?? const TextStyle();
    var width = 0.0;
    for (final section in MediaConsoleSection.values) {
      final painter = TextPainter(
        text: TextSpan(text: _sectionLabel(l10n, section), style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      width += painter.width + kTabLabelPadding.horizontal;
      painter.dispose();
    }
    return width;
  }

  /// The room the Media tab needs beside the switch for a one-row phone app
  /// bar at compact height: both whole tabs and one button, the "more" menu
  /// holding the others. Its host reserves this for each of its tabs, so
  /// Documents keeps to one row only where the Media tab can too (#5947).
  static double compactRowTrailingWidth(BuildContext context) =>
      sectionHeaderTrailingWidth(1, inlineMinWidth: inlineTabsWidth(context));

  static String _sectionLabel(
    AppLocalizations l10n,
    MediaConsoleSection section,
  ) => switch (section) {
    MediaConsoleSection.library => l10n.media_console_library,
    MediaConsoleSection.gear => l10n.media_gearGallery_tab,
  };

  final SectionHeaderTitle headerTitle;
  final MediaConsoleSection selected;
  final ValueChanged<MediaConsoleSection> onSelect;

  /// A tap on one of the row's [MediaConsoleAction] buttons.
  final ValueChanged<MediaConsoleAction> onAction;

  final Widget child;

  /// Section id to attention count; zero or absent hides the badge.
  final Map<MediaConsoleSection, int> badgeCounts;

  /// Shown after the tabs, to the end of the tab row, where
  /// [hostsTabRowTrailing] holds: the selected section's own toolbar, which
  /// would otherwise take a row of the page under the header (#4777). Null
  /// leaves the rest of the row empty.
  final Widget? tabRowTrailing;

  @override
  ConsumerState<MediaConsoleScaffold> createState() =>
      _MediaConsoleScaffoldState();
}

class _MediaConsoleScaffoldState extends ConsumerState<MediaConsoleScaffold>
    with SingleTickerProviderStateMixin {
  // Owned, not a DefaultTabController: that reads its initial index once, so
  // a section change made outside the strip (browsing a source on the
  // Sources page selects the Library) left the indicator on the old tab. One
  // controller also carries the selection across a resize between the phone
  // and desktop layouts.
  static const List<MediaConsoleSection> _sections = MediaConsoleSection.values;

  late final List<MediaConsoleAction> _actions = mediaConsoleActionsFor(
    ref.read(deviceCapabilitiesProvider),
  );

  late final TabController _controller = TabController(
    length: _sections.length,
    initialIndex: math.max(0, _sections.indexOf(widget.selected)),
    vsync: this,
  );

  @override
  void didUpdateWidget(MediaConsoleScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    final index = _sections.indexOf(widget.selected);
    if (index >= 0 && index != _controller.index) {
      _controller.animateTo(index);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _label(AppLocalizations l10n, MediaConsoleSection section) =>
      MediaConsoleScaffold._sectionLabel(l10n, section);

  /// [action]'s icon and its name, for its button and its menu entry.
  (IconData, String) _actionLook(
    AppLocalizations l10n,
    MediaConsoleAction action,
  ) {
    return switch (action) {
      MediaConsoleAction.importMedia => (
        Icons.add_photo_alternate_outlined,
        l10n.media_console_import,
      ),
      MediaConsoleAction.identify => (
        Icons.travel_explore,
        l10n.media_console_identify,
      ),
      MediaConsoleAction.transfers => (
        Icons.swap_vert,
        l10n.media_console_transfers,
      ),
      MediaConsoleAction.sources => (
        Icons.source_outlined,
        l10n.media_console_sources,
      ),
    };
  }

  /// One action button, in the unselected tab colour so it reads wherever
  /// the tab labels do (a stock icon would vanish on a coloured bar).
  Widget _actionButton(
    AppLocalizations l10n,
    AppBarTabColors colors,
    MediaConsoleAction action,
  ) {
    final (icon, tooltip) = _actionLook(l10n, action);
    return IconButton(
      key: ValueKey('media_console_action_${action.name}'),
      icon: Icon(icon),
      tooltip: tooltip,
      color: colors.unselected,
      onPressed: () => widget.onAction(action),
    );
  }

  Widget _withBadge(MediaConsoleSection section, Widget inner) {
    final count = widget.badgeCounts[section] ?? 0;
    if (count == 0) return inner;
    return Badge.count(count: count, child: inner);
  }

  List<Widget> _actionButtons(AppLocalizations l10n, AppBarTabColors colors) =>
      [for (final action in _actions) _actionButton(l10n, colors, action)];

  /// The actions that do not fit the phone's tab row, behind one "more"
  /// button at its end (#5947).
  Widget _overflowMenu(
    AppLocalizations l10n,
    AppBarTabColors colors,
    List<MediaConsoleAction> actions,
  ) {
    return PopupMenuButton<MediaConsoleAction>(
      key: const ValueKey('media_console_action_overflow'),
      icon: const Icon(Icons.more_vert),
      iconColor: colors.unselected,
      onSelected: widget.onAction,
      itemBuilder: (context) => [
        for (final action in actions)
          PopupMenuItem<MediaConsoleAction>(
            key: ValueKey('media_console_menu_${action.name}'),
            value: action,
            child: Builder(
              builder: (context) {
                final (icon, label) = _actionLook(l10n, action);
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(icon),
                  title: Text(label),
                );
              },
            ),
          ),
      ],
    );
  }

  /// How wide the tab strip's labels lay out in [style], from the strip's
  /// leading padding [start] to the end of its last tab. A tab with a badge
  /// counts the badge's room as well.
  double _tabsWidth(BuildContext context, TextStyle style, double start) {
    final l10n = context.l10n;
    final scaler = MediaQuery.textScalerOf(context);
    var width = start;
    for (final section in _sections) {
      final painter = TextPainter(
        text: TextSpan(text: _label(l10n, section), style: style),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      width += painter.width + kTabLabelPadding.horizontal;
      painter.dispose();
      if ((widget.badgeCounts[section] ?? 0) > 0) width += _badgeRoom;
    }
    return width;
  }

  /// Room a count badge adds beside a tab's label.
  static const double _badgeRoom = 24;

  /// The phone tab row's trailing buttons in [maxWidth]: every action when
  /// all fit after the tabs, which take [tabsWidth]; otherwise as many as fit
  /// with a "more" menu holding the rest, so no tab is clipped (#5947).
  List<Widget> _fittedActions(
    AppLocalizations l10n,
    AppBarTabColors colors, {
    required double maxWidth,
    required double tabsWidth,
  }) {
    final room = maxWidth - tabsWidth - _rowEndGap;
    return _actionsInSlots(
      l10n,
      colors,
      (room / kMinInteractiveDimension).floor(),
    );
  }

  /// [_actions] in [slots] touch targets: every button where all fit,
  /// otherwise as many as fit beside a "more" menu holding the rest (#5947).
  List<Widget> _actionsInSlots(
    AppLocalizations l10n,
    AppBarTabColors colors,
    int slots,
  ) {
    if (slots >= _actions.length) return _actionButtons(l10n, colors);
    // One place goes to the menu button itself. Where not even that is left
    // (a very narrow phone at a large text size) the menu still shows, and
    // the tab strip scrolls to reach the last tab: no action is lost.
    final shown = (slots - 1).clamp(0, _actions.length);
    return [
      for (final action in _actions.take(shown))
        _actionButton(l10n, colors, action),
      _overflowMenu(l10n, colors, _actions.skip(shown).toList()),
    ];
  }

  /// The buttons of the phone app bar's single row at compact height, where
  /// [tabs] join the switch's row (#5947): every button where the bar has
  /// room for them beside the switch and both whole tabs, otherwise as many
  /// as fit with the "more" menu holding the rest. Null where not even the
  /// menu fits, which leaves the tabs on a row of their own.
  List<Widget>? _inlineActions(
    BuildContext context,
    AppBarTabColors colors, {
    required double width,
    required SectionHeaderInline tabs,
  }) {
    for (var slots = _actions.length; slots >= 1; slots--) {
      final fits = sectionHeaderHoldsInline(
        context,
        header: widget.headerTitle,
        actionCount: slots,
        width: width,
        inline: tabs,
      );
      if (fits) return _actionsInSlots(context.l10n, colors, slots);
    }
    return null;
  }

  /// The gap after the phone tab row's last button. An icon button pads its
  /// own glyph, so a small gap is enough.
  static const double _rowEndGap = 4;

  /// The section tabs as a strip for the phone app bar's title row, where
  /// they sit beside the switch at compact height (#5947).
  Widget _inlineTabs(BuildContext context, AppBarTabColors colors) {
    final labelStyle =
        Theme.of(context).textTheme.titleSmall ?? const TextStyle();
    final l10n = context.l10n;
    return TabBar(
      key: const ValueKey('media_console_inline_tabs'),
      controller: _controller,
      isScrollable: true,
      tabAlignment: TabAlignment.start,
      labelStyle: labelStyle,
      unselectedLabelStyle: labelStyle,
      labelColor: colors.selected,
      unselectedLabelColor: colors.unselected,
      indicatorColor: colors.selected,
      overlayColor: colors.overlay,
      dividerColor: Colors.transparent,
      dividerHeight: 0,
      onTap: (i) => widget.onSelect(_sections[i]),
      tabs: [
        for (final section in _sections)
          Tab(child: _withBadge(section, Text(_label(l10n, section)))),
      ],
    );
  }

  /// The section tabs, in [colors], their first label starting under the
  /// title's first word, which starts [titleStart] in from the bar's edge,
  /// then [trailing] at the row's end. [divider] rules the whole row off
  /// from the page below, [trailing] included, which a divider of the tab
  /// bar's own would stop short of.
  ///
  /// With [shrinkTabs] the tabs take only their labels' width, up to half
  /// the row, and [trailing] has the rest to lay out as it needs; without,
  /// the tabs take whatever [trailing] leaves.
  PreferredSizeWidget _tabRow(
    BuildContext context, {
    required AppBarTabColors colors,
    required bool divider,
    required double titleStart,
    required List<Widget> trailing,
    bool shrinkTabs = false,
    bool fitActions = false,
  }) {
    final textStart =
        titleStart +
        (widget.headerTitle.titleTextInset?.call(context, ref) ?? 0);
    final labelStyle =
        Theme.of(context).textTheme.titleSmall ?? const TextStyle();
    final l10n = context.l10n;
    final tabBar = TabBar(
      controller: _controller,
      isScrollable: true,
      tabAlignment: TabAlignment.start,
      padding: EdgeInsetsDirectional.only(
        start: math.max(0, textStart - kTabLabelPadding.left),
      ),
      labelStyle: labelStyle,
      unselectedLabelStyle: labelStyle,
      labelColor: colors.selected,
      unselectedLabelColor: colors.unselected,
      indicatorColor: colors.selected,
      overlayColor: colors.overlay,
      dividerColor: Colors.transparent,
      // The row draws any rule itself. A zero height also lets the
      // scrollable strip shrink to its tabs instead of filling its width,
      // which [shrinkTabs] relies on.
      dividerHeight: 0,
      onTap: (i) => widget.onSelect(_sections[i]),
      tabs: [
        for (final section in _sections)
          Tab(child: _withBadge(section, Text(_label(l10n, section)))),
      ],
    );
    return PreferredSize(
      preferredSize: tabBar.preferredSize,
      child: DecoratedBox(
        key: const ValueKey('media_console_tab_row'),
        decoration: BoxDecoration(
          border: divider
              ? Border(
                  bottom: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                )
              : null,
        ),
        child: shrinkTabs
            ? LayoutBuilder(
                builder: (context, constraints) => Row(
                  children: [
                    // A scrollable strip needs a bounded width.
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth / 2,
                      ),
                      child: tabBar,
                    ),
                    ...trailing,
                  ],
                ),
              )
            : fitActions
            ? LayoutBuilder(
                builder: (context, constraints) => Row(
                  children: [
                    Expanded(child: tabBar),
                    ..._fittedActions(
                      l10n,
                      colors,
                      maxWidth: constraints.maxWidth,
                      tabsWidth: _tabsWidth(
                        context,
                        labelStyle,
                        math.max(0, textStart - kTabLabelPadding.left),
                      ),
                    ),
                    const SizedBox(width: _rowEndGap),
                  ],
                ),
              )
            : Row(
                children: [
                  Expanded(child: tabBar),
                  ...trailing,
                ],
              ),
      ),
    );
  }

  /// The pane bar's tab row: the tabs, then
  /// [MediaConsoleScaffold.tabRowTrailing] to the row's end.
  PreferredSizeWidget _paneTabRow(
    BuildContext context,
    AppBarTabColors colors,
  ) {
    final trailing = widget.tabRowTrailing;
    return _tabRow(
      context,
      colors: colors,
      divider: false,
      titleStart: PaneHeaderBar.titleStart,
      shrinkTabs: trailing != null,
      trailing: [
        if (trailing != null) ...[
          const SizedBox(width: 16),
          Expanded(child: trailing),
          // In line with the pane bar's own 8px end padding on the row
          // above, so the trailing widget's last control sits under the
          // last button.
          const SizedBox(width: 8),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final headerTitle = widget.headerTitle;
    if (MediaConsoleScaffold.hostsTabRowTrailing(context)) {
      final colors = AppBarTabColors.on(
        theme,
        background: theme.colorScheme.surface,
        foreground: theme.colorScheme.onSurface,
      );
      return Scaffold(
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PaneHeaderBar(
              title: headerTitle.build(context, SectionHeaderSlot.pane, null),
              titleWidth: headerTitle.paneTitleWidth?.call(context),
              actions: _actionButtons(context.l10n, colors),
              // The pane bar draws its own rule under the tabs.
              bottom: _paneTabRow(context, colors),
            ),
            Expanded(child: widget.child),
          ],
        ),
      );
    }
    final colors = AppBarTabColors.of(theme);
    return LayoutBuilder(
      builder: (context, constraints) {
        final tabs = SectionHeaderInline(
          child: _inlineTabs(context, colors),
          minWidth: MediaConsoleScaffold.inlineTabsWidth(context),
          height: kTextTabBarHeight,
        );
        // At compact height the tabs join the switch's row and the buttons
        // close it, so the header is a single row (#5947).
        final inlineActions = _inlineActions(
          context,
          colors,
          width: constraints.maxWidth,
          tabs: tabs,
        );
        final PreferredSizeWidget bar = inlineActions != null
            ? sectionHeaderPhoneAppBar(
                context,
                header: headerTitle,
                subtitle: null,
                actions: inlineActions,
                width: constraints.maxWidth,
                inline: tabs,
              )
            : AppBar(
                titleSpacing: SectionTitleToggle.appBarTitleSpacing,
                title: headerTitle.build(
                  context,
                  SectionHeaderSlot.appBar,
                  null,
                ),
                toolbarHeight: headerTitle.appBarHeight(context, null),
                // A divider is only needed where the bar is the page's
                // colour; on a coloured bar it draws a stray rule along the
                // bar's edge.
                bottom: _tabRow(
                  context,
                  colors: colors,
                  divider: colors.barMatchesPage,
                  titleStart: SectionTitleToggle.appBarTitleSpacing,
                  trailing: const [],
                  fitActions: true,
                ),
              );
        return Scaffold(appBar: headerTitle.pinAppBar(bar), body: widget.child);
      },
    );
  }
}
