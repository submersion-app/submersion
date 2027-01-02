import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/data/services/cylinder_hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart'
    show GasMix;
import 'package:submersion/features/dive_log/presentation/widgets/hand_set_review_dialog.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// How the re-parse and resync dialog reads the values the diver set by
/// hand (issue #4909): in the diver's own units.
void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  const metric = UnitFormatter(AppSettings());
  const imperial = UnitFormatter(
    AppSettings(
      depthUnit: DepthUnit.feet,
      temperatureUnit: TemperatureUnit.fahrenheit,
    ),
  );

  String text(HandSetField field, Object? value, [UnitFormatter? units]) =>
      handSetValueText(field, value, units ?? metric, l10n);

  test('depth and temperature follow the diver\'s units', () {
    expect(text(HandSetField.maxDepth, 30.0), metric.formatDepth(30));
    expect(text(HandSetField.maxDepth, 30.0, imperial), contains('ft'));
    expect(text(HandSetField.waterTemp, 24.0, imperial), contains('F'));
  });

  test('values that read alike show more decimals', () {
    final pair = handSetValueTexts(
      const HandSetChange(
        field: HandSetField.maxDepth,
        storedValue: 30.04,
        parsedValue: 30.0,
      ),
      metric,
      l10n,
    );
    expect(pair.stored, metric.formatDepth(30.04, decimals: 2));
    expect(pair.parsed, metric.formatDepth(30.0, decimals: 2));
    expect(pair.stored, isNot(pair.parsed));
  });

  test('diluents that read alike show their percentages', () {
    final pair = handSetValueTexts(
      const HandSetChange(
        field: HandSetField.diluent,
        storedValue: (32.1, 0.0),
        parsedValue: (32.4, 0.0),
      ),
      metric,
      l10n,
    );
    final name = const GasMix(o2: 32).name;
    expect(pair.stored, '$name (32.1/0.0)');
    expect(pair.parsed, '$name (32.4/0.0)');
  });

  test('times that read alike show their seconds', () {
    final stored = DateTime.utc(2026, 3, 1, 9, 30, 0);
    final parsed = DateTime.utc(2026, 3, 1, 9, 30, 20);
    final start = handSetValueTexts(
      HandSetChange(
        field: HandSetField.entryTime,
        storedValue: (stored.millisecondsSinceEpoch, 0),
        parsedValue: (parsed.millisecondsSinceEpoch, 0),
      ),
      metric,
      l10n,
    );
    expect(start.stored, isNot(start.parsed));
    expect(start.parsed, contains(metric.formatTimeWithSeconds(parsed)));
    final exit = handSetValueTexts(
      HandSetChange(
        field: HandSetField.exitTime,
        storedValue: stored.millisecondsSinceEpoch,
        parsedValue: parsed.millisecondsSinceEpoch,
      ),
      metric,
      l10n,
    );
    expect(exit.parsed, metric.formatTimeWithSeconds(parsed));
  });

  test('values that read apart keep the usual decimals', () {
    final pair = handSetValueTexts(
      const HandSetChange(
        field: HandSetField.waterTemp,
        storedValue: 26.0,
        parsedValue: 22.0,
      ),
      metric,
      l10n,
    );
    expect(pair.stored, metric.formatTemperature(26));
  });

  test('a duration shows its seconds, so close values read apart', () {
    expect(text(HandSetField.bottomTime, 2430), '40:30');
    expect(text(HandSetField.runtime, 2400), '40:00');
  });

  test('the start reads the entry time, else the dive\'s date', () {
    final instant = DateTime.utc(2026, 3, 1, 9, 30);
    final ms = instant.millisecondsSinceEpoch;
    expect(
      text(HandSetField.entryTime, (null, ms)),
      metric.formatDateTime(instant, l10n: l10n),
    );
    expect(
      text(HandSetField.entryTime, (ms, 0)),
      metric.formatDateTime(instant, l10n: l10n),
    );
  });

  test('the exit reads as a time of day', () {
    final instant = DateTime.utc(2026, 3, 1, 10, 15);
    expect(
      text(HandSetField.exitTime, instant.millisecondsSinceEpoch),
      metric.formatTime(instant),
    );
  });

  test('mode, gradient factors and diluent read as on the dive page', () {
    expect(text(HandSetField.diveMode, 'ccr'), 'Closed Circuit Rebreather');
    expect(text(HandSetField.diveMode, 'oc'), 'Open Circuit');
    expect(text(HandSetField.diveMode, 'scr'), 'Semi-Closed Rebreather');
    expect(text(HandSetField.diveMode, 'gauge'), 'Gauge');
    expect(text(HandSetField.diveMode, 'freedive'), 'Freedive');
    expect(text(HandSetField.diveMode, 'snorkeling'), 'Snorkeling');
    expect(text(HandSetField.diveMode, 'unspecified'), 'Unspecified');
    expect(text(HandSetField.decoConservatism, 2), '2');
    expect(text(HandSetField.gradientFactorLow, 30), '30%');
    expect(text(HandSetField.diluent, (10.0, 50.0)), 'Tx 10/50');
  });

  test('a missing value reads as not set', () {
    expect(text(HandSetField.waterTemp, null), 'Not set');
    expect(text(HandSetField.diluent, null), 'Not set');
  });

  test('every field has a label', () {
    for (final field in HandSetField.values) {
      expect(handSetFieldLabel(field, l10n), isNotEmpty);
    }
  });

  testWidgets('a value switched to Replace and back is kept', (tester) async {
    List<HandSetReviewChange>? result;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showHandSetReviewDialog(
              context,
              changes: const [
                HandSetChange(
                  field: HandSetField.waterTemp,
                  storedValue: 26.0,
                  parsedValue: 22.0,
                ),
                HandSetChange(
                  field: HandSetField.bottomTime,
                  storedValue: 2400,
                  parsedValue: 2280,
                ),
              ],
              source: HandSetReviewSource.file,
              units: metric,
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Resync this dive?'), findsOneWidget);

    Finder choice(HandSetField field, String label) => find.descendant(
      of: find.byKey(ValueKey('handSetChoice_${field.name}')),
      matching: find.text(label),
    );
    await tester.tap(choice(HandSetField.waterTemp, 'Replace'));
    await tester.tap(choice(HandSetField.bottomTime, 'Replace'));
    await tester.pump();
    await tester.tap(choice(HandSetField.waterTemp, 'Keep'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Resync'));
    await tester.pumpAndSettle();

    expect(
      [for (final c in result!) (c as HandSetChange).field],
      [HandSetField.bottomTime],
    );
  });

  group('cylinder values (issue #5057)', () {
    String cylinder(
      CylinderHandSetField field,
      Object? value, {
      UnitFormatter units = metric,
      bool precise = false,
    }) => cylinderHandSetValueText(
      field,
      value,
      units,
      l10n,
      workingPressureBar: 232,
      precise: precise,
    );

    test('reads a mix by its name, and its percentages when precise', () {
      final name = const GasMix(o2: 32).name;
      expect(cylinder(CylinderHandSetField.gasMix, (32.0, 0.0)), name);
      expect(
        cylinder(CylinderHandSetField.gasMix, (32.0, 0.0), precise: true),
        '$name (32.0/0.0)',
      );
    });

    test('reads precise mix percentages in the diver\'s locale', () {
      final previous = Intl.defaultLocale;
      addTearDown(() => Intl.defaultLocale = previous);
      Intl.defaultLocale = 'de';
      final name = const GasMix(o2: 18, he: 45).name;
      expect(
        cylinder(CylinderHandSetField.gasMix, (18.04, 45.0), precise: true),
        '$name (18,0/45,0)',
      );
    });

    test('imperial volumes on one preset read apart by their litres', () {
      // 11.1 L and 11.12 L at 3000 psi both read as an AL80's rated 77.4
      // cu ft, at every precision; their litres tell them apart.
      const cuft = UnitFormatter(AppSettings(volumeUnit: VolumeUnit.cubicFeet));
      final pair = handSetReviewValueTexts(
        const CylinderHandSetChange(
          tankId: 'tank-0',
          cylinderNumber: 1,
          field: CylinderHandSetField.volume,
          storedValue: 11.1,
          parsedValue: 11.12,
          workingPressureBar: 206.843,
        ),
        cuft,
        l10n,
      );
      expect(pair.stored, isNot(pair.parsed));
      expect(pair.stored, contains('11.10 L'));
      expect(pair.parsed, contains('11.12 L'));
    });

    test('reads a pressure in the diver\'s unit', () {
      expect(
        cylinder(CylinderHandSetField.startPressure, 200.0),
        metric.formatPressure(200.0),
      );
      const psi = UnitFormatter(AppSettings(pressureUnit: PressureUnit.psi));
      expect(
        cylinder(CylinderHandSetField.endPressure, 50.0, units: psi),
        psi.formatPressure(50.0),
      );
    });

    test('volumes that read alike show another decimal', () {
      // 11.12 L and 11.14 L both read 11.1 L; a metric diver needs to see
      // which is which to choose (the retry raised only cubic feet).
      final pair = handSetReviewValueTexts(
        const CylinderHandSetChange(
          tankId: 'tank-0',
          cylinderNumber: 1,
          field: CylinderHandSetField.volume,
          storedValue: 11.12,
          parsedValue: 11.14,
          workingPressureBar: 232,
        ),
        metric,
        l10n,
      );
      expect(
        pair.stored,
        metric.formatTankVolume(11.12, 232, literDecimals: 2),
      );
      expect(
        pair.parsed,
        metric.formatTankVolume(11.14, 232, literDecimals: 2),
      );
      expect(pair.stored, isNot(pair.parsed));
    });

    test('names each cylinder value by its cylinder', () {
      CylinderHandSetChange change(CylinderHandSetField field) =>
          CylinderHandSetChange(
            tankId: 'tank-0',
            cylinderNumber: 3,
            field: field,
            storedValue: null,
            parsedValue: null,
          );
      expect(
        [
          for (final field in CylinderHandSetField.values)
            handSetReviewLabel(change(field), l10n),
        ],
        [
          'Cylinder 3: Gas mix',
          'Cylinder 3: Start pressure',
          'Cylinder 3: End pressure',
          'Cylinder 3: Volume',
          'Cylinder 3: Role',
        ],
      );
    });

    test('a role reads as its localized name (issue #5801)', () {
      final pair = handSetReviewValueTexts(
        const CylinderHandSetChange(
          tankId: 'tank-0',
          cylinderNumber: 2,
          field: CylinderHandSetField.role,
          storedValue: 'deco',
          parsedValue: 'bailout',
        ),
        metric,
        l10n,
      );
      expect(pair, (stored: 'Deco', parsed: 'Bailout'));
    });

    test('a change of a kind the review does not know gets a key of its '
        'own and no label', () {
      final a = _UnknownChange();
      final b = _UnknownChange();
      expect(handSetReviewKey(a), isNot(handSetReviewKey(b)));
      expect(handSetReviewKey(a), handSetReviewKey(a));
      expect(handSetReviewLabel(a, l10n), isEmpty);
    });

    test('values that still read alike gain decimals until they differ', () {
      ({String stored, String parsed}) pair(
        CylinderHandSetField field,
        double stored,
        double parsed,
      ) => handSetReviewValueTexts(
        CylinderHandSetChange(
          tankId: 'tank-0',
          cylinderNumber: 1,
          field: field,
          storedValue: stored,
          parsedValue: parsed,
          workingPressureBar: 232,
        ),
        metric,
        l10n,
      );
      // One more decimal still reads 200.0 bar and 11.1 L for both.
      final pressure = pair(CylinderHandSetField.startPressure, 200.04, 200.0);
      expect(pressure.stored, metric.formatPressure(200.04, decimals: 2));
      expect(pressure.parsed, metric.formatPressure(200.0, decimals: 2));
      final volume = pair(CylinderHandSetField.volume, 11.104, 11.096);
      expect(
        volume.stored,
        metric.formatTankVolume(11.104, 232, literDecimals: 3),
      );
      expect(
        volume.parsed,
        metric.formatTankVolume(11.096, 232, literDecimals: 3),
      );
      final depth = handSetValueTexts(
        const HandSetChange(
          field: HandSetField.maxDepth,
          storedValue: 30.004,
          parsedValue: 30.0,
        ),
        metric,
        l10n,
      );
      expect(depth.stored, metric.formatDepth(30.004, decimals: 3));
      expect(depth.parsed, metric.formatDepth(30.0, decimals: 3));
    });

    test('reads a missing value as not set', () {
      expect(
        cylinder(CylinderHandSetField.volume, null),
        l10n.common_placeholder_notSet,
      );
    });

    testWidgets('cylinders are listed by number, each keeping its values in '
        'order (issue #5806)', (tester) async {
      CylinderHandSetChange change(int number, CylinderHandSetField field) =>
          CylinderHandSetChange(
            tankId: 'tank-$number',
            cylinderNumber: number,
            field: field,
            storedValue: 200.0,
            parsedValue: 180.0,
          );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: HandSetReviewDialog(
            changes: [
              const HandSetChange(
                field: HandSetField.waterTemp,
                storedValue: 26.0,
                parsedValue: 22.0,
              ),
              change(2, CylinderHandSetField.startPressure),
              change(2, CylinderHandSetField.endPressure),
              change(1, CylinderHandSetField.startPressure),
              change(1, CylinderHandSetField.endPressure),
            ],
            source: HandSetReviewSource.computer,
            units: metric,
          ),
        ),
      );

      double top(String label) => tester.getTopLeft(find.text(label)).dy;
      final tops = [
        top(handSetFieldLabel(HandSetField.waterTemp, l10n)),
        top('Cylinder 1: Start pressure'),
        top('Cylinder 1: End pressure'),
        top('Cylinder 2: Start pressure'),
        top('Cylinder 2: End pressure'),
      ];
      expect(tops, [...tops]..sort());
    });

    testWidgets('a cylinder row is named and its replace is returned', (
      tester,
    ) async {
      const mix = CylinderHandSetChange(
        tankId: 'tank-0',
        cylinderNumber: 2,
        field: CylinderHandSetField.gasMix,
        storedValue: (50.0, 0.0),
        parsedValue: (18.0, 45.0),
      );
      const temp = HandSetChange(
        field: HandSetField.waterTemp,
        storedValue: 26.0,
        parsedValue: 22.0,
      );
      List<HandSetReviewChange>? result;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showHandSetReviewDialog(
                context,
                changes: const [temp, mix],
                source: HandSetReviewSource.computer,
                units: metric,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Cylinder 2: Gas mix'), findsOneWidget);
      expect(
        find.text(l10n.handSetReview_yours(const GasMix(o2: 50).name)),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(
          of: find.byKey(
            const ValueKey('handSetChoice_cylinder_tank-0_gasMix'),
          ),
          matching: find.text('Replace'),
        ),
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Re-parse'));
      await tester.pumpAndSettle();

      expect(result, [same(mix)]);
    });

    testWidgets('two cylinders sharing a number get rows of their own', (
      tester,
    ) async {
      // A legacy import can store two cylinders at one order, so both read
      // as cylinder 1.
      const first = CylinderHandSetChange(
        tankId: 'tank-a',
        cylinderNumber: 1,
        field: CylinderHandSetField.gasMix,
        storedValue: (50.0, 0.0),
        parsedValue: (32.0, 0.0),
      );
      const second = CylinderHandSetChange(
        tankId: 'tank-b',
        cylinderNumber: 1,
        field: CylinderHandSetField.gasMix,
        storedValue: (100.0, 0.0),
        parsedValue: (80.0, 0.0),
      );
      List<HandSetReviewChange>? result;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showHandSetReviewDialog(
                context,
                changes: const [first, second],
                source: HandSetReviewSource.computer,
                units: metric,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Cylinder 1: Gas mix'), findsNWidgets(2));
      await tester.tap(
        find.descendant(
          of: find.byKey(
            const ValueKey('handSetChoice_cylinder_tank-b_gasMix'),
          ),
          matching: find.text('Replace'),
        ),
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Re-parse'));
      await tester.pumpAndSettle();

      expect(result, [same(second)]);
    });
  });
}

/// A change of a kind a newer version might add.
class _UnknownChange extends HandSetReviewChange {
  @override
  Object? get storedValue => 1;

  @override
  Object? get parsedValue => 2;
}
