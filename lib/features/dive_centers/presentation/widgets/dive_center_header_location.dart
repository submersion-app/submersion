import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/country_flag.dart';

/// The location line under a dive center page's name: the center's flag
/// before its city (or country), and the pin when there is no flag (issue
/// #5333).
///
/// The line shows the city when there is one, so the flag can be the only
/// sign of the country there; screen readers then hear the country after
/// the city.
class DiveCenterHeaderLocation extends ConsumerWidget {
  const DiveCenterHeaderLocation({super.key, required this.center});

  final DiveCenter center;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location = center.displayLocation;
    if (location == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final line = LocationWithFlag(
      section: FlagSection.diveCenters,
      country: center.country,
      flagHeight: 14,
      gap: Spacing.s8,
      fallbackLeading: Icon(
        Icons.location_on_outlined,
        size: 20,
        color: theme.colorScheme.outline,
      ),
      text: Text(location, style: theme.textTheme.bodyLarge),
    );
    final country = center.country;
    final flagged =
        shownFlagCode(
          ref,
          section: FlagSection.diveCenters,
          country: country,
          code: null,
        ) !=
        null;
    if (!flagged || country == null || location == country) return line;
    return Semantics(
      label: context.l10n.diveCenters_detail_locationWithCountry(
        location,
        country,
      ),
      excludeSemantics: true,
      child: line,
    );
  }
}
