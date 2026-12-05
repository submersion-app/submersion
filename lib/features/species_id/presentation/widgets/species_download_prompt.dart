import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/router/pushed_route.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/marine_life/presentation/utils/species_category_icon.dart';
import 'package:submersion/features/species_id/presentation/providers/species_download_prompt_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The narrowest prompt, at the normal text size, that holds Set up beside
/// the close button and still leaves the title room; narrower, Set up goes
/// below the text. It grows as the button's label does with larger text.
const double _inlineActionMinWidth = 480;

/// Material's button label size, for a theme that leaves labelLarge unset.
const double _labelSize = 14;

/// Offers the identification model to a diver who has none (issue #4773):
/// its Set up button (or a tap anywhere on it) opens Species identification
/// in Settings, and the close button hides the offer on this device for
/// good. Draws nothing unless [speciesDownloadPromptProvider] wants it.
///
/// [banner] fills it like the other banners at the top of a page; without
/// it, it is a plain row inside a card or sheet.
class SpeciesDownloadPrompt extends ConsumerWidget {
  const SpeciesDownloadPrompt({super.key, this.banner = false});

  final bool banner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(speciesDownloadPromptProvider)) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final color = banner ? scheme.onSecondaryContainer : null;
    // A visible way in, so the offer does not read as text with only a way
    // out (issue #5393). The rest of the tile still opens the same page.
    final setUp = OutlinedButton(
      key: const ValueKey('species_download_prompt_set_up'),
      style: color == null
          ? null
          : OutlinedButton.styleFrom(
              foregroundColor: color,
              side: BorderSide(color: color),
            ),
      onPressed: () => _open(context),
      child: Text(l10n.speciesId_downloadPrompt_setUp),
    );
    final dismiss = IconButton(
      key: const ValueKey('species_download_prompt_dismiss'),
      icon: Icon(Icons.close, color: color),
      tooltip: l10n.speciesId_downloadPrompt_dismiss,
      onPressed: () => ref
          .read(speciesDownloadPromptDismissedNotifierProvider.notifier)
          .setEnabled(true),
    );
    final subtitle = Text(l10n.speciesId_downloadPrompt_subtitle);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Beside the close button where there is room; on a phone, below
        // the text, so the title keeps the width to read in a line or two.
        // Larger text widens the button, so it needs more room to fit. The
        // growth is read at the label's own size: a nonlinear scaler (as on
        // Android 14) barely grows a size as large as the breakpoint.
        final labelSize =
            Theme.of(context).textTheme.labelLarge?.fontSize ?? _labelSize;
        final growth =
            MediaQuery.textScalerOf(context).scale(labelSize) / labelSize;
        final inline = constraints.maxWidth >= _inlineActionMinWidth * growth;
        final tile = ListTile(
          key: const ValueKey('species_download_prompt'),
          contentPadding: banner ? null : EdgeInsets.zero,
          // Colours the leading icon and both lines. The buttons take their
          // colours from their own styles: the banner colour on the banner,
          // the theme's in the plain row.
          iconColor: color,
          textColor: color,
          leading: Icon(iconForSpeciesCategory(SpeciesCategory.fish)),
          title: Text(
            visionVideoRuns(defaultTargetPlatform)
                ? l10n.speciesId_downloadPrompt_title
                : l10n.speciesId_downloadPrompt_titlePhotos,
          ),
          subtitle: inline
              ? subtitle
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    subtitle,
                    Padding(
                      padding: const EdgeInsets.only(top: Spacing.s8),
                      child: setUp,
                    ),
                  ],
                ),
          trailing: inline
              ? Row(mainAxisSize: MainAxisSize.min, children: [setUp, dismiss])
              : dismiss,
          onTap: () => _open(context),
        );
        if (!banner) return tile;
        return Material(color: scheme.secondaryContainer, child: tile);
      },
    );
  }

  /// Opens Species identification. From the photo viewer's species sheet,
  /// both are pushed above the router's page, so they close first; a viewer
  /// holding unsaved changes is asked instead and nothing opens.
  void _open(BuildContext context) {
    final router = GoRouter.of(context);
    if (!closeRoutesAboveRouterPage(Navigator.of(context))) return;
    router.push('/settings/marine-life-identification');
  }
}
