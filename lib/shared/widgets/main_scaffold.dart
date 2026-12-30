import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/platform/system_bar_layout.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/router/back_navigation.dart';
import 'package:submersion/core/router/nav_shortcut_pages.dart';
import 'package:submersion/core/router/section_navigation.dart';
import 'package:submersion/core/theme/feature_accent_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/view_only/view_only_providers.dart';
import 'package:submersion/features/auto_update/presentation/widgets/update_banner.dart';
import 'package:submersion/features/dive_computer/presentation/providers/download_providers.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/download_exit_dialog.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_log_providers.dart';
import 'package:submersion/features/gps_log/presentation/widgets/gps_recording_strip.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_batch_indicator.dart';
import 'package:submersion/features/settings/presentation/providers/display_zoom_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/global_drop_target.dart';
import 'package:submersion/shared/widgets/master_detail/list_memory_scope.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/shared/widgets/nav/nav_bar_label_fit.dart';
import 'package:submersion/shared/widgets/nav/nav_destinations.dart';
import 'package:submersion/shared/widgets/nav/nav_order_provider.dart';
import 'package:submersion/shared/widgets/nav/nav_selection.dart';
import 'package:submersion/shared/widgets/nav/nav_slot_count.dart';
import 'package:submersion/shared/widgets/shell_chrome_scope.dart';
import 'package:submersion/features/demo_mode/presentation/widgets/demo_exit_confirm.dart';
import 'package:submersion/features/demo_mode/presentation/widgets/demo_exit_entries.dart';
import 'package:submersion/shared/widgets/view_only_bar.dart';

class MainScaffold extends ConsumerStatefulWidget {
  final Widget child;

  const MainScaffold({super.key, required this.child});

  @override
  ConsumerState<MainScaffold> createState() => _MainScaffoldState();
}

class _MainScaffoldState extends ConsumerState<MainScaffold> {
  /// Manual override for the rail's expanded/collapsed state, set by tapping
  /// the collapse arrow. `null` means "no manual override yet, follow
  /// [navAlwaysHideLabelsDesktopProvider]'s default"; a non-null value means
  /// the user overrode it for this session (#1424), same as before this
  /// setting existed -- it is not persisted, so it resets on restart.
  bool? _isCollapsedOverride;

  /// Hide requests from pages inside the shell, such as the media viewer's
  /// fullscreen mode (#1087).
  final ShellChromeController _chromeController = ShellChromeController();

  void _onChromeChanged() => setState(() {});

  @override
  void initState() {
    super.initState();
    _chromeController.addListener(_onChromeChanged);
  }

  @override
  void dispose() {
    _chromeController
      ..removeListener(_onChromeChanged)
      ..dispose();
    super.dispose();
  }

  /// The shell navigator's pages, fenced off as a semantics node of their own.
  ///
  /// Every page route paints a modal barrier, and a modal barrier blocks the
  /// semantics of everything painted before it, up to the nearest semantics
  /// boundary. Nothing in the shell was one, so the rail and the banners,
  /// all painted before the page, fell out of the semantics tree and a
  /// screen reader could not reach them (issue #4166). The boundary keeps the
  /// barrier's reach inside the shell navigator, where its routes stack.
  static Widget _pageArea(Widget page) =>
      Semantics(container: true, child: page);

  /// The layout while a page holds a hide request: the page alone, edge to
  /// edge, with no rail, bottom bar, banner, strip or SafeArea inset.
  ///
  /// Moving [MainScaffold.child] between this and the chromed layout keeps
  /// every page on the shell navigator alive: go_router builds that
  /// navigator with a GlobalKey (ShellRoute.navigatorKey), so the element is
  /// reparented rather than rebuilt.
  Widget _buildChromelessScaffold() =>
      Scaffold(body: GlobalDropTarget(child: _pageArea(widget.child)));

  /// Builds a per-destination accent color lookup for the navigation surfaces.
  ///
  /// Returns null for every id while the toggle is off, and for ids with no
  /// palette entry -- which is how the `more` sentinel stays uncolored. A null
  /// result leaves the icon on its Material 3 default.
  ///
  /// Pass `watch: false` from transient surfaces (the overflow sheet) that are
  /// built outside the scaffold's own build phase.
  Color? Function(String) _navAccentLookup(
    BuildContext context, {
    bool watch = true,
  }) {
    final enabled = watch
        ? ref.watch(accentNavIconsProvider)
        : ref.read(accentNavIconsProvider);
    if (!enabled) return (_) => null;
    final accents = Theme.of(context).extension<FeatureAccentColors>();
    return (id) => accents?.of(id);
  }

