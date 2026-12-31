import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/species_id/presentation/providers/species_download_prompt_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_download_prompt.dart';

/// The identification model offer at the top of Home (issue #4881), for a
/// diver who would otherwise never hear of it. Draws nothing unless
/// [homeSpeciesBannerProvider] wants it; the offer itself, its tap and its
/// dismiss are [SpeciesDownloadPrompt]'s.
class HomeSpeciesBanner extends ConsumerWidget {
  const HomeSpeciesBanner({super.key, this.margin = EdgeInsets.zero});

  /// Around the banner while it shows; none while it is hidden, so a hidden
  /// banner leaves no gap.
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Both, so the margin never outlives the prompt it surrounds.
    if (!ref.watch(homeSpeciesBannerProvider) ||
        !ref.watch(speciesDownloadPromptProvider)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: margin,
      child: const SpeciesDownloadPrompt(banner: true),
    );
  }
}
