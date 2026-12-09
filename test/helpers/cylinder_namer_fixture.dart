import 'package:flutter/widgets.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/utils/cylinder_namer.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// A [CylinderNamer] for [tanks] in English and the default metric units,
/// with no transmitters registered.
CylinderNamer testCylinderNamer([List<DiveTank> tanks = const []]) =>
    CylinderNamer(
      l10n: lookupAppLocalizations(const Locale('en')),
      units: const UnitFormatter(AppSettings()),
      tanks: tanks,
    );