  /// The index of the most specific destination for the current location
  /// (see `navMatchScore`), so a nav shortcut (#2936) wins over the section
  /// its page sits in. On phone the bar slots and the More sheet compete
  /// together, and a winner in the sheet selects More.
  ///
  /// [railDestinations] is only read when [showRail] is true, and
  /// [primaryDestinations] and [overflowDestinations] only when it is false,
  /// so the caller may pass empty lists for the surface it is not rendering
  /// rather than subscribing to that surface's order.
  int _calculateSelectedIndex(
    BuildContext context, {
    required bool showRail,
    required List<NavDestination> railDestinations,
    required List<NavDestination> primaryDestinations,
    required List<NavDestination> overflowDestinations,
  }) {
    final location = GoRouterState.of(context).uri;
    return showRail
        ? railSelectedIndex(railDestinations, location)
        : phoneSelectedIndex(
            primary: primaryDestinations,
            overflow: overflowDestinations,
            location: location,
          );
  }

  /// Handles a tap on the rail or the bottom bar.
  ///
  /// [destinations] is the list that rendered the tapped control, captured in
  /// the same build. Re-reading the provider here instead would let the order
  /// change between render and tap and resolve [index] against a different
  /// list, routing somewhere the user did not tap. The window is real: the
  /// download confirmation below suspends this method for as long as the user
  /// takes to answer, and a sync applying a remote settings change or a
  /// cold-start load landing in that gap would swap the list out.
  Future<void> _onDestinationSelected(
    int index, {
    required List<NavDestination> destinations,
    List<NavDestination> overflow = const [],
  }) async {
    if (index < 0 || index >= destinations.length) return;
    final destination = destinations[index];

    // Guard: if a download is in progress, confirm before navigating away
    final isDownloading = ref.read(downloadNotifierProvider).isDownloading;
    if (isDownloading) {
      final shouldLeave = await showDownloadExitConfirmation(context);
      if (!shouldLeave || !mounted) return;
      await ref.read(downloadNotifierProvider.notifier).cancelDownload();
      if (!mounted) return;
    }

    // The bottom bar's last entry is the `more` sentinel, which opens the
    // overflow sheet rather than routing. The rail never contains it.
    if (destination.id == 'more') {
      _showMoreMenu(context, overflow);
      return;
    }
    if (destination.route.isEmpty) return;
    await context.goGuarded(
      destination.route,
      beforeGo: () => runNavShortcutTapAction(destination.route, ref.read),
    );
  }

