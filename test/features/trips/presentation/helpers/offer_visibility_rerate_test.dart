import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/data/services/trip_visibility_rerate_service.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/services/trip_visibility_rerate.dart';
import 'package:submersion/features/trips/presentation/helpers/offer_visibility_rerate.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/mock_providers.dart';

class _FakeService implements TripVisibilityReRateService {
  _FakeService(this.moves);

  final List<ReRateMove> moves;
  final asked = <({VisibilityScale? old, VisibilityScale? now})>[];
  final applied = <List<ReRateMove>>[];

  @override
  Future<List<ReRateMove>> candidates({
    required String tripId,
    required String? activeDiverId,
    required VisibilityScales diverScales,
    required VisibilityScale? oldTripScale,
    required VisibilityScale? newTripScale,
  }) async {
    asked.add((old: oldTripScale, now: newTripScale));
    return moves;
  }

  @override
  Future<void> apply(List<ReRateMove> moves) async => applied.add(moves);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The re-rate offer after a trip save (issue #5543).
void main() {
  final l = AppLocalizationsEn();
  final coldGood = VisibilityScale.coldWater.rangeFor(VisibilityBand.good);
  final tropicalGood = VisibilityScale.tropical.rangeFor(VisibilityBand.good);

  Trip trip({VisibilityScalePreset? preset, String? parent}) => Trip(
    id: 't1',
    name: 'Red Sea',
    startDate: DateTime(2026, 6, 1),
    endDate: DateTime(2026, 6, 8),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
    visibilityScalePreset: preset,
    parentTripId: parent,
  );

  Future<void> run(
    WidgetTester tester,
    _FakeService service, {
    required Trip before,
    required Trip after,
    AppSettings settings = const AppSettings(),
    Trip? parent,
  }) async {
    final overrides = await getBaseOverrides(
      settingsNotifier: MockSettingsNotifier(settings),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          tripVisibilityReRateServiceProvider.overrideWithValue(service),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
          if (parent != null)
            tripByIdProvider(parent.id).overrideWith((ref) async => parent),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => offerVisibilityReRate(
                  context,
                  before: before,
                  after: after,
                  messenger: ScaffoldMessenger.of(context),
                ),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
  }

  final move = (
    diveId: 'd1',
    band: VisibilityBand.good,
    from: coldGood,
    to: tropicalGood,
  );

  testWidgets('a changed scale with chip-rated dives asks, and re-rates', (
    tester,
  ) async {
    final service = _FakeService([move, move]);
    await run(
      tester,
      service,
      before: trip(),
      after: trip(preset: VisibilityScalePreset.tropical),
    );
    expect(service.asked.single, (old: null, now: VisibilityScale.tropical));
    expect(find.text(l.trips_visibilityReRate_title), findsOne);
    // The bands are picked in Range, from a row and not from chips (#6069).
    expect(find.textContaining('rated with a visibility range'), findsOne);
    expect(
      find.text(
        l.trips_visibilityReRate_line(
          l.enum_visibilityBand_good,
          l.visibility_range_between('6', '12', 'm'),
          l.visibility_range_between('15', '30', 'm'),
          2,
        ),
      ),
      findsOne,
    );

    await tester.tap(find.text(l.trips_visibilityReRate_apply));
    await tester.pumpAndSettle();
    expect(service.applied.single, hasLength(2));
    expect(find.text(l.trips_visibilityReRate_done(2)), findsOne);
  });

  testWidgets('Keep as logged writes nothing', (tester) async {
    final service = _FakeService([move]);
    await run(
      tester,
      service,
      before: trip(),
      after: trip(preset: VisibilityScalePreset.tropical),
    );
    await tester.tap(find.text(l.trips_visibilityReRate_keep));
    await tester.pumpAndSettle();
    expect(service.applied, isEmpty);
  });

  testWidgets('no chip-rated dive shows no dialog', (tester) async {
    final service = _FakeService([]);
    await run(
      tester,
      service,
      before: trip(),
      after: trip(preset: VisibilityScalePreset.tropical),
    );
    expect(find.text(l.trips_visibilityReRate_title), findsNothing);
  });

  testWidgets('an unchanged scale asks nothing', (tester) async {
    final service = _FakeService([move]);
    await run(
      tester,
      service,
      before: trip(preset: VisibilityScalePreset.tropical),
      after: trip(preset: VisibilityScalePreset.tropical),
    );
    expect(service.asked, isEmpty);
    expect(find.text(l.trips_visibilityReRate_title), findsNothing);
  });

  testWidgets('a side trip clearing its own scale moves to the parent\'s', (
    tester,
  ) async {
    final service = _FakeService([]);
    final parent = Trip(
      id: 'p',
      name: 'Egypt',
      startDate: DateTime(2026, 6, 1),
      endDate: DateTime(2026, 6, 8),
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      visibilityScalePreset: VisibilityScalePreset.tropical,
    );
    await run(
      tester,
      service,
      before: trip(preset: VisibilityScalePreset.coldWater, parent: 'p'),
      after: trip(parent: 'p'),
      parent: parent,
    );
    expect(service.asked.single, (
      old: VisibilityScale.coldWater,
      now: VisibilityScale.tropical,
    ));
  });

  // The page can close while the offer still reads (issue #5543): that is
  // no failure, so nothing is logged as one.
  testWidgets('a page closed mid-offer logs no error', (tester) async {
    final service = _FakeService([move]);
    final diverId = Completer<String?>();
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    final errors = <LogEntry>[];
    final sub = LoggerService.logStream
        .where((e) => e.level == LogLevel.error)
        .listen(errors.add);
    addTearDown(sub.cancel);
    final overrides = await getBaseOverrides(
      settingsNotifier: MockSettingsNotifier(const AppSettings()),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          tripVisibilityReRateServiceProvider.overrideWithValue(service),
          validatedCurrentDiverIdProvider.overrideWith((ref) => diverId.future),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: shown,
              builder: (context, visible, _) => visible
                  ? Consumer(
                      builder: (context, ref, _) => TextButton(
                        onPressed: () => offerVisibilityReRate(
                          context,
                          before: trip(),
                          after: trip(preset: VisibilityScalePreset.tropical),
                        ),
                        child: const Text('go'),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pump();
    shown.value = false;
    await tester.pump();
    diverId.complete('me');
    await tester.pumpAndSettle();
    expect(errors, isEmpty);
    expect(service.asked, hasLength(1));
  });

  testWidgets('an imperial diver reads the ranges in feet', (tester) async {
    final service = _FakeService([move]);
    await run(
      tester,
      service,
      before: trip(),
      after: trip(preset: VisibilityScalePreset.tropical),
      settings: const AppSettings(depthUnit: DepthUnit.feet),
    );
    expect(find.textContaining('ft'), findsWidgets);
    expect(find.textContaining(' m '), findsNothing);
  });
}
