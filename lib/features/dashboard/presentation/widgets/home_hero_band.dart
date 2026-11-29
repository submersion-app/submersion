import 'package:flutter/material.dart';
import 'package:submersion/core/presentation/widgets/ocean_background.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dashboard/presentation/home_layout.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_header.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_lights.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_lights_scroller.dart';
import 'package:submersion/l10n/l10n_extension.dart';

double _scale(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);

/// The ocean band's own height, about the original banner's: 72 points at
/// text scale 1, grown with the text scale up to 1.6 times, as panel rows
/// are.
double _bandHeight(BuildContext context) => 72 * _scale(context);

/// The lights row's height: 44-point hit areas with a little room above.
double _lightsHeight(BuildContext context) => 52 * _scale(context);

/// The whole pinned header's height: the 12-point margin, the band, and,
/// with [lights], the row of status lights under it.
double homeHeroHeight(BuildContext context, {required bool lights}) =>
    12 + _bandHeight(context) + (lights ? _lightsHeight(context) : 0);

/// Home's hero band: one row on the original ocean holding the career
/// totals, the diver switcher and the logo ([HeroHeader]), with the status
/// lights in their own row under it on the page colour. Pinned whole at the
/// top of Home, so a safety light never leaves the screen.
class HomeHeroBand extends StatelessWidget {
  /// Whether the lights row is shown ([homeHasLights]).
  final bool lights;

  const HomeHeroBand({required this.lights, super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
    // Stretched, so the lights row spans the band's width and its chips
    // start at the band's left edge rather than centred under it.
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: _bandHeight(context),
          child: Semantics(
            container: true,
            label: context.l10n.dashboard_semantics_heroBand,
            child: OceanBackground(
              borderRadius: BorderRadius.circular(20),
              child: const SizedBox.expand(child: HeroHeader()),
            ),
          ),
        ),
        if (lights)
          SizedBox(
            height: _lightsHeight(context),
            child: const HomeLightsRow(),
          ),
      ],
    ),
  );
}

/// Every status light under the band from tablet width up, scrolling
/// sideways when they do not fit; on a phone, the short form (amber and red
/// lights named, the rest counted, "All clear" when nothing needs you).
class HomeLightsRow extends ConsumerWidget {
  const HomeLightsRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = homeWidthTierOf(context) == HomeWidthTier.phone;
    return Container(
      padding: const EdgeInsets.only(top: 4),
      alignment: AlignmentDirectional.centerStart,
      child: phone
          ? HomeLightsScroller(children: homePhoneLightChips(context, ref))
          : homeWideLights(context, ref),
    );
  }
}

/// Pins [HomeHeroBand] to the top of Home's scroll view at a fixed height.
class HomeHeroBandDelegate extends SliverPersistentHeaderDelegate {
  final double height;
  final bool lights;

  const HomeHeroBandDelegate({required this.height, required this.lights});

  @override
  double get maxExtent => height;

  @override
  double get minExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => ColoredBox(
    // The page colour behind the margin and the lights, so panels scrolling
    // under the header do not show through.
    color: Theme.of(context).scaffoldBackgroundColor,
    child: SizedBox.expand(child: HomeHeroBand(lights: lights)),
  );

  @override
  bool shouldRebuild(HomeHeroBandDelegate old) =>
      old.height != height || old.lights != lights;
}