  /// [overflow] is captured by the caller in the same build that rendered the
  /// tapped bottom bar, matching [destinations] in [_onDestinationSelected]:
  /// reading the provider fresh here could resolve against a slot count that
  /// changed (e.g. a rotation) while the sheet was opening.
  void _showMoreMenu(BuildContext context, List<NavDestination> overflow) {
    final navAccent = _navAccentLookup(context, watch: false);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      // Scroll-controlled means the sheet has no height ceiling, and a dozen
      // overflow destinations are taller than a phone screen. Left alone the
      // sheet grew to y=0, putting its title and close button under the
      // Android status bar (issue #1480). The safe area keeps it clear of the
      // status bar and cutouts; the height cap leaves a strip of scrim above
      // it so tapping outside stays an obvious way out.
      useSafeArea: true,
      constraints: BoxConstraints(
        maxHeight:
            MediaQuery.of(context).size.height * kNavSheetMaxHeightFraction,
      ),
      // Not redundant with useSafeArea: that inserts SafeArea(bottom: false),
      // so the sheet deliberately runs to the bottom edge of the screen. This
      // one supplies the bottom inset the outer one skips, keeping the last
      // tile clear of the home indicator. Nothing is applied twice -- a
      // SafeArea strips the padding it consumes out of the MediaQuery, so the
      // horizontal insets are already zero by the time this one reads them.
      builder: (sheetContext) => SafeArea(
        child: Column(
          key: const ValueKey('navOverflowSheetBody'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(Spacing.s16),
              child: Row(
                children: [
                  Text(
                    sheetContext.l10n.nav_more,
                    style: Theme.of(sheetContext).textTheme.titleLarge,
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: sheetContext.l10n.nav_tooltip_closeMenu,
                    onPressed: () => Navigator.pop(sheetContext),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  // The sheet closes first; the question is asked from the
                  // shell, which outlives it (issue #4436).
                  DemoExitSheetTile(
                    onTap: () {
                      Navigator.pop(sheetContext);
                      confirmAndExitDemo(context, ref);
                    },
                  ),
                  for (final destination in overflow)
                    ListTile(
                      leading: Icon(
                        destination.icon,
                        color: navAccent(destination.accentId),
                      ),
                      title: Text(destination.label(sheetContext.l10n)),
                      subtitle: destination.subtitle != null
                          ? Text(destination.subtitle!(sheetContext.l10n))
                          : null,
                      onTap: () {
                        Navigator.pop(sheetContext);
                        context.goGuarded(
                          destination.route,
                          beforeGo: () => runNavShortcutTapAction(
                            destination.route,
                            ref.read,
                          ),
                        );
                      },
                    ),
                  const SizedBox(height: Spacing.s8),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Last-resort handler for the Android system back button.
    //
    // go_router's popRoute() tries navigators innermost-first: its
    // _findCurrentNavigators() collects [root, ...shells] and returns them
    // reversed. So the shell's inner Navigator -- and any PopScope on the
    // page it currently shows, such as EditFormScaffold's unsaved-changes
    // guard -- gets to pop or decline before this ever runs.
    //
    // This PopScope is registered on the ROOT navigator's shell page, which
    // makes it the LAST candidate. It therefore only fires when nothing can
    // pop, the normal state after any context.go() because go() replaces the
    // stack instead of pushing onto it. Without this fallback the press falls
    // through to SystemNavigator.pop() and closes the app (#647).
    final upLocation = resolveUpLocation(GoRouterState.of(context).uri);
    return PopScope(
      // Only the dashboard resolves to null, so only the dashboard exits.
      canPop: upLocation == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || upLocation == null) return;
        context.go(upLocation);
      },
      // Lives as long as the shell, so a record opened or a diver switched
      // anywhere in it keeps the lists' memory straight (#3301).
      child: ListMemoryScope(
        child: ShellChromeScope(
          controller: _chromeController,
          child: _chromeController.isHidden
              ? _buildChromelessScaffold()
              : _buildScaffold(context),
        ),
      ),
    );
  }

  Widget _buildScaffold(BuildContext context) {
    final systemBar = ref
        .watch(systemBarLayoutProvider)
        .value
        ?.atZoom(ref.watch(displayZoomNotifierProvider));
    final vertical = systemBar?.isVertical ?? false;
    final showRail = ResponsiveBreakpoints.usesNavigationRail(
      context,
      systemVertical: systemBar?.isVertical,
    );
    final viewOnly = ref.watch(viewOnlyProvider);
    final page = viewOnly
        ? BelowViewOnlyBar(child: _pageArea(widget.child))
        : _pageArea(widget.child);
    final isDesktopExtended = ResponsiveBreakpoints.isDesktopExtended(context);
    final navAccent = _navAccentLookup(context);
    // Each surface reads its own setting (#3222); only one of the two is
    // ever rendered per build, matching how railDestinations below only
    // watches its provider while the rail is shown.
    final alwaysHideLabels = showRail
        ? ref.watch(navAlwaysHideLabelsDesktopProvider).value ?? false
        : ref.watch(navAlwaysHideLabelsPhoneProvider).value ?? false;
    // Building this provider kicks off a settings read for the rail order.
    // Riverpod subscribes to it when a resize first shows the rail.
    final railDestinations = showRail
        ? ref.watch(navRailDestinationsProvider)
        : const <NavDestination>[];
    // The primary and overflow destinations belong to the bottom bar.
    final primarySlotCount = showRail
        ? kMinPhonePrimarySlotCount
        : currentPhonePrimarySlotCount(ref, MediaQuery.sizeOf(context));
    final primaryDestinations = showRail
        ? const <NavDestination>[]
        : ref.watch(navPrimaryDestinationsProvider(primarySlotCount));
    final overflowDestinations = showRail
        ? const <NavDestination>[]
        : ref.watch(navOverflowDestinationsProvider(primarySlotCount));
    final selectedIndex = _calculateSelectedIndex(
      context,
      showRail: showRail,
      railDestinations: railDestinations,
      primaryDestinations: primaryDestinations,
      overflowDestinations: overflowDestinations,
    );

    if (showRail) {
      // Only allow collapse toggle when screen is wide enough for extended mode.
      // With no manual override yet, the always-hide-labels setting decides
      // whether the rail starts extended (#1424); the arrow below can always
      // override that for the rest of this session.
      final isCollapsed = _isCollapsedOverride ?? alwaysHideLabels;
      final showExtended = !vertical && isDesktopExtended && !isCollapsed;
      // Collapsed-rail tooltips open away from the rail, so beside a right
      // rail they open to its left.
      final tooltipsTowardsLeft = vertical
          ? systemBar!.edge == 'right'
          : Directionality.of(context) == TextDirection.rtl;
      final recording =
          vertical &&
          ref.watch(
            activeGpsRecordingProvider.select((state) => state != null),
          );
      // Reject stale window-sized frames before they reach NavigationRail,
      // which requires minWidth <= minExtendedWidth.
      const extendedWidth = 190.0;
      final railWidth = switch (systemBar?.width) {
        _ when !vertical => null,
        final double width when width > 0 && width <= extendedWidth => width,
        _ => SystemBarLayout.defaultWidth,
      };

      return Scaffold(
        body: GlobalDropTarget(
          child: SafeArea(
            top: !vertical,
            bottom: !vertical,
            left: !vertical || systemBar!.edge != 'left',
            right: !vertical || systemBar!.edge != 'right',
            child: Row(
              textDirection: vertical
                  ? (systemBar!.edge == 'right'
                        ? TextDirection.rtl
                        : TextDirection.ltr)
                  : null,
              children: [
                // Wrap in a scrollable container so the rail doesn't overflow
                // on short screens (e.g. phone landscape with 13 destinations).
                LayoutBuilder(
                  builder: (context, constraints) {
                    // The body already ends at the keyboard, so only the part
                    // of the camera's space above it is still to be kept free.
                    final keyboard =
                        MediaQuery.sizeOf(context).height -
                        constraints.maxHeight;
                    final railTop = vertical ? systemBar!.top : 0.0;
                    final railBottom = vertical
                        ? math.max(0.0, systemBar!.bottom - keyboard)
                        : 0.0;
                    return Padding(
                      padding: EdgeInsets.only(
                        top: railTop,
                        bottom: railBottom,
                      ),
                      child: SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: math.max(
                              0,
                              constraints.maxHeight - railTop - railBottom,
                            ),
                          ),
                          child: IntrinsicHeight(
                            child: MediaQuery.removePadding(
                              context: context,
                              removeTop: vertical,
                              removeLeft: vertical,
                              removeRight: vertical,
                              child: NavigationRail(
                                extended: showExtended,
                                minWidth: railWidth,
                                minExtendedWidth: extendedWidth,
                                trailing: const DemoExitRailButton(),
                                trailingAtBottom: true,
                                leading: !vertical && isDesktopExtended
                                    ? IconButton(
                                        icon: Icon(
                                          isCollapsed
                                              ? Icons
                                                    .keyboard_double_arrow_right
                                              : Icons
                                                    .keyboard_double_arrow_left,
                                        ),
                                        tooltip: isCollapsed
                                            ? context
                                                  .l10n
                                                  .nav_tooltip_expandMenu
                                            : context
                                                  .l10n
                                                  .nav_tooltip_collapseMenu,
                                        onPressed: () {
                                          setState(() {
                                            _isCollapsedOverride = !isCollapsed;
                                          });
                                        },
                                      )
                                    : null,
                                selectedIndex: selectedIndex,
                                onDestinationSelected: (index) =>
                                    _onDestinationSelected(
                                      index,
                                      destinations: railDestinations,
                                    ),
                                destinations: [
                                  for (final destination in railDestinations)
                                    NavigationRailDestination(
                                      icon: _railIcon(
                                        Icon(
                                          destination.icon,
                                          color: navAccent(
                                            destination.accentId,
                                          ),
                                        ),
                                        label: destination.label(context.l10n),
                                        labelsHidden: !showExtended,
                                        towardsLeft: tooltipsTowardsLeft,
                                      ),
                                      selectedIcon: _railIcon(
                                        Icon(
                                          destination.selectedIcon,
                                          color: navAccent(
                                            destination.accentId,
                                          ),
                                        ),
                                        label: destination.label(context.l10n),
                                        labelsHidden: !showExtended,
                                        towardsLeft: tooltipsTowardsLeft,
                                      ),
                                      label: Text(
                                        destination.label(context.l10n),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const VerticalDivider(thickness: 1, width: 1),
                Expanded(
                  child: Builder(
                    builder: (pageContext) => MediaQuery.removePadding(
                      context: pageContext,
                      removeLeft: vertical && systemBar!.edge == 'left',
                      removeRight: vertical && systemBar!.edge == 'right',
                      child: SafeArea(
                        top: vertical,
                        // With no strip, let the page scroll to the bottom
                        // and apply the inset inside its own content.
                        bottom: recording,
                        left: false,
                        right: false,
                        child: Column(
                          children: [
                            if (viewOnly) const ViewOnlyBar(),
                            const UpdateBanner(),
                            // Find species over many dives, above every page while
                            // it runs, whether the rail is open or not (#5127).
                            const SpeciesBatchStrip(),
                            Expanded(child: page),
                            const GpsRecordingStrip(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Mobile layout with BottomNavigationBar
    return Scaffold(
      body: GlobalDropTarget(
        // The page handles the top inset and the navigation bar handles the
        // bottom. Keep the body clear of side cutouts and the Duo status area.
        child: SafeArea(
          top: false,
          bottom: false,
          child: Column(
            children: [
              if (viewOnly) const ViewOnlyBar(),
              const UpdateBanner(),
              Expanded(child: page),
              const GpsRecordingStrip(),
              // Find species over many dives, above the bottom navigation on
              // every page while it runs (#5127).
              const SpeciesBatchStrip(),
            ],
          ),
        ),
      ),
      bottomNavigationBar: _buildMobileNavBar(
        context,
        selectedIndex,
        primary: primaryDestinations,
        overflow: overflowDestinations,
        alwaysHideLabels: alwaysHideLabels,
      ),
    );
  }

  /// Names a rail icon on hover or long-press while the rail hides its labels.
  ///
  /// NavigationRailDestination has no tooltip of its own (NavigationBar
  /// does), so a collapsed rail would otherwise leave its icons unnamed. The
  /// tooltip skips semantics because the rail already announces the label.
  Widget _railIcon(
    Icon icon, {
    required String label,
    required bool labelsHidden,
    required bool towardsLeft,
  }) {
    if (!labelsHidden) return icon;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      positionDelegate: (position) =>
          _besideRail(position, towardsLeft: towardsLeft),
      child: icon,
    );
  }

  /// Places a rail tooltip beside the rail, vertically centred on its icon,
  /// so it never covers the neighbouring destinations above or below.
  static Offset _besideRail(
    TooltipPositionContext position, {
    required bool towardsLeft,
  }) {
    // Clears the rail's selection indicator, which is wider than the icon.
    const gap = 36.0;
    final tooltip = position.tooltipSize;
    final x = towardsLeft
        ? position.target.dx - gap - tooltip.width
        : position.target.dx + gap;
    final y = position.target.dy - tooltip.height / 2;
    return Offset(
      x.clamp(0.0, math.max(0.0, position.overlaySize.width - tooltip.width)),
      y.clamp(0.0, math.max(0.0, position.overlaySize.height - tooltip.height)),
    );
  }

  Widget _buildMobileNavBar(
    BuildContext context,
    int selectedIndex, {
    required List<NavDestination> primary,
    required List<NavDestination> overflow,
    required bool alwaysHideLabels,
  }) {
    final navAccent = _navAccentLookup(context);
    final labels = [
      for (final destination in primary) destination.label(context.l10n),
    ];
    return LayoutBuilder(
      builder: (context, constraints) => NavigationBar(
        selectedIndex: selectedIndex,
        labelBehavior: alwaysHideLabels
            ? NavigationDestinationLabelBehavior.alwaysHide
            : NavigationDestinationLabelBehavior.alwaysShow,
        // Long words (German "Tauchplätze") would otherwise split between
        // two letters on a narrow phone (#4336).
        labelTextStyle: alwaysHideLabels
            ? null
            : fittedNavBarLabelTextStyle(
                context,
                labels: labels,
                barWidth: constraints.maxWidth,
              ),
        onDestinationSelected: (index) => _onDestinationSelected(
          index,
          destinations: primary,
          overflow: overflow,
        ),
        destinations: [
          for (final (index, destination) in primary.indexed)
            NavigationDestination(
              icon: Icon(
                destination.icon,
                color: navAccent(destination.accentId),
              ),
              selectedIcon: Icon(
                destination.selectedIcon,
                color: navAccent(destination.accentId),
              ),
              label: labels[index],
            ),
        ],
      ),
    );
  }
}
