import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/entities/deco_status.dart';
import 'package:submersion/core/deco/entities/tissue_compartment.dart';
import 'package:submersion/features/dive_log/presentation/widgets/compact_deco_status_card.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// Issue #5275: the deco zone at the cursor, on a dive that owed deco.
const _comp = TissueCompartment(
  compartmentNumber: 1,
  halfTimeN2: 4.0,
  halfTimeHe: 1.51,
  mValueAN2: 1.2599,
  mValueBN2: 0.5050,
  mValueAHe: 1.7424,
  mValueBHe: 0.4245,
);

const _status = DecoStatus(
  compartments: [_comp],
  ndlSeconds: 600,
  ceilingMeters: 0.0,
  ttsSeconds: 0,
  gfLow: 0.5,
  gfHigh: 0.85,
  decoStops: [],
  currentDepthMeters: 10.0,
  ambientPressureBar: 2.0,
);

Widget buildCard({double? decoZoneMeters, double width = 600}) => ProviderScope(
  overrides: [settingsProvider.overrideWith((ref) => MockSettingsNotifier())],
  child: MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(2)),
      child: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: width,
            child: CompactDecoStatusCard(
              status: _status,
              decoZoneMeters: decoZoneMeters,
            ),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('shows the depth', (tester) async {
    await tester.pumpWidget(buildCard(decoZoneMeters: 23.4));
    expect(find.text('Deco zone'), findsOneWidget);
    expect(find.text('23.4m'), findsOneWidget);
  });

  testWidgets('a zone above the surface is a dash', (tester) async {
    await tester.pumpWidget(buildCard(decoZoneMeters: -0.4));
    expect(find.text('Deco zone'), findsOneWidget);
    expect(find.text('-'), findsOneWidget);
  });

  testWidgets('no tile on a dive without one', (tester) async {
    await tester.pumpWidget(buildCard());
    expect(find.text('Deco zone'), findsNothing);
  });

  testWidgets('fits a phone at double text size', (tester) async {
    await tester.pumpWidget(buildCard(decoZoneMeters: 123.4, width: 320));
    expect(tester.takeException(), isNull);
  });
}
