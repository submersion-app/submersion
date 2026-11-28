import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/presentation/widgets/swap/swap_with_buddy_button.dart';
import 'package:submersion/features/dashboard/presentation/providers/gauge_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_light_chip.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_lights_scroller.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_status_lights_wrap.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_status_lights.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_prefill.dart';
import 'package:submersion/features/dive_log/presentation/widgets/add_dive_bottom_sheet.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The ordered status lights, or null while the gauges load or fail.
List<HomeStatusLight>? _watchLights(BuildContext context, WidgetRef ref) {
  final gauges = ref.watch(dashboardGaugesProvider).value;
  if (gauges == null) return null;
  final hidden = ref.watch(settingsProvider.select((s) => s.hiddenHomeChips));
  return orderLightsBySeverity(
    buildHomeStatusLights(context, ref, gauges, hidden),
  );
}

/// The light shown in place of the lights when the gauges fail to load:
/// tapping it loads them again.
HomeStatusLight _retryLight(BuildContext context, WidgetRef ref) =>
    HomeStatusLight(
      icon: Icons.refresh,
      label: context.l10n.dashboard_gauges_retry,
      tone: HomeLightTone.neutral,
      onTap: () => ref.invalidate(dashboardGaugesProvider),
    );

void _logDive(BuildContext context) => showAddDiveBottomSheet(
  context: context,
  // Push, not go: sub-pages stay poppable so Back returns to Home (#647).
  onLogManually: () => context.push('/dives/new'),
  onPlanDive: () =>
      context.push('/dives/new', extra: const DivePrefill(isPlanned: true)),
);

enum _QuickAction { logDive, planDive, swap, emergency }

/// Every light in one scrolling line, dense, as Home's hero band shows them
/// from tablet width up: the retry light in their place when the gauges
/// fail to load, nothing while they load.
Widget homeWideLights(
  BuildContext context,
  WidgetRef ref, {
  bool onOcean = false,
}) {
  final lights = _watchLights(context, ref);
  return _wideLights(
    context,
    ref,
    lights,
    retry: ref.watch(dashboardGaugesProvider).hasError && lights == null,
    onOcean: onOcean,
  );
}

/// [homeWideLights] from lights the caller has already built.
Widget _wideLights(
  BuildContext context,
  WidgetRef ref,
  List<HomeStatusLight>? lights, {
  required bool retry,
  bool onOcean = false,
}) {
  if (retry) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: HomeLightChip(
        _retryLight(context, ref),
        dense: true,
        onOcean: onOcean,
      ),
    );
  }
  if (lights == null) return const SizedBox.shrink();
  return HomeLightsScroller(
    children: [
      for (final light in lights)
        HomeLightChip(light, dense: true, onOcean: onOcean),
    ],
  );
}

/// The phone's short form of the lights: every amber or red light by name,
/// then one pill counting the quiet ones, which opens them all. Empty while
/// the gauges load or when every light is hidden. Home's hero band shows it
/// at phone width.
List<Widget> homePhoneLightChips(
  BuildContext context,
  WidgetRef ref, {
  bool onOcean = false,
}) {
  final l10n = context.l10n;
  final gaugesAsync = ref.watch(dashboardGaugesProvider);
  final lights = _watchLights(context, ref);
  if (lights == null) {
    return [
      if (gaugesAsync.hasError)
        HomeLightChip(_retryLight(context, ref), dense: true, onOcean: onOcean),
    ];
  }
  final split = splitForPhone(lights);
  return [
    for (final light in split.attention)
      HomeLightChip(light, dense: true, onOcean: onOcean),
    // Nothing to vouch for when every light is hidden.
    if (lights.isNotEmpty && (split.clear > 0 || split.attention.isEmpty))
      HomeLightChip(
        HomeStatusLight(
          icon: Icons.check_circle_outline,
          label: split.attention.isEmpty
              ? l10n.dashboard_header_allClear
              : l10n.dashboard_header_clearCount(split.clear),
          tone: HomeLightTone.ok,
          onTap: () => _showAllLights(context),
        ),
        dense: true,
        onOcean: onOcean,
      ),
  ];
}

void _showAllLights(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.l10n.dashboard_header_statusTitle,
              style: Theme.of(sheetContext).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            const HomeStatusLightsWrap(),
          ],
        ),
      ),
    ),
  );
}

/// The + button, which opens every quick action: logging and planning a
/// dive first, then the buddy swap (where the device has the radios for it)
/// and the emergency card.
class HomeQuickActionsMenu extends ConsumerWidget {
  /// Drawn on Home's ocean band: a white disc with a deep teal +.
  final bool onOcean;

  static const Key menuKey = ValueKey('home-quick-actions-menu');

  const HomeQuickActionsMenu({this.onOcean = false, super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    // A browser has none of the radios the swap runs over (issue #4121).
    final swap = ref.watch(deviceCapabilitiesProvider).nearby;
    PopupMenuItem<_QuickAction> item(
      _QuickAction value,
      IconData icon,
      String label,
    ) => PopupMenuItem(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 12),
          Flexible(child: Text(label)),
        ],
      ),
    );
    return PopupMenuButton<_QuickAction>(
      key: menuKey,
      tooltip: l10n.dashboard_header_quickActions,
      icon: onOcean
          ? Container(
              width: 28,
              height: 28,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.add,
                size: 20,
                color: HomeLightChip.oceanInk,
              ),
            )
          : const Icon(Icons.add),
      style: IconButton.styleFrom(minimumSize: const Size.square(44)),
      position: PopupMenuPosition.under,
      onSelected: (action) => switch (action) {
        _QuickAction.logDive => _logDive(context),
        _QuickAction.planDive => context.push('/planning/dive-planner'),
        _QuickAction.swap => openBuddySwap(context),
        _QuickAction.emergency => context.push(
          '/settings/diver-profile/emergency-card',
        ),
      },
      itemBuilder: (context) => [
        item(
          _QuickAction.logDive,
          Icons.add,
          l10n.dashboard_quickActions_logDive,
        ),
        item(
          _QuickAction.planDive,
          Icons.route_outlined,
          l10n.dashboard_quickActions_planDive,
        ),
        const PopupMenuDivider(),
        if (swap)
          item(_QuickAction.swap, Icons.swap_horiz, l10n.buddySwap_title),
        item(
          _QuickAction.emergency,
          Icons.medical_information_outlined,
          l10n.dashboard_quickAction_emergency,
        ),
      ],
    );
  }
}
