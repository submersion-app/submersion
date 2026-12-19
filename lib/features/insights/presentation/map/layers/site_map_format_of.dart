import 'package:flutter/widgets.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/insights/presentation/formatters/site_map_labels.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/site_map_measure_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// What the Sites legend and the site card format values against: the
/// diver's units and language, the time now, and the money choices'
/// currency once it has loaded.
SiteMapFormat watchSiteMapFormat(WidgetRef ref, BuildContext context) =>
    SiteMapFormat(
      units: ref.watch(unitFormatterProvider),
      l10n: context.l10n,
      now: ref.watch(siteMapClockProvider)(),
      currency: ref.watch(siteMapCurrencyProvider).value,
    );
