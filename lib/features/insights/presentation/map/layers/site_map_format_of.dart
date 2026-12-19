import 'package:flutter/widgets.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/presentation/formatters/site_map_labels.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/site_map_measure_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// What the Sites legend and the site card format values against: the
/// diver's units and language, the time now, and, only while a money choice
/// is made, its currency. Any other choice reads no money at all.
SiteMapFormat watchSiteMapFormat(WidgetRef ref, BuildContext context) {
  final money =
      ref.watch(siteMapSizeByProvider) == SiteMapSizeBy.money ||
      ref.watch(siteMapColorByProvider) ==
          const SiteMapColorMeasure(SiteMapMeasure.spentPerDive);
  return SiteMapFormat(
    units: ref.watch(unitFormatterProvider),
    l10n: context.l10n,
    now: ref.watch(siteMapClockProvider)(),
    currency: money ? ref.watch(siteMapCurrencyProvider).value : null,
  );
}
