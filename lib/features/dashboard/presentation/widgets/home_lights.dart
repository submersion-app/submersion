import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dashboard/presentation/home_layout.dart';
import 'package:submersion/features/dashboard/presentation/providers/gauge_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_light_chip.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_lights_scroller.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_status_lights_wrap.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_status_lights.dart';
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

/// Every light in one scrolling line, dense, as Home's lights row shows them
/// from tablet width up: the retry light in their place when the gauges
/// fail to load, nothing while they load.
Widget homeWideLights(BuildContext context, WidgetRef ref) {
  final lights = _watchLights(context, ref);
  return _wideLights(
    context,
    ref,
    lights,
    retry: ref.watch(dashboardGaugesProvider).hasError && lights == null,
  );
}

/// [homeWideLights] from lights the caller has already built.
Widget _wideLights(
  BuildContext context,
  WidgetRef ref,
  List<HomeStatusLight>? lights, {
  required bool retry,
}) {
  if (retry) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: HomeLightChip(_retryLight(context, ref), dense: true),
    );
  }
  if (lights == null) return const SizedBox.shrink();
  return HomeLightsScroller(
    children: [for (final light in lights) HomeLightChip(light, dense: true)],
  );
}

/// The phone's short form of the lights: every amber or red light by name,
/// then one pill counting the quiet ones, which opens them all. Empty while
/// the gauges load or when every light is hidden. Home's lights row shows it
/// at phone width.
List<Widget> homePhoneLightChips(BuildContext context, WidgetRef ref) {
  final l10n = context.l10n;
  final gaugesAsync = ref.watch(dashboardGaugesProvider);
  final lights = _watchLights(context, ref);
  if (lights == null) {
    return [
      if (gaugesAsync.hasError)
        HomeLightChip(_retryLight(context, ref), dense: true),
    ];
  }
  final split = splitForPhone(lights);
  return [
    for (final light in split.attention) HomeLightChip(light, dense: true),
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

/// Whether Home's lights row has anything to show: a light (the phone's
/// short form shows one whenever there is any), or the retry light when the
/// lights failed to load. Nothing while they load, or with every light
/// hidden and none of them a safety warning, so no empty row is left.
bool homeHasLights(BuildContext context, WidgetRef ref) {
  final lights = _watchLights(context, ref);
  if (lights == null) return ref.watch(dashboardGaugesProvider).hasError;
  return lights.isNotEmpty;
}

/// The status lights under Home's welcome banner: every light from tablet
/// width up, scrolling sideways when they do not fit; on a phone, the short
/// form (amber and red lights named, the rest counted, "All clear" when
/// nothing needs you). Each light's 44-point hit area is taller than its
/// pill, so the row needs no padding of its own to clear the banner.
class HomeLightsRow extends ConsumerWidget {
  const HomeLightsRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = homeWidthTierOf(context) == HomeWidthTier.phone;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: phone
            ? HomeLightsScroller(children: homePhoneLightChips(context, ref))
            : homeWideLights(context, ref),
      ),
    );
  }
}
