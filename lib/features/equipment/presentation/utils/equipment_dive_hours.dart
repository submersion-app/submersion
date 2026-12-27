import 'package:intl/intl.dart';

import 'package:submersion/l10n/arb/app_localizations.dart';

/// The time of an item's dives as hours, for the item page's header and the
/// Details editor's row (issue #3550): one decimal, grouped for the locale
/// as the Exposure card's hours and the dive count beside it are, so a mask
/// worn on 15,000 dives reads "11,250.0 hours".
String equipmentDiveHoursText(AppLocalizations l10n, int seconds) =>
    l10n.equipmentCondition_exposure_hours(
      NumberFormat.decimalPatternDigits(
        locale: Intl.getCurrentLocale(),
        decimalDigits: 1,
      ).format(seconds / Duration.secondsPerHour),
    );
