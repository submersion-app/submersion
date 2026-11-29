import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/media/presentation/widgets/perdix_overlay/perdix_face.dart';
import 'package:submersion/features/media/presentation/widgets/perdix_overlay/perdix_face_resolver.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

Widget host(PerdixFace face) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: Center(child: face)),
);

Color? textColor(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style?.color;

void main() {
  const settings = AppSettings();

  testWidgets('renders full three-row face', (tester) async {
    const data = PerdixFaceData(
      diveTimeSeconds: 1935, // 32:15
      depthMeters: 18.4,
      runningMaxDepthMeters: 24.1,
      ndlSeconds: 24 * 60,
      temperatureCelsius: 22.0,
      gasLabel: 'Air',
      tankPressureBar: 142.0,
      cnsPercent: 8.0,
      ppO2Bar: 0.85,
    );
    await tester.pumpWidget(
      host(const PerdixFace(data: data, settings: settings)),
    );
    expect(find.text('DEPTH'), findsOneWidget);
    expect(find.text('18.4m'), findsOneWidget);
    expect(find.text('NDL'), findsOneWidget);
    expect(find.text('24'), findsOneWidget); // NDL minutes
    expect(find.text('TIME'), findsOneWidget);
    expect(find.text('32:15'), findsOneWidget);
    expect(find.text('MAX'), findsOneWidget);
    expect(find.text('24.1m'), findsOneWidget);
    expect(find.text('TEMP'), findsOneWidget);
    expect(find.text('GAS'), findsOneWidget);
    expect(find.text('Air'), findsOneWidget);
    expect(find.text('CYL'), findsOneWidget);
    expect(find.text('142 bar'), findsOneWidget);
    expect(find.text('CNS'), findsOneWidget);
    expect(find.text('8%'), findsOneWidget);
    expect(find.text('PPO2'), findsOneWidget);
    expect(find.text('0.85'), findsOneWidget);
  });

  testWidgets('third row collapses when tank/cns/ppO2/gas all absent', (
    tester,
  ) async {
    const data = PerdixFaceData(
      diveTimeSeconds: 600,
      depthMeters: 10.0,
      runningMaxDepthMeters: 12.0,
      ndlSeconds: 1800,
      temperatureCelsius: 24.0,
    );
    await tester.pumpWidget(
      host(const PerdixFace(data: data, settings: settings)),
    );
    expect(find.text('CYL'), findsNothing);
    expect(find.text('CNS'), findsNothing);
    expect(find.text('PPO2'), findsNothing);
    expect(find.text('GAS'), findsNothing);
    expect(find.text('MAX'), findsOneWidget);
    expect(find.text('TEMP'), findsOneWidget);
  });

  group('active cylinder with no reading (#4006)', () {
    PerdixFaceData faceData({
      double? tankPressureBar,
      bool tankPressureMissing = false,
    }) => PerdixFaceData(
      diveTimeSeconds: 600,
      depthMeters: 10.0,
      tankPressureBar: tankPressureBar,
      tankPressureMissing: tankPressureMissing,
      cnsPercent: 8.0,
      ppO2Bar: 0.85,
    );

    testWidgets('keeps the TANK cell with no value in it', (tester) async {
      await tester.pumpWidget(
        host(
          PerdixFace(
            data: faceData(tankPressureMissing: true),
            settings: settings,
          ),
        ),
      );

      expect(find.text('CYL'), findsOneWidget);
      expect(find.text('--'), findsOneWidget);
    });

    testWidgets('leaves the cells beside it where they were', (tester) async {
      await tester.pumpWidget(
        host(
          PerdixFace(
            data: faceData(tankPressureBar: 150.0),
            settings: settings,
          ),
        ),
      );
      final cnsWithReading = tester.getTopLeft(find.text('CNS'));
      final ppO2WithReading = tester.getTopLeft(find.text('PPO2'));

      await tester.pumpWidget(
        host(
          PerdixFace(
            data: faceData(tankPressureMissing: true),
            settings: settings,
          ),
        ),
      );

      expect(tester.getTopLeft(find.text('CNS')), cnsWithReading);
      expect(tester.getTopLeft(find.text('PPO2')), ppO2WithReading);
    });
  });

  testWidgets('deco swap: NDL cell becomes STOP, MAX becomes TTS', (
    tester,
  ) async {
    const data = PerdixFaceData(
      diveTimeSeconds: 2400,
      depthMeters: 21.0,
      runningMaxDepthMeters: 45.0,
      ceilingMeters: 5.2, // rounds UP to 6 m stop
      ttsSeconds: 14 * 60,
      inDeco: true,
    );
    await tester.pumpWidget(
      host(const PerdixFace(data: data, settings: settings)),
    );
    expect(find.text('STOP'), findsOneWidget);
    expect(find.text('NDL'), findsNothing);
    expect(find.text('6m'), findsOneWidget);
    expect(find.text('TTS'), findsOneWidget);
    expect(find.text('MAX'), findsNothing);
    expect(find.text('14'), findsOneWidget); // TTS minutes
  });

  testWidgets('NDL color thresholds', (tester) async {
    PerdixFaceData ndl(int seconds) => PerdixFaceData(
      diveTimeSeconds: 0,
      depthMeters: 18.0,
      ndlSeconds: seconds,
    );
    await tester.pumpWidget(
      host(PerdixFace(data: ndl(6 * 60), settings: settings)),
    );
    expect(textColor(tester, '6'), PerdixFace.perdixGreen);
    await tester.pumpWidget(
      host(PerdixFace(data: ndl(4 * 60), settings: settings)),
    );
    expect(textColor(tester, '4'), PerdixFace.perdixYellow);
    await tester.pumpWidget(host(PerdixFace(data: ndl(0), settings: settings)));
    expect(textColor(tester, '0'), PerdixFace.perdixRed);
  });

  testWidgets('ppO2 color thresholds', (tester) async {
    PerdixFaceData ppo2(double v) =>
        PerdixFaceData(diveTimeSeconds: 0, depthMeters: 18.0, ppO2Bar: v);
    await tester.pumpWidget(
      host(PerdixFace(data: ppo2(1.2), settings: settings)),
    );
    expect(textColor(tester, '1.20'), Colors.white);
    await tester.pumpWidget(
      host(PerdixFace(data: ppo2(1.45), settings: settings)),
    );
    expect(textColor(tester, '1.45'), PerdixFace.perdixYellow);
    await tester.pumpWidget(
      host(PerdixFace(data: ppo2(1.65), settings: settings)),
    );
    expect(textColor(tester, '1.65'), PerdixFace.perdixRed);
  });

  testWidgets('imperial units respected, including 10 ft stop rounding', (
    tester,
  ) async {
    const imperial = AppSettings(
      depthUnit: DepthUnit.feet,
      temperatureUnit: TemperatureUnit.fahrenheit,
      pressureUnit: PressureUnit.psi,
    );
    const units = UnitFormatter(imperial);
    const data = PerdixFaceData(
      diveTimeSeconds: 60,
      depthMeters: 18.4,
      runningMaxDepthMeters: 24.1,
      temperatureCelsius: 22.0,
      tankPressureBar: 142.0,
    );
    await tester.pumpWidget(
      host(const PerdixFace(data: data, settings: imperial)),
    );
    expect(find.text(units.formatDepth(18.4)), findsOneWidget);
    expect(find.text(units.formatTemperature(22.0)), findsOneWidget);
    expect(find.text(units.formatPressure(142.0)), findsOneWidget);

    // Deco stop rounding in imperial: 5.2 m ceiling = 17.1 ft -> next 10 ft
    // stop is 20 ft.
    const deco = PerdixFaceData(
      diveTimeSeconds: 60,
      depthMeters: 21.0,
      ceilingMeters: 5.2,
      ttsSeconds: 600,
      inDeco: true,
    );
    await tester.pumpWidget(
      host(const PerdixFace(data: deco, settings: imperial)),
    );
    expect(find.text('20ft'), findsOneWidget);
  });

  group('compact face (#5142)', () {
    const reef = PerdixFaceData(
      diveTimeSeconds: 2050, // 34:10
      depthMeters: 18.4,
      runningMaxDepthMeters: 24.1,
      ndlSeconds: 22 * 60,
      temperatureCelsius: 14,
      gasLabel: 'EAN32',
      tankPressureBar: 142,
      cnsPercent: 12,
      ppO2Bar: 0.89,
    );
    const deepDeco = PerdixFaceData(
      diveTimeSeconds: 6330, // 105:30
      depthMeters: 61.3, // 201.1 ft
      runningMaxDepthMeters: 72.4,
      ceilingMeters: 20.5,
      ttsSeconds: 98 * 60,
      temperatureCelsius: 9,
      gasLabel: 'Tx 15/55',
      tankPressureBar: 182,
      cnsPercent: 64,
      ppO2Bar: 1.23,
      inDeco: true,
    );
    final imperial = settings.copyWith(
      depthUnit: DepthUnit.feet,
      pressureUnit: PressureUnit.psi,
      temperatureUnit: TemperatureUnit.fahrenheit,
    );

    Text textOf(WidgetTester tester, String text) =>
        tester.widget<Text>(find.text(text));

    testWidgets('face is 248 wide', (tester) async {
      await tester.pumpWidget(
        host(const PerdixFace(data: reef, settings: settings)),
      );
      expect(tester.getSize(find.byType(PerdixFace)).width, 248);
    });

    testWidgets('deep imperial deco values stay on one line', (tester) async {
      await tester.pumpWidget(
        host(PerdixFace(data: deepDeco, settings: imperial)),
      );
      expect(tester.takeException(), isNull);
      for (final value in ['201.1ft', '105:30', '70ft']) {
        expect(textOf(tester, value).maxLines, 1, reason: value);
        expect(
          find.ancestor(of: find.text(value), matching: find.byType(FittedBox)),
          findsOneWidget,
          reason: value,
        );
      }
    });

    testWidgets('unit is drawn smaller than the number', (tester) async {
      await tester.pumpWidget(
        host(const PerdixFace(data: reef, settings: settings)),
      );
      final text = textOf(tester, '18.4m');
      final unit = (text.textSpan! as TextSpan).children!
          .cast<TextSpan>()
          .singleWhere((span) => span.text == 'm');
      expect(unit.style!.fontSize, lessThan(text.style!.fontSize!));
    });

    testWidgets('values use tabular figures and no monospace family', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(const PerdixFace(data: reef, settings: settings)),
      );
      final style = textOf(tester, '34:10').style!;
      expect(style.fontFeatures, contains(const FontFeature.tabularFigures()));
      expect(style.fontFamily, isNot('monospace'));
    });

    testWidgets('columns are separated by a gap', (tester) async {
      await tester.pumpWidget(
        host(const PerdixFace(data: reef, settings: settings)),
      );
      final gap =
          tester.getRect(find.text('NDL')).left -
          tester.getRect(find.text('18.4m')).right;
      expect(gap, greaterThanOrEqualTo(8));
    });

    testWidgets('panel has a hairline border', (tester) async {
      await tester.pumpWidget(
        host(const PerdixFace(data: reef, settings: settings)),
      );
      final panel = tester.widget<Container>(
        find
            .descendant(
              of: find.byType(PerdixFace),
              matching: find.byType(Container),
            )
            .first,
      );
      expect((panel.decoration! as BoxDecoration).border, isNotNull);
    });
  });

  group('cylinder row (#5142)', () {
    PerdixFaceData withCylinders(List<PerdixCylinderReading> cylinders) =>
        PerdixFaceData(
          diveTimeSeconds: 2050,
          depthMeters: 18.4,
          ndlSeconds: 22 * 60,
          gasLabel: 'EAN32',
          tankPressureBar: 142,
          cnsPercent: 12,
          ppO2Bar: 0.89,
          cylinders: cylinders,
        );
    const left = PerdixCylinderReading(
      tankId: 'l',
      kind: PerdixCylinderKind.left,
      pressureBar: 142,
      isActive: true,
    );
    const right = PerdixCylinderReading(
      tankId: 'r',
      kind: PerdixCylinderKind.right,
      pressureBar: 156,
    );

    testWidgets('two cylinders: heading and labelled cells, no CYL cell', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          PerdixFace(data: withCylinders([left, right]), settings: settings),
        ),
      );
      expect(find.byKey(PerdixFace.cylinderHeadingKey), findsOneWidget);
      expect(find.text('CYLINDERS'), findsOneWidget);
      expect(find.text('LEFT'), findsOneWidget);
      expect(find.text('RIGHT'), findsOneWidget);
      expect(find.text('142 bar'), findsOneWidget);
      expect(find.text('156 bar'), findsOneWidget);
      expect(find.text('CYL'), findsNothing);
    });

    testWidgets('active label is inverted, others dimmed', (tester) async {
      await tester.pumpWidget(
        host(
          PerdixFace(data: withCylinders([left, right]), settings: settings),
        ),
      );
      expect(textColor(tester, 'LEFT'), Colors.black);
      expect(
        find.ancestor(
          of: find.text('LEFT'),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Container &&
                (w.decoration as BoxDecoration?)?.color ==
                    PerdixFace.perdixCyan,
          ),
        ),
        findsOneWidget,
      );
      expect(textColor(tester, 'RIGHT'), PerdixFace.perdixCyan);
      expect(textColor(tester, '142 bar'), Colors.white);
      expect(textColor(tester, '156 bar')!.a, lessThan(1));
    });

    testWidgets('breathed cylinder is announced as selected', (tester) async {
      await tester.pumpWidget(
        host(
          PerdixFace(data: withCylinders([left, right]), settings: settings),
        ),
      );
      Finder selectedAbove(String text) => find.ancestor(
        of: find.text(text),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.selected == true,
        ),
      );
      expect(selectedAbove('LEFT'), findsOneWidget);
      expect(selectedAbove('RIGHT'), findsNothing);
    });

    testWidgets('no active cylinder: all values full white', (tester) async {
      await tester.pumpWidget(
        host(
          PerdixFace(
            data: withCylinders([
              const PerdixCylinderReading(
                tankId: 'l',
                kind: PerdixCylinderKind.left,
                pressureBar: 142,
              ),
              right,
            ]),
            settings: settings,
          ),
        ),
      );
      expect(textColor(tester, '142 bar'), Colors.white);
      expect(textColor(tester, '156 bar'), Colors.white);
    });

    testWidgets('labels: duplicate number, CCR roles, unknown', (tester) async {
      await tester.pumpWidget(
        host(
          PerdixFace(
            data: withCylinders(const [
              PerdixCylinderReading(
                tankId: 'a',
                kind: PerdixCylinderKind.gas,
                gasLabel: 'EAN50',
                duplicateNumber: 2,
                pressureBar: 200,
              ),
              PerdixCylinderReading(
                tankId: 'o',
                kind: PerdixCylinderKind.oxygen,
                pressureBar: 190,
              ),
              PerdixCylinderReading(
                tankId: 'd',
                kind: PerdixCylinderKind.diluent,
                pressureBar: 180,
              ),
              PerdixCylinderReading(
                tankId: 'x',
                kind: PerdixCylinderKind.unknown,
                pressureBar: 170,
              ),
            ]),
            settings: settings,
          ),
        ),
      );
      expect(find.text('EAN50 2'), findsOneWidget);
      expect(find.text('O2'), findsOneWidget);
      expect(find.text('DIL'), findsOneWidget);
      expect(find.text('CYL'), findsOneWidget);
    });

    testWidgets('missing reading shows --', (tester) async {
      await tester.pumpWidget(
        host(
          PerdixFace(
            data: withCylinders([
              left,
              const PerdixCylinderReading(
                tankId: 'r',
                kind: PerdixCylinderKind.right,
              ),
            ]),
            settings: settings,
          ),
        ),
      );
      expect(find.text('--'), findsOneWidget);
    });

    testWidgets('four cylinders wrap to a second row', (tester) async {
      await tester.pumpWidget(
        host(
          PerdixFace(
            data: withCylinders([
              left,
              right,
              const PerdixCylinderReading(
                tankId: 'o',
                kind: PerdixCylinderKind.oxygen,
                pressureBar: 190,
              ),
              const PerdixCylinderReading(
                tankId: 'd',
                kind: PerdixCylinderKind.diluent,
                pressureBar: 180,
              ),
            ]),
            settings: settings,
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.text('DIL')).top,
        greaterThan(tester.getRect(find.text('LEFT')).top),
      );
      expect(
        tester.getRect(find.text('O2')).top,
        tester.getRect(find.text('LEFT')).top,
      );
    });
  });
}
