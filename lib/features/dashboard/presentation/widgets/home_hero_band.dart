import 'package:flutter/material.dart';
import 'package:submersion/core/presentation/widgets/ocean_background.dart';
import 'package:submersion/features/dashboard/presentation/home_layout.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_header.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The band's height, about the original banner's: 72 points inside at
/// text scale 1 from tablet width up, 80 on a phone, where the totals line
/// sits over the lights; grown with the text scale up to 1.6 times, as
/// panel rows are. The 12 point margin above it is included.
double homeHeroHeight(BuildContext context) {
  final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
  final phone = homeWidthTierOf(context) == HomeWidthTier.phone;
  return 12 + (phone ? 80 : 72) * scale;
}

/// Home's hero band: one row on the original ocean holding the avatar, the
/// + quick actions menu, the status lights, the career totals and the logo
/// ([HeroHeader]). Short enough to stay pinned whole at the top of Home,
/// so the safety lights never leave the screen.
class HomeHeroBand extends StatelessWidget {
  const HomeHeroBand({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
    child: Semantics(
      container: true,
      label: context.l10n.dashboard_semantics_greetingBanner,
      child: OceanBackground(
        borderRadius: BorderRadius.circular(20),
        child: const SizedBox.expand(child: HeroHeader()),
      ),
    ),
  );
}

/// Pins [HomeHeroBand] to the top of Home's scroll view at a fixed height.
class HomeHeroBandDelegate extends SliverPersistentHeaderDelegate {
  final double height;

  const HomeHeroBandDelegate({required this.height});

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
    // The page colour behind the band's margin, so panels scrolling under
    // it do not show through the gap above and beside the ocean.
    color: Theme.of(context).scaffoldBackgroundColor,
    child: const SizedBox.expand(child: HomeHeroBand()),
  );

  @override
  bool shouldRebuild(HomeHeroBandDelegate old) => old.height != height;
}
