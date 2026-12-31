import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The exposure protection worn on a dive (issue #5144), in the active
/// locale. [ExposureProtection.displayName] stays English for data
/// interchange.
extension ExposureProtectionDisplay on ExposureProtection {
  String localizedName(AppLocalizations l10n) => switch (this) {
    ExposureProtection.none => l10n.enum_exposureProtection_none,
    ExposureProtection.shorty => l10n.enum_exposureProtection_shorty,
    ExposureProtection.wetsuit => l10n.enum_exposureProtection_wetsuit,
    ExposureProtection.semiDry => l10n.enum_exposureProtection_semiDry,
    ExposureProtection.drysuit => l10n.enum_exposureProtection_drysuit,
  };
}
