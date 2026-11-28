import 'package:flutter/material.dart';
import 'package:submersion/core/presentation/widgets/ocean_background.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dashboard/presentation/home_layout.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_diver_avatar.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_header.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_quick_actions_and_lights.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_lights_scroller.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The band's full height at text scale 1: 130 on tablets and desktops, 120
/// on a phone, grown with the text scale up to 1.6 times as panel rows are.
double homeHeroMaxHeight(BuildContext context) {
  final phone = homeWidthTierOf(context) == HomeWidthTier.phone;
  final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
  return (phone ? 120.0 : 130.0) * scale;
}

/// The collapsed bar's height: the lights row, tall enough for 44-point hit
/// areas, with a little ocean above and below it.
const double homeHeroMinHeight = 56;

/// The row of the + menu and the status lights, always on the ocean.
const double _lightsRowHeight = 48;

/// Home's hero band: the greeting row over the + menu and the status
/// lights, on the original ocean. As [collapse] goes from 0 to 1 the
/// greeting folds away and the band becomes a teal bar of lights with the
/// avatar at its end, so the safety lights never leave the screen.
class HomeHeroBand extends ConsumerWidget {
  /// 0 fully open, 1 fully collapsed.
  final double collapse;

  static const Key greetingKey = ValueKey('home-hero-greeting');

  const HomeHeroBand({required this.collapse, super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = collapse.clamp(0.0, 1.0);
    final open = 1 - t;
    final phone = homeWidthTierOf(context) == HomeWidthTier.phone;
    final margin = 12 * open;
    final collapsed = t >= 1;
    final lights = phone
        ? HomeLightsScroller(
            children: homePhoneLightChips(context, ref, onOcean: true),
          )
        : homeWideLights(context, ref, onOcean: true);

    return Padding(
      padding: EdgeInsets.fromLTRB(margin, margin, margin, 0),
      child: Semantics(
        container: true,
        label: context.l10n.dashboard_semantics_greetingBanner,
        // A collapsed band animates nothing: the bar of lights is all the
        // diver sees, so the ocean's timer stops (OceanBackground honours
        // TickerMode).
        child: TickerMode(
          enabled: !collapsed,
          child: OceanBackground(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(20 * open),
              bottom: const Radius.circular(20),
            ),
            child: Column(
              children: [
                // The greeting row takes what the lights leave, clipped and
                // faded as the band shrinks; laid out at its own height so
                // shrinking never squeezes it into an overflow.
                Expanded(
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: Alignment.topCenter,
                      minHeight: 0,
                      maxHeight: double.infinity,
                      child: Opacity(
                        key: greetingKey,
                        opacity: open,
                        child: ExcludeSemantics(
                          excluding: collapsed,
                          child: const HeroHeader(),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  height: _lightsRowHeight,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: 4, end: 8),
                    child: Row(
                      children: [
                        const HomeQuickActionsMenu(onOcean: true),
                        const SizedBox(width: 4),
                        Expanded(child: lights),
                        // Collapsed, the avatar moves to the bar's end so
                        // the diver can switch without scrolling back up.
                        if (collapsed) const HeroDiverAvatar(),
                      ],
                    ),
                  ),
                ),
                SizedBox(height: 4 * t),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pins [HomeHeroBand] to the top of Home's scroll view, shrinking it from
/// [maxHeight] to [minHeight] as the page scrolls under it.
class HomeHeroBandDelegate extends SliverPersistentHeaderDelegate {
  final double maxHeight;
  final double minHeight;

  const HomeHeroBandDelegate({
    required this.maxHeight,
    this.minHeight = homeHeroMinHeight,
  });

  @override
  double get maxExtent => maxHeight;

  @override
  double get minExtent => minHeight;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final range = maxExtent - minExtent;
    final t = range <= 0 ? 1.0 : (shrinkOffset / range).clamp(0.0, 1.0);
    return SizedBox.expand(child: HomeHeroBand(collapse: t));
  }

  @override
  bool shouldRebuild(HomeHeroBandDelegate old) =>
      old.maxHeight != maxHeight || old.minHeight != minHeight;
}
