import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/platform/system_bar_layout.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/feature_accent.dart';
import 'package:submersion/shared/widgets/master_detail/responsive_breakpoints.dart';
import 'package:submersion/shared/widgets/nav/nav_destinations.dart';
import 'package:submersion/shared/widgets/nav/nav_order_provider.dart';

/// Settings row that opens the navigation customizer.
///
/// Part of the shared Appearance tiles (AppearanceGeneralTiles), which both
/// the pushed AppearancePage on narrow windows and the inline section content
/// in the master-detail settings page render. Before they shared tiles, the row
/// existed on only one of them, and the wide-screen rail had no way to reach
/// its own ordering.
class NavCustomizationTile extends ConsumerWidget {
  const NavCustomizationTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Preview the surface MainScaffold shows, with the same rail decision:
    // the window width, or a vertical system bar such as the folded Duo's.
    //
    // Written as if/else rather than a ternary over a wrapped call so each
    // branch is a single, independently-attributable statement -- a
    // multi-line ternary argument otherwise reports as partly uncovered even
    // when both branches run.
    final List<NavDestination> destinations;
    if (ResponsiveBreakpoints.usesNavigationRail(
      context,
      systemVertical: ref.watch(systemBarLayoutProvider).value?.isVertical,
    )) {
      destinations = ref.watch(navRailDestinationsProvider);
    } else {
      final slotCount = currentPhonePrimarySlotCount(
        ref,
        MediaQuery.sizeOf(context),
      );
      destinations = ref.watch(navPrimaryDestinationsProvider(slotCount));
    }

    // Skip pinned Home, and the trailing More sentinel the phone list carries.
    final labels = destinations
        .skip(1)
        .where((d) => d.id != 'more')
        .take(3)
        .map((d) => d.label(context.l10n))
        .toList();

    final preview = context.l10n.settings_navCustomization_subtitlePreview(
      labels.isNotEmpty ? labels[0] : '',
      labels.length > 1 ? labels[1] : '',
      labels.length > 2 ? labels[2] : '',
    );

    return ListTile(
      leading: const FeatureAccentIcon(
        Icons.view_quilt_outlined,
        featureId: 'settings-appearance',
        surface: AccentSurface.list,
      ),
      title: Text(context.l10n.settings_navCustomization_title),
      subtitle: Text(preview),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push('/settings/appearance/navigation'),
    );
  }
}
