import 'dart:async';

import 'package:flutter/material.dart' hide Visibility;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/domain/visibility/visibility_range.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_details_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_visibility_row.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

import '../../../../../../helpers/mock_providers.dart';
import '../../../../../../helpers/test_database.dart';
import 'package:submersion/shared/widgets/forms/enum_picker_row.dart';
import '../../../../../../helpers/picker_row_tester.dart';

/// The visibility row reads on the dive's trip scale (issue #5543) and
/// says which scale is in use and where it comes from.
void main() {
  final l = AppLocalizationsEn();
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  Trip trip(
    String id,
    String name, {
    VisibilityScalePreset? preset,
    String? parent,
  }) => Trip(
    id: id,
    name: name,
    startDate: DateTime(2026, 6, 1),
    endDate: DateTime(2026, 6, 8),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
    visibilityScalePreset: preset,
    parentTripId: parent,
  );

  final redSea = trip('red', 'Red Sea', preset: VisibilityScalePreset.tropical);
  final dahab = trip('dahab', 'Dahab', parent: 'red');
  final quarry = trip('quarry', 'Quarry weekend');
  // A trip whose stored row has not been read yet.
  final pending = trip(
    'pending',
    'Bonaire',
    preset: VisibilityScalePreset.tropical,
  );
  final stale = trip(
    'stale',
    'Cozumel',
    preset: VisibilityScalePreset.tropical,
  );
  // A side trip whose stored row is still being read: until then nothing
  // says which scale it inherits.
  final loading = trip('loading', 'Ras Mohammed', parent: 'red');
  final trips = {
    for (final t in [redSea, dahab, quarry]) t.id: t,
  };

  Future<RecordEditController<Dive>> pumpRow(
    WidgetTester tester,
    Dive dive, {
    ValueNotifier<Key>? rowKey,
    Future<Trip?>? loadingRead,
  }) async {
    final key = rowKey ?? ValueNotifier<Key>(const ValueKey('row'));
    if (rowKey == null) addTearDown(key.dispose);
    final overrides = await getBaseOverrides(
      settingsNotifier: MockSettingsNotifier(
        const AppSettings(
          visibilityScalePreset: VisibilityScalePreset.coldWater,
        ),
      ),
    );
    final controller = RecordEditController<Dive>(onSave: (_) async {});
    addTearDown(controller.dispose);
    controller
      ..unlock(dive)
      ..openCard('details');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          for (final t in trips.values)
            tripByIdProvider(t.id).overrideWith((ref) async => t),
          tripByIdProvider(
            pending.id,
          ).overrideWith((ref) => Completer<Trip?>().future),
          tripByIdProvider(
            loading.id,
          ).overrideWith((ref) => loadingRead ?? Completer<Trip?>().future),
          // Stored without the scale the sitting's copy still carries.
          tripByIdProvider(stale.id).overrideWith(
            (ref) async => stale.copyWith(visibilityScalePreset: null),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: RecordEditScope<Dive>(
              controller: controller,
              child: ValueListenableBuilder<Key>(
                valueListenable: key,
                builder: (context, key, _) =>
                    DiveVisibilityRow(key: key, session: controller.session!),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  Dive diveOn(Trip? t) => Dive(
    id: 'dive',
    dateTime: DateTime(2026, 6, 2, 10),
    trip: t,
    tripId: t?.id,
  );

  String tropical() => l.settings_visibilityScale_preset_tropical;
  String cold() => l.settings_visibilityScale_preset_coldWater;

  testWidgets('a chip on a Tropical trip saves the Tropical range', (
    tester,
  ) async {
    final controller = await pumpRow(tester, diveOn(redSea));
    expect(find.text(l.diveLog_visibility_scaleFromTrip(tropical())), findsOne);

    await tester.tap(find.text(l.diveLog_edit_visibility_modeRange));
    await tester.pump();
    await pickFromRow(
      tester,
      find.byType(EnumPickerRow<VisibilityBand>),
      l.enum_visibilityBand_good,
    );

    expect(
      controller.session!.valueOf(diveVisibilityField).range,
      VisibilityScale.tropical.rangeFor(VisibilityBand.good),
    );
  });

  testWidgets('a dive with no trip names the diver\'s own scale', (
    tester,
  ) async {
    await pumpRow(tester, diveOn(null));
    expect(find.text(l.diveLog_visibility_scaleOwn(cold())), findsOne);
  });

  testWidgets('picking another trip in the sitting switches the scale', (
    tester,
  ) async {
    final controller = await pumpRow(tester, diveOn(redSea));
    controller.session!.set(diveTripField, quarry);
    await tester.pumpAndSettle();

    expect(find.text(l.diveLog_visibility_scaleOwn(cold())), findsOne);
    await tester.tap(find.text(l.diveLog_edit_visibility_modeRange));
    await tester.pump();
    await pickFromRow(
      tester,
      find.byType(EnumPickerRow<VisibilityBand>),
      l.enum_visibilityBand_good,
    );
    expect(
      controller.session!.valueOf(diveVisibilityField).range,
      VisibilityScale.coldWater.rangeFor(VisibilityBand.good),
    );
  });

  testWidgets('a side trip names the trip it inherits from', (tester) async {
    await pumpRow(tester, diveOn(dahab));
    expect(
      find.text(
        l.diveLog_visibility_scaleFromParentTrip(tropical(), 'Red Sea'),
      ),
      findsOne,
    );
  });

  testWidgets('a range stored on the trip scale shows its band', (
    tester,
  ) async {
    final good = VisibilityScale.tropical.rangeFor(VisibilityBand.good);
    await pumpRow(
      tester,
      diveOn(redSea).copyWith(
        visibilityMinMeters: good.minM,
        visibilityMaxMeters: good.maxM,
      ),
    );
    final row = tester.widget<EnumPickerRow<VisibilityBand>>(
      find.byType(EnumPickerRow<VisibilityBand>),
    );
    expect(row.value, VisibilityBand.good);
    expect(good, isA<VisibilityRange>());
  });

  testWidgets('a trip picked before its row is read lends its own scale', (
    tester,
  ) async {
    final controller = await pumpRow(tester, diveOn(quarry));
    controller.session!.set(diveTripField, pending);
    await tester.pump();

    expect(find.text(l.diveLog_visibility_scaleFromTrip(tropical())), findsOne);
    await tester.tap(find.text(l.diveLog_edit_visibility_modeRange));
    await tester.pump();
    await pickFromRow(
      tester,
      find.byType(EnumPickerRow<VisibilityBand>),
      l.enum_visibilityBand_good,
    );
    expect(
      controller.session!.valueOf(diveVisibilityField).range,
      VisibilityScale.tropical.rangeFor(VisibilityBand.good),
    );
  });

  // A window resized past the two-column breakpoint gives the card a new row
  // under the open sheet, which still answers to the old one.
  testWidgets(
    'a band picked after the row is replaced reads the scale of now',
    (tester) async {
      final rowKey = ValueNotifier<Key>(const ValueKey('narrow'));
      addTearDown(rowKey.dispose);
      final read = Completer<Trip?>();
      final controller = await pumpRow(
        tester,
        diveOn(loading),
        rowKey: rowKey,
        loadingRead: read.future,
      );
      expect(find.text(l.diveLog_visibility_scaleOwn(cold())), findsOne);
      await tester.tap(find.text(l.diveLog_edit_visibility_modeRange));
      await tester.pump();
      await openPickerSheet(tester, find.byType(EnumPickerRow<VisibilityBand>));

      rowKey.value = const ValueKey('wide');
      await tester.pump();
      read.complete(loading);
      await tester.pumpAndSettle();
      expect(
        find.text(
          l.diveLog_visibility_scaleFromParentTrip(tropical(), 'Red Sea'),
        ),
        findsOne,
      );
      await tester.tap(
        find.widgetWithText(ListTile, l.enum_visibilityBand_good),
      );
      await tester.pumpAndSettle();

      expect(
        controller.session!.valueOf(diveVisibilityField).range,
        VisibilityScale.tropical.rangeFor(VisibilityBand.good),
      );
    },
  );

  testWidgets('a stored trip with no scale wins over a stale picked copy', (
    tester,
  ) async {
    final controller = await pumpRow(tester, diveOn(quarry));
    controller.session!.set(diveTripField, stale);
    await tester.pumpAndSettle();

    expect(find.text(l.diveLog_visibility_scaleOwn(cold())), findsOne);
  });
}
