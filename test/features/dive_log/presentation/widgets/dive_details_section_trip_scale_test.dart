import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/dive_detail_details_section.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// The dive page labels visibility on the dive's trip scale (issue #5543).
void main() {
  final redSea = Trip(
    id: 'red',
    name: 'Red Sea',
    startDate: DateTime(2026, 6, 1),
    endDate: DateTime(2026, 6, 8),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
    visibilityScalePreset: VisibilityScalePreset.tropical,
  );

  Future<void> pumpSection(
    WidgetTester tester,
    Dive dive, {
    bool tripLoading = false,
  }) async {
    final overrides = await getBaseOverrides(
      settingsNotifier: MockSettingsNotifier(
        const AppSettings(
          visibilityScalePreset: VisibilityScalePreset.coldWater,
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          computersForDiveProvider(dive.id).overrideWith((ref) async => []),
          tripByIdProvider(redSea.id).overrideWith(
            (ref) => tripLoading ? Completer<Trip?>().future : redSea,
          ),
        ].cast(),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: DiveDetailsSection(dive: dive)),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  final base = createTestDiveWithBottomTime().copyWith(visibilityMeters: 20);

  testWidgets('20 m on a Tropical trip reads Good', (tester) async {
    await pumpSection(tester, base.copyWith(trip: redSea, tripId: redSea.id));
    expect(find.textContaining('Good'), findsOneWidget);
    expect(find.textContaining('Excellent'), findsNothing);
  });

  testWidgets('while the trip is read, the dive\'s own trip stands in', (
    tester,
  ) async {
    await pumpSection(
      tester,
      base.copyWith(trip: redSea, tripId: redSea.id),
      tripLoading: true,
    );
    expect(find.textContaining('Good'), findsOneWidget);
    expect(find.textContaining('Excellent'), findsNothing);
  });

  testWidgets('20 m off-trip reads on the diver\'s Cold water scale', (
    tester,
  ) async {
    await pumpSection(
      tester,
      base.copyWith(clearTrip: true, clearTripId: true),
    );
    expect(find.textContaining('Excellent'), findsOneWidget);
  });
}
