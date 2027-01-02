import 'package:submersion/features/insights/domain/map/map_place_records.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// "[count] nitrox": how many fills of one mix, for a dive centre's card.
String fillMixCount(AppLocalizations l10n, MapFillMix mix, int count) =>
    switch (mix) {
      MapFillMix.air => l10n.insights_map_fillMix_air(count),
      MapFillMix.nitrox => l10n.insights_map_fillMix_nitrox(count),
      MapFillMix.oxygen => l10n.insights_map_fillMix_oxygen(count),
      MapFillMix.trimix => l10n.insights_map_fillMix_trimix(count),
      MapFillMix.heliox => l10n.insights_map_fillMix_heliox(count),
      MapFillMix.unknown => l10n.insights_map_fillMix_unknown(count),
    };

/// What "Size by" offers for dive centres.
String centreSizeByLabel(AppLocalizations l10n, MapCentreSizeBy by) =>
    switch (by) {
      MapCentreSizeBy.dives => l10n.insights_map_centreSize_dives,
      MapCentreSizeBy.fills => l10n.insights_map_centreSize_fills,
      MapCentreSizeBy.same => l10n.insights_map_centreSize_same,
    };
