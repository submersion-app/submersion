import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/country_flag.dart';

/// The flag section of an appearance page's [sectionKey], or null for a
/// section whose rows show no country flag.
FlagSection? flagSectionFor(String sectionKey) => switch (sectionKey) {
  'sites' => FlagSection.sites,
  'dives' => FlagSection.dives,
  'buddies' => FlagSection.buddies,
  'trips' => FlagSection.trips,
  'diveCenters' => FlagSection.diveCenters,
  _ => null,
};

/// The Country flags switch on a section's appearance page (issues #5001
/// and #5333): one each for sites, dives, buddies, trips and dive centers,
/// covering that section's rows and its detail page.
class SectionCountryFlagsTile extends ConsumerWidget {
  const SectionCountryFlagsTile({super.key, required this.section});

  final FlagSection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final notifier = ref.read(settingsProvider.notifier);
    final (subtitle, save) = switch (section) {
      FlagSection.sites => (
        l10n.settings_appearance_countryFlags_subtitle_sites,
        notifier.setShowCountryFlags,
      ),
      FlagSection.dives => (
        l10n.settings_appearance_countryFlags_subtitle_dives,
        notifier.setShowDiveCountryFlags,
      ),
      FlagSection.buddies => (
        l10n.settings_appearance_countryFlags_subtitle_buddies,
        notifier.setShowBuddyCountryFlags,
      ),
      FlagSection.trips => (
        l10n.settings_appearance_countryFlags_subtitle_trips,
        notifier.setShowTripCountryFlags,
      ),
      FlagSection.diveCenters => (
        l10n.settings_appearance_countryFlags_subtitle_diveCenters,
        notifier.setShowDiveCenterCountryFlags,
      ),
    };
    return SwitchListTile(
      key: ValueKey('section-country-flags-${section.name}'),
      secondary: const Icon(Icons.flag_outlined),
      title: Text(l10n.settings_appearance_countryFlags_title),
      subtitle: Text(subtitle),
      value: ref.watch(section.switchProvider),
      onChanged: save,
    );
  }
}
