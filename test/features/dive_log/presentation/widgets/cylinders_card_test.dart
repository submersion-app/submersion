import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/gas_consumption_display.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/icons/submersion_icons.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/cylinder_sac.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/data/services/gas_analysis_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_analysis_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/gas_switch_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/cylinders_card.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dot_joined_wrap.dart';
import 'package:submersion/features/dive_log/presentation/widgets/field_attribution_badge.dart';
import 'package:submersion/features/dive_log/presentation/widgets/tank_figure.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_observation_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/observation_status_chip.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/transmitters/domain/entities/transmitter.dart';
import 'package:submersion/features/transmitters/presentation/providers/transmitter_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_cylinder_providers.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';

import '../../../../helpers/test_app.dart';
import '../../../../helpers/info_sheets.dart';
import 'dive_card_scope.dart';

const _settings = AppSettings();
const _units = UnitFormatter(_settings);

DiveTank _makeTank({
  String id = 'tank-1',
  String? name,
  double? volume = 11.1,
  double? startPressure = 200,
  double? endPressure = 50,
  GasMix gasMix = const GasMix(o2: 32),
  String? computerId,
  String? transmitterSerial,
  String? equipmentId,
  TankRole role = TankRole.backGas,
  TankRoleSource? roleSource,
}) {
  return DiveTank(
    id: id,
    name: name,
    volume: volume,
    startPressure: startPressure,
    endPressure: endPressure,
    gasMix: gasMix,
    computerId: computerId,
    transmitterSerial: transmitterSerial,
    equipmentId: equipmentId,
    role: role,
    roleSource: roleSource,
  );
}

Dive _makeDive(List<DiveTank> tanks) {
  return Dive(
    id: 'dive-1',
    diveNumber: 1,
    dateTime: DateTime(2026, 6, 1, 10, 0),
    maxDepth: 30.0,
    avgDepth: 18.0,
    bottomTime: const Duration(minutes: 45),
    tanks: tanks,
  );
}

CylinderSac _makeSac({
  String tankId = 'tank-1',
  double? sacRate = 2.0,
  double? tankVolume = 11.1,
  double? startPressure = 200,
  double? endPressure = 50,
}) {
  return CylinderSac(
    tankId: tankId,
    gasMix: const GasMix(o2: 32),
    role: TankRole.backGas,
    tankVolume: tankVolume,
    sacRate: sacRate,
    startPressure: startPressure,
    endPressure: endPressure,
  );
}

DiveDataSource _makeSource({
  required String id,
  String? computerId,
  bool isPrimary = false,
  String? computerModel,
}) {
  final now = DateTime(2026, 6, 1, 10, 0);
  return DiveDataSource(
    id: id,
    diveId: 'dive-1',
    computerId: computerId,
    isPrimary: isPrimary,
    computerModel: computerModel,
    entryTime: now,
    exitTime: now.add(const Duration(minutes: 45)),
    importedAt: now,
    createdAt: now,
  );
}

Widget _buildCard({
  required Dive dive,
  List<CylinderSac> cylinderSacs = const [],
  List<DiveDataSource> dataSources = const [],
  Map<String, List<TankPressurePoint>> tankPressures = const {},
  UnitFormatter units = _units,
  AppSettings settings = _settings,
  GasConsumptionDisplay display = GasConsumptionDisplay.sac,
  VisualDensity? visualDensity,
  List<Transmitter> registry = const [],
  List<dynamic> extraOverrides = const [],
  Locale? locale,
  bool unlocked = false,
}) {
  final card = onDivePage(
    CylindersCard(
      dive: dive,
      units: units,
      settings: settings,
      display: display,
    ),
    unlocked: unlocked ? dive : null,
  );
  final body = SingleChildScrollView(
    child: visualDensity == null
        ? card
        : Theme(
            data: ThemeData(visualDensity: visualDensity),
            child: card,
          ),
  );
  // A router host: the Assign chip pushes the transmitter editor.
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => Scaffold(body: body),
      ),
      GoRoute(
        path: '/transmitters/new',
        builder: (context, state) => Scaffold(
          body: Text(
            'NEW_PAGE ${state.uri.queryParameters['serial']} '
            '${state.uri.queryParameters['dive']}',
          ),
        ),
      ),
    ],
  );
  return testAppRouter(
    router: router,
    // English unless a test asks otherwise: the titles asserted are, and the
    // host's own locale must not decide them.
    locale: locale ?? const Locale('en'),
    overrides: [
      cylinderSacProvider.overrideWith((ref, id) async => cylinderSacs),
      tankPressuresProvider.overrideWith((ref, id) async => tankPressures),
      diveDataSourcesProvider.overrideWith((ref, id) async => dataSources),
      transmittersProvider.overrideWith((ref) async => registry),
      gasSwitchesProvider.overrideWith((ref, id) async => []),
      ...extraOverrides,
    ],
  );
}

void main() {
  group('CylindersCard', () {
    testWidgets('draws a tank figure beside the size, gas and details', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildCard(dive: _makeDive([_makeTank()]), cylinderSacs: [_makeSac()]),
      );
      await tester.pumpAndSettle();

      expect(find.text('Cylinders'), findsOneWidget);
      // The figure replaced the table, so there are no column headers.
      for (final header in ['Tank', 'Gas', 'Start', 'End', 'Used']) {
        expect(find.text(header), findsNothing);
      }
      expect(find.byType(TankFigure), findsOneWidget);
      // An unnamed tank without a preset leads with its volume.
      expect(find.text('11.1 L'), findsOneWidget);
      expect(find.text('EAN32'), findsOneWidget);
      expect(find.text('Start 200 bar'), findsOneWidget);
      expect(find.text('End 50 bar'), findsOneWidget);
      expect(find.text('Used 150 bar'), findsOneWidget);
      // The name and gas sit beside the figure, not under it.
      expect(
        tester.getTopLeft(find.text('11.1 L')).dx,
        greaterThan(tester.getTopRight(find.byType(TankFigure)).dx),
      );
      expect(find.text('MOD 33m'), findsOneWidget);
      expect(find.textContaining('MND '), findsOneWidget);
    });

    testWidgets('the working ppO2 behind MOD is said once, under the table', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([
            _makeTank(),
            _makeTank(id: 'tank-2', gasMix: const GasMix(o2: 50)),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('MOD at ppO₂ 1.4'), findsOneWidget);
      expect(find.textContaining('(ppO₂'), findsNothing);
    });

    testWidgets('MOD and its note follow the working ppO2 setting', (
      tester,
    ) async {
      // EAN32 at ppO2 1.4 is 33.75 m; at 1.6 it is 40 m. The label used to
      // say "ppO₂ 1.4" no matter the setting.
      const settings = AppSettings(ppO2MaxWorking: 1.6);
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([_makeTank()]),
          cylinderSacs: [_makeSac()],
          settings: settings,
          units: const UnitFormatter(settings),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('MOD 40m'), findsOneWidget);
      expect(find.text('MOD at ppO₂ 1.6'), findsOneWidget);
      expect(find.textContaining('ppO₂ 1.4'), findsNothing);
    });

    testWidgets('a deco tank takes the deco limit, and the note says both '
        '(issue #3752)', (tester) async {
      // EAN32 at the bottom 1.4 is 33.75 m; EAN50 at the deco 1.6 is 22 m.
      // Both used to be taken at 1.4, which put the EAN50 at 18 m.
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([
            _makeTank(),
            _makeTank(
              id: 'tank-2',
              gasMix: const GasMix(o2: 50),
              role: TankRole.deco,
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('MOD 33m'), findsOneWidget);
      expect(find.text('MOD 22m'), findsOneWidget);
      expect(find.text('MOD 18m'), findsNothing);
      expect(
        find.text('MOD at ppO₂ 1.4 (bottom limit), 1.6 (deco limit)'),
        findsOneWidget,
      );
    });

    testWidgets('a diluent takes the Dil MOD limit on a CCR dive (#3752)', (
      tester,
    ) async {
      // Air at the Dil MOD 1.2 is 47.1 m; at the bottom 1.4 it is 56.7 m.
      const settings = AppSettings(ccrDiluentModPpO2: 1.2);
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([
            _makeTank(gasMix: const GasMix(o2: 21), role: TankRole.diluent),
          ]).copyWith(diveMode: DiveMode.ccr),
          settings: settings,
          units: const UnitFormatter(settings),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('MOD 47m'), findsOneWidget);
      // One limit in use: the note names its value alone, as before.
      expect(find.text('MOD at ppO₂ 1.2'), findsOneWidget);
    });

    testWidgets('a diluent left on an open-circuit dive takes the bottom '
        'limit (#3752)', (tester) async {
      const settings = AppSettings(ccrDiluentModPpO2: 1.2);
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([
            _makeTank(gasMix: const GasMix(o2: 21), role: TankRole.diluent),
          ]),
          settings: settings,
          units: const UnitFormatter(settings),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('MOD 56m'), findsOneWidget);
      expect(find.text('MOD at ppO₂ 1.4'), findsOneWidget);
    });

    testWidgets('limits that share a value are named once, by value (#3752)', (
      tester,
    ) async {
      // The CCR loop: diluent at the Dil MOD 1.6, oxygen at the deco 1.6.
      // Two limits, one ppO2, so the note says only the ppO2.
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([
            _makeTank(gasMix: const GasMix(o2: 21), role: TankRole.diluent),
            _makeTank(
              id: 'tank-2',
              gasMix: const GasMix(o2: 100),
              role: TankRole.oxygenSupply,
            ),
          ]).copyWith(diveMode: DiveMode.ccr),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('MOD at ppO₂ 1.6'), findsOneWidget);
    });

    testWidgets('the note names every limit a CCR dive uses, bottom first '
        '(#3752)', (tester) async {
      // Diluent air at the Dil MOD 1.2, an EAN50 bailout at the deco 1.6,
      // an air bailout at the bottom 1.4.
      const settings = AppSettings(ccrDiluentModPpO2: 1.2);
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([
            _makeTank(gasMix: const GasMix(o2: 21), role: TankRole.diluent),
            _makeTank(
              id: 'tank-2',
              gasMix: const GasMix(o2: 50),
              role: TankRole.bailout,
            ),
            _makeTank(
              id: 'tank-3',
              gasMix: const GasMix(o2: 21),
              role: TankRole.bailout,
            ),
          ]).copyWith(diveMode: DiveMode.ccr),
          settings: settings,
          units: const UnitFormatter(settings),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'MOD at ppO₂ 1.4 (bottom limit), 1.6 (deco limit), 1.2 (Dil MOD)',
        ),
        findsOneWidget,
      );
    });

    testWidgets('limits that round to one shown value read as one (#3752)', (
      tester,
    ) async {
      // 1.42 and 1.4 both show as 1.4; "1.4 (bottom limit), 1.4 (deco
      // limit)" would say nothing the plain note does not.
      const settings = AppSettings(ppO2MaxWorking: 1.42, ppO2MaxDeco: 1.4);
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([
            _makeTank(),
            _makeTank(
              id: 'tank-2',
              gasMix: const GasMix(o2: 50),
              role: TankRole.deco,
            ),
          ]),
          settings: settings,
          units: const UnitFormatter(settings),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('MOD at ppO₂ 1.4'), findsOneWidget);
    });

    testWidgets('the MOD note stands apart from the last row (#3752)', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildCard(dive: _makeDive([_makeTank()]), cylinderSacs: [_makeSac()]),
      );
      await tester.pumpAndSettle();

      final lastDetail = tester.getBottomLeft(find.text('MOD 33m')).dy;
      final note = tester.getTopLeft(find.text('MOD at ppO₂ 1.4')).dy;
      // A rule closes the table, and the note sits clear of it: it reads as
      // a note on the card, not as one more detail of the last cylinder.
      final rules = tester
          .widgetList<Divider>(find.byType(Divider))
          .map((d) => tester.getTopLeft(find.byWidget(d)).dy)
          .where((y) => y > lastDetail && y < note);
      expect(rules, hasLength(1));
      expect(note - rules.single, greaterThanOrEqualTo(12));
    });

    testWidgets('MOD is rounded down, never up (issue #2342)', (tester) async {
      // EAN32 at ppO2 1.4 is 33.75 m. Rounded to nearest it showed as 34 m,
      // deeper than the gas may be taken.
      await tester.pumpWidget(
        _buildCard(dive: _makeDive([_makeTank()]), cylinderSacs: [_makeSac()]),
      );
      await tester.pumpAndSettle();

      expect(find.text('MOD 33m'), findsOneWidget);
      expect(find.text('MOD 34m'), findsNothing);
    });

    testWidgets('shows the SAC rate and the gas used on a single-tank dive', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildCard(dive: _makeDive([_makeTank()]), cylinderSacs: [_makeSac()]),
      );
      await tester.pumpAndSettle();

      // sacRate 2.0 bar/min, SAC lane, metric.
      expect(find.text('SAC 2.0 bar/min'), findsOneWidget);
      // gasUsedLiters = (200 - 50) * 11.1 = 1665 L, the volume behind the
      // Used column's pressure drop.
      expect(find.text('Gas used 1665 L'), findsOneWidget);
    });

    testWidgets('a named tank keeps its size and role under the name', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([
            _makeTank(),
            const DiveTank(
              id: 'tank-2',
              name: 'Left stage',
              presetName: 'al40',
              volume: 5.7,
              gasMix: GasMix(o2: 50),
              role: TankRole.deco,
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Left stage'), findsOneWidget);
      expect(find.text('AL40'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('tank-role-tank-2')),
          matching: find.text('Deco'),
        ),
        findsOneWidget,
      );
      // Above the size and role, not beside them.
      expect(
        tester.getTopLeft(find.text('AL40')).dy,
        greaterThan(tester.getBottomLeft(find.text('Left stage')).dy - 1),
      );
    });

    testWidgets('a number title that says the role shows no role line', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([
            const DiveTank(id: 'tank-1', name: 'Cylinder 2'),
            const DiveTank(id: 'tank-2', order: 1),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Back Gas 2'), findsOneWidget);
      expect(find.byKey(const Key('tank-role-tank-2')), findsNothing);
    });

    testWidgets('an unnamed tank goes by its role, its size under it', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([
            const DiveTank(
              id: 'tank-1',
              presetName: 'al80',
              volume: 11.1,
              role: TankRole.sidemountLeft,
            ),
            const DiveTank(
              id: 'tank-2',
              presetName: 'al80',
              volume: 11.1,
              role: TankRole.sidemountRight,
              order: 1,
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      // The role is the title, said once, with no role line repeating it.
      expect(find.text('Sidemount Left'), findsOneWidget);
      expect(find.text('Sidemount Right'), findsOneWidget);
      expect(find.byKey(const Key('tank-role-tank-1')), findsNothing);
      expect(find.text('AL80'), findsNWidgets(2));
    });

    testWidgets('a tank with neither a name nor a size is numbered', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildCard(dive: _makeDive([_makeTank(volume: null)])),
      );
      await tester.pumpAndSettle();

      expect(find.text('Cylinder 1'), findsOneWidget);
    });

    testWidgets('every tank gets its own figure', (tester) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([
            _makeTank(),
            _makeTank(
              id: 'tank-2',
              name: 'A much longer stage bottle name',
              startPressure: 210,
              endPressure: 120,
              gasMix: const GasMix(o2: 21, he: 35),
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(TankFigure), findsNWidgets(2));
      expect(find.text('Used 150 bar'), findsOneWidget);
      expect(find.text('Used 90 bar'), findsOneWidget);
    });

    testWidgets('a missing pressure shows a placeholder and no used label', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([_makeTank(startPressure: null, endPressure: null)]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Start --'), findsOneWidget);
      expect(find.text('End --'), findsOneWidget);
      expect(find.textContaining('Used'), findsNothing);
      final figure = tester.widget<TankFigure>(find.byType(TankFigure));
      expect(figure.levels.hasFill, isFalse);
    });

    testWidgets('an end above the start shows both and no used label', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([_makeTank(startPressure: 100, endPressure: 150)]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Start 100 bar'), findsOneWidget);
      expect(find.text('End 150 bar'), findsOneWidget);
      expect(find.textContaining('Used'), findsNothing);
      final figure = tester.widget<TankFigure>(find.byType(TankFigure));
      expect(figure.levels.hasFill, isFalse);
    });

    testWidgets('a negative pressure reads as missing, with no used label', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([_makeTank(startPressure: 100, endPressure: -10)]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Start 100 bar'), findsOneWidget);
      expect(find.text('End --'), findsOneWidget);
      expect(find.textContaining('-10'), findsNothing);
      expect(find.textContaining('Used'), findsNothing);
      final figure = tester.widget<TankFigure>(find.byType(TankFigure));
      expect(figure.markEnd, isFalse);
    });

    testWidgets('full height is the preset rated pressure when the tank has '
        'none of its own', (tester) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([
            const DiveTank(
              id: 'tank-1',
              presetName: 'al80',
              startPressure: 190,
              endPressure: 60,
              gasMix: GasMix(o2: 32),
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      final figure = tester.widget<TankFigure>(find.byType(TankFigure));
      // A short fill: the figure is not full at the start.
      expect(figure.levels.start, closeTo(190 / 206.843, 1e-9));
      expect(figure.levels.end, closeTo(60 / 206.843, 1e-9));
      // The preset's volume sizes the figure.
      expect(figure.volumeLiters, 11.1);
    });

    testWidgets('a zero rated pressure or volume falls back to the preset', (
      tester,
    ) async {
      // Zero is "not recorded", not a rating; the preset still knows it.
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([
            const DiveTank(
              id: 'tank-1',
              presetName: 'al80',
              workingPressure: 0,
              volume: 0,
              startPressure: 190,
              endPressure: 60,
              gasMix: GasMix(o2: 32),
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      final figure = tester.widget<TankFigure>(find.byType(TankFigure));
      expect(figure.levels.start, closeTo(190 / 206.843, 1e-9));
      expect(figure.volumeLiters, 11.1);
    });

    testWidgets('a tank rated pressure wins over its preset', (tester) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([
            const DiveTank(
              id: 'tank-1',
              presetName: 'al80',
              workingPressure: 232,
              startPressure: 200,
              endPressure: 60,
              gasMix: GasMix(o2: 32),
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      final figure = tester.widget<TankFigure>(find.byType(TankFigure));
      expect(figure.levels.start, closeTo(200 / 232, 1e-9));
    });

    testWidgets('a tank carried but not breathed used 0, not unknown', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([_makeTank(startPressure: 200, endPressure: 200)]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Used 0 bar'), findsOneWidget);
      expect(find.textContaining('--'), findsNothing);
    });

    testWidgets('the figure reads out the three pressures with their unit', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(_buildCard(dive: _makeDive([_makeTank()])));
      await tester.pumpAndSettle();

      expect(
        find.bySemanticsLabel('Start 200 bar, End 50 bar, Used 150 bar'),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('the tank name and gas are read out', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(_buildCard(dive: _makeDive([_makeTank()])));
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel(RegExp(r'11\.1 L')), findsOneWidget);
      // The pill keeps its context, so several mixes are not bare names.
      expect(find.bySemanticsLabel('Gas EAN32'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('the dots between detail items are not read out', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _buildCard(dive: _makeDive([_makeTank()]), cylinderSacs: [_makeSac()]),
      );
      await tester.pumpAndSettle();

      // The dots are drawn between the items...
      expect(
        tester
            .renderObjectList<RenderDotJoinedWrap>(find.byType(DotJoinedWrap))
            .expand((wrap) => wrap.separatorRects),
        isNotEmpty,
      );
      // ...but no semantics node carries one.
      expect(find.bySemanticsLabel(RegExp('·')), findsNothing);
      // The items themselves are still read.
      expect(find.bySemanticsLabel(RegExp('Gas used 1665 L')), findsWidgets);
      semantics.dispose();
    });

    testWidgets('a missing pressure is read out without a unit', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([_makeTank(startPressure: null, endPressure: null)]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('Start --, End --'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'-- bar')), findsNothing);
      semantics.dispose();
    });

    testWidgets('a linked cylinder whose item does not resolve keeps its SAC '
        'block', (tester) async {
      // Only the check-in chip depends on the linked item; while it loads,
      // or for a link to an item this device no longer has, the SAC block
      // must still show.
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([_makeTank(equipmentId: 'gone')]),
          cylinderSacs: [_makeSac()],
          extraOverrides: [
            equipmentItemProvider('gone').overrideWith((ref) async => null),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SAC 2.0 bar/min'), findsOneWidget);
    });

    testWidgets('omits the SAC block when SAC is not computable', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([_makeTank(startPressure: null, endPressure: null)]),
          cylinderSacs: [
            _makeSac(sacRate: null, startPressure: null, endPressure: null),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('11.1 L'), findsOneWidget);
      expect(find.textContaining('/min'), findsNothing);
      expect(find.textContaining('Gas used'), findsNothing);
    });

    testWidgets('shows one row with distinct SAC per tank on multi-tank dive', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([
            _makeTank(),
            _makeTank(
              id: 'tank-2',
              name: 'Deco O2',
              volume: 5.7,
              startPressure: 200,
              endPressure: 140,
              gasMix: const GasMix(o2: 100),
            ),
          ]),
          cylinderSacs: [
            _makeSac(),
            _makeSac(
              tankId: 'tank-2',
              sacRate: 1.2,
              tankVolume: 5.7,
              startPressure: 200,
              endPressure: 140,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SAC 2.0 bar/min'), findsOneWidget);
      expect(find.text('SAC 1.2 bar/min'), findsOneWidget);
      expect(find.textContaining('Deco O2'), findsOneWidget);
    });

    testWidgets('formats RMV when the display is rmv', (tester) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([_makeTank()]),
          cylinderSacs: [_makeSac()],
          display: GasConsumptionDisplay.rmv,
        ),
      );
      await tester.pumpAndSettle();

      // sacVolume = 2.0 * 11.1 = 22.2 -> '22.2 L/min'. The standard-atmosphere
      // divisor is gone now that both sides share a 1 bar reference (#828).
      expect(find.text('RMV 22.2 L/min'), findsOneWidget);
      expect(find.textContaining('bar/min'), findsNothing);
    });

    testWidgets('both shows a SAC line and an RMV line', (tester) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([_makeTank()]),
          cylinderSacs: [_makeSac()],
          display: GasConsumptionDisplay.both,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SAC 2.0 bar/min'), findsOneWidget);
      expect(find.text('RMV 22.2 L/min'), findsOneWidget);
    });

    testWidgets('the tank icon stays level with the name on a row with rates', (
      tester,
    ) async {
      // The rates add a detail line under the row, so the row is tall; the
      // icon must stay beside the name rather than centre on the block.
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([_makeTank()]),
          cylinderSacs: [_makeSac()],
          display: GasConsumptionDisplay.both,
        ),
      );
      await tester.pumpAndSettle();

      final iconTop = tester.getTopLeft(
        find.byIcon(SubmersionIcons.tankBackGas),
      );
      final nameTop = tester.getTopLeft(find.text('11.1 L'));
      expect((iconTop.dy - nameTop.dy).abs(), lessThan(8));
    });

    testWidgets('both fits everything at desktop density', (tester) async {
      // Desktop defaults to compact density, which the default widget-test
      // harness never sees. This row carries all of it at once (source
      // badge, both lanes, gas used, check-in button); an overflow anywhere
      // would fail the test through FlutterError.
      final item = EquipmentItem(
        id: 'al80',
        name: 'AL80 #4',
        type: EquipmentType.tank,
        createdAt: DateTime(2026),
      );
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([
            _makeTank(computerId: 'comp-1', equipmentId: 'al80'),
          ]),
          cylinderSacs: [_makeSac()],
          dataSources: [
            _makeSource(
              id: 'src-1',
              computerId: 'comp-1',
              isPrimary: true,
              computerModel: 'Perdix 2',
            ),
            _makeSource(id: 'src-2', computerId: 'comp-2'),
          ],
          display: GasConsumptionDisplay.both,
          visualDensity: VisualDensity.compact,
          extraOverrides: [
            equipmentItemProvider('al80').overrideWith((ref) async => item),
            observationsForDiveProvider(
              'dive-1',
            ).overrideWith((ref) async => const []),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Perdix 2'), findsOneWidget);
      expect(find.text('SAC 2.0 bar/min'), findsOneWidget);
      expect(find.text('RMV 22.2 L/min'), findsOneWidget);
      expect(find.text('Gas used 1665 L'), findsOneWidget);
      expect(find.byType(ObservationStatusChip), findsOneWidget);
    });

    testWidgets('a cylinder two computers recorded shows both, primary first '
        '(#5804)', (tester) async {
      // The Perdix was imported first and owns the cylinder; the Petrel,
      // which shares it, is the primary computer.
      final tank = _makeTank(
        computerId: 'perdix',
      ).copyWith(sharedComputerIds: const ['petrel']);
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([tank]),
          dataSources: [
            _makeSource(
              id: 'src-perdix',
              computerId: 'perdix',
              computerModel: 'Perdix 2',
            ),
            _makeSource(
              id: 'src-petrel',
              computerId: 'petrel',
              isPrimary: true,
              computerModel: 'Petrel 2',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      final badges = tester
          .widgetList<FieldAttributionBadge>(find.byType(FieldAttributionBadge))
          .map((b) => b.sourceName)
          .toList();
      expect(badges, ['Petrel 2', 'Perdix 2']);
    });

    testWidgets('rows from two files that name no computer are badged by '
        'file, as the trip gaps name them (#5804)', (tester) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([
            _makeTank(id: 'tank-a').copyWith(sourceId: 'src-a'),
            _makeTank(id: 'tank-b').copyWith(sourceId: 'src-b'),
            // A cylinder added by hand names no source and stays unbadged.
            _makeTank(id: 'tank-manual'),
          ]),
          dataSources: [
            _makeSource(
              id: 'src-a',
              isPrimary: true,
            ).copyWith(sourceFileName: 'a.uddf'),
            _makeSource(id: 'src-b').copyWith(sourceFileName: 'b.uddf'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      final badges = tester
          .widgetList<FieldAttributionBadge>(find.byType(FieldAttributionBadge))
          .map((b) => b.sourceName)
          .toList();
      expect(badges, ['a.uddf', 'b.uddf']);
    });

    group('on a narrow card', () {
      // A phone, or half of a paired row on a wide pane. The test font sets
      // every glyph a full em wide, so this width exaggerates the squeeze;
      // an overflow anywhere fails the test through FlutterError.
      Future<void> pumpNarrow(
        WidgetTester tester, {
        DiveTank? tank,
        Locale? locale,
        List<DiveDataSource> dataSources = const [],
        List<dynamic> extraOverrides = const [],
      }) async {
        await tester.binding.setSurfaceSize(const Size(340, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          _buildCard(
            dive: _makeDive([tank ?? _makeTank()]),
            cylinderSacs: [_makeSac()],
            dataSources: dataSources,
            display: GasConsumptionDisplay.both,
            // Pinned, so the English finders do not depend on the host.
            locale: locale ?? const Locale('en'),
            extraOverrides: extraOverrides,
          ),
        );
        await tester.pumpAndSettle();
      }

      testWidgets('the figure and both rates fit', (tester) async {
        await pumpNarrow(tester);

        expect(tester.takeException(), isNull);
        expect(find.text('11.1 L'), findsOneWidget);
        expect(find.text('Used 150 bar'), findsOneWidget);
        expect(find.text('SAC 2.0 bar/min'), findsOneWidget);
        expect(find.text('RMV 22.2 L/min'), findsOneWidget);
      });

      testWidgets('the details run under the figure, the menu beside it', (
        tester,
      ) async {
        // Issue #5041: beside the figure, and beside the menu, the details
        // had a column too narrow to read on a phone.
        await pumpNarrow(tester);

        final figure = tester.getRect(find.byType(TankFigure));
        final details = tester.getRect(
          find.ancestor(
            of: find.text('MOD 33m'),
            matching: find.byType(DotJoinedWrap),
          ),
        );
        expect(details.top, greaterThanOrEqualTo(figure.bottom));
        expect(details.left, figure.left);

        // The menu sits under the title, in the room beside the figure.
        final menu = tester.getRect(
          find.byKey(const Key('tank-gear-menu-tank-1')),
        );
        expect(menu.left, greaterThan(figure.right));
        expect(
          menu.top,
          greaterThanOrEqualTo(tester.getBottomLeft(find.text('11.1 L')).dy),
        );
      });

      testWidgets('the longer German labels fit', (tester) async {
        // "Druckverbrauch" is the #935 shape: a translated lane label far
        // wider than the English "SAC".
        await pumpNarrow(tester, locale: const Locale('de'));

        expect(tester.takeException(), isNull);
        expect(find.text('Verbraucht 150 bar'), findsOneWidget);
        expect(find.textContaining('Druckverbrauch '), findsOneWidget);
        expect(find.textContaining('AMV '), findsOneWidget);
      });

      testWidgets('three tanks fit at a large text size', (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 1600));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: _buildCard(
              dive: _makeDive([
                _makeTank(),
                _makeTank(
                  id: 'tank-2',
                  volume: 5.7,
                  startPressure: 207,
                  endPressure: 150,
                  gasMix: const GasMix(o2: 50),
                  role: TankRole.stage,
                ),
                _makeTank(
                  id: 'tank-3',
                  volume: 3,
                  startPressure: 200,
                  endPressure: 195,
                  gasMix: const GasMix(o2: 100),
                  role: TankRole.deco,
                ),
              ]),
              cylinderSacs: [_makeSac()],
              display: GasConsumptionDisplay.both,
              locale: const Locale('en'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(TankFigure), findsNWidgets(3));
        expect(find.text('Used 5 bar'), findsOneWidget);
      });

      testWidgets('three long computer names on one cylinder wrap (#5804)', (
        tester,
      ) async {
        await pumpNarrow(
          tester,
          tank: _makeTank(
            computerId: 'comp-1',
          ).copyWith(sharedComputerIds: const ['comp-2', 'comp-3']),
          dataSources: [
            for (final (i, model) in const [
              'Shearwater Perdix 2 Black',
              'Shearwater Petrel 3 (backup)',
              'Garmin Descent Mk3i 51mm',
            ].indexed)
              _makeSource(
                id: 'src-$i',
                computerId: 'comp-${i + 1}',
                isPrimary: i == 0,
                computerModel: model,
              ),
          ],
        );

        expect(tester.takeException(), isNull);
        expect(find.byType(FieldAttributionBadge), findsNWidgets(3));
      });

      testWidgets('a transmitter, source badge and check-in fit together', (
        tester,
      ) async {
        // The old row overflowed by 20px here: the serial and its Assign
        // chip sat in a Row beside the check-in button.
        final item = EquipmentItem(
          id: 'al80',
          name: 'AL80 #4',
          type: EquipmentType.tank,
          createdAt: DateTime(2026),
        );
        await pumpNarrow(
          tester,
          tank: _makeTank(
            equipmentId: 'al80',
            transmitterSerial: '812345',
            computerId: 'comp-1',
          ),
          dataSources: [
            _makeSource(
              id: 'src-1',
              computerId: 'comp-1',
              isPrimary: true,
              computerModel: 'Perdix 2',
            ),
            _makeSource(id: 'src-2', computerId: 'comp-2'),
          ],
          extraOverrides: [
            equipmentItemProvider('al80').overrideWith((ref) async => item),
            observationsForDiveProvider(
              'dive-1',
            ).overrideWith((ref) async => const []),
          ],
        );

        expect(tester.takeException(), isNull);
        expect(find.byType(ObservationStatusChip), findsOneWidget);
        expect(find.text('Perdix 2'), findsOneWidget);
        expect(find.text('Transmitter 812345'), findsOneWidget);
        expect(find.text('Assign transmitter'), findsOneWidget);
      });
    });

    testWidgets('both omits the RMV line for a cylinder without a volume', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([_makeTank(volume: null)]),
          cylinderSacs: [_makeSac(tankVolume: null)],
          display: GasConsumptionDisplay.both,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SAC 2.0 bar/min'), findsOneWidget);
      expect(find.textContaining('RMV'), findsNothing);
    });

    testWidgets('formats pressures and SAC in imperial units', (tester) async {
      const imperialSettings = AppSettings(
        pressureUnit: PressureUnit.psi,
        volumeUnit: VolumeUnit.cubicFeet,
        depthUnit: DepthUnit.feet,
      );
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([_makeTank()]),
          cylinderSacs: [_makeSac()],
          units: const UnitFormatter(imperialSettings),
          settings: imperialSettings,
        ),
      );
      await tester.pumpAndSettle();

      // 2.0 bar/min * 14.5038 = 29.0076 -> '29 psi/min' (no decimal for psi).
      expect(find.text('SAC 29 psi/min'), findsOneWidget);
      // The figure's labels follow the setting; its levels stay in bar.
      // 200 bar = 2901 psi, 50 bar = 725 psi, 150 bar used = 2176 psi.
      expect(find.text('Start 2901 psi'), findsOneWidget);
      expect(find.text('End 725 psi'), findsOneWidget);
      expect(find.text('Used 2176 psi'), findsOneWidget);
      expect(find.textContaining(' bar'), findsNothing);
    });

    testWidgets('an unnamed tank leads with its preset name', (tester) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([
            const DiveTank(
              id: 'tank-1',
              presetName: 'al80',
              startPressure: 200,
              endPressure: 50,
              gasMix: GasMix(o2: 32),
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AL80'), findsOneWidget);
    });

    testWidgets('falls back to time-series pressures when metadata is null', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([_makeTank(startPressure: null, endPressure: null)]),
          tankPressures: const {
            'tank-1': [
              TankPressurePoint(tankId: 'tank-1', timestamp: 0, pressure: 200),
              TankPressurePoint(
                tankId: 'tank-1',
                timestamp: 2700,
                pressure: 60,
              ),
            ],
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Start 200 bar'), findsOneWidget);
      expect(find.text('End 60 bar'), findsOneWidget);
      expect(find.text('Used 140 bar'), findsOneWidget);
    });

    testWidgets('hides source badge with a single data source', (tester) async {
      // Riverpod ignores override changes on an in-place ProviderScope
      // rebuild, so the single-source and multi-source cases live in
      // separate tests with fresh scopes.
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([_makeTank(computerId: 'comp-1')]),
          cylinderSacs: [_makeSac()],
          dataSources: [
            _makeSource(
              id: 'src-1',
              computerId: 'comp-1',
              isPrimary: true,
              computerModel: 'Perdix 2',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(FieldAttributionBadge), findsNothing);
    });

    testWidgets('shows source badge with two or more data sources', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([_makeTank(computerId: 'comp-1')]),
          cylinderSacs: [_makeSac()],
          dataSources: [
            _makeSource(
              id: 'src-1',
              computerId: 'comp-1',
              isPrimary: true,
              computerModel: 'Perdix 2',
            ),
            _makeSource(
              id: 'src-2',
              computerId: 'comp-2',
              computerModel: 'Teric',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Perdix 2'), findsOneWidget);
    });
  });

  group('transmitter caption', () {
    Dive diveWithSerial(String? serial) =>
        _makeDive([_makeTank(transmitterSerial: serial)]);

    testWidgets('shows the serial under a downloaded tank', (tester) async {
      await tester.pumpWidget(_buildCard(dive: diveWithSerial('180777')));
      await tester.pumpAndSettle();

      expect(find.text('Transmitter 180777'), findsOneWidget);
      expect(find.text('Assign transmitter'), findsOneWidget);
    });

    testWidgets('no chip once the serial has a registry entry', (tester) async {
      await tester.pumpWidget(
        _buildCard(
          dive: diveWithSerial('180777'),
          registry: [
            Transmitter(
              id: 'e1',
              transmitterSerial: '180777',
              label: 'O2',
              volumeL: 2,
              createdAt: DateTime.utc(2026, 9, 1),
              updatedAt: DateTime.utc(2026, 9, 1),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Transmitter 180777'), findsOneWidget);
      expect(find.text('Assign transmitter'), findsNothing);
    });

    testWidgets('an entry a download created, not yet set up, still offers '
        'the chip (issue #3676)', (tester) async {
      await tester.pumpWidget(
        _buildCard(
          dive: diveWithSerial('180777'),
          registry: [
            Transmitter(
              id: 'e1',
              transmitterSerial: '180777',
              label: 'Transmitter 180777',
              isConfigured: false,
              createdAt: DateTime.utc(2026, 9, 1),
              updatedAt: DateTime.utc(2026, 9, 1),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Assign transmitter'), findsOneWidget);
    });

    testWidgets('a registry serial with padding still counts as known', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildCard(
          dive: diveWithSerial('180777'),
          registry: [
            Transmitter(
              id: 'e1',
              transmitterSerial: ' 180777 ',
              label: 'O2',
              volumeL: 2,
              createdAt: DateTime.utc(2026, 9, 1),
              updatedAt: DateTime.utc(2026, 9, 1),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Assign transmitter'), findsNothing);
    });

    testWidgets('no caption without a serial', (tester) async {
      await tester.pumpWidget(_buildCard(dive: diveWithSerial(null)));
      await tester.pumpAndSettle();

      expect(find.textContaining('Transmitter '), findsNothing);
    });

    testWidgets('a role read off the transmitter name says so (#2595)', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([
            _makeTank(
              gasMix: const GasMix(o2: 100),
              transmitterSerial: '180777',
              role: TankRole.oxygenSupply,
              roleSource: TankRoleSource.transmitterName,
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text("O₂ Supply, read from the transmitter's name"),
        findsOneWidget,
      );
      expect(find.text('Assign transmitter'), findsOneWidget);
    });

    testWidgets('a role with no source shows no such line', (tester) async {
      await tester.pumpWidget(
        _buildCard(
          dive: _makeDive([
            _makeTank(transmitterSerial: '180777', role: TankRole.oxygenSupply),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining("transmitter's name"), findsNothing);
    });

    testWidgets('the chip opens the setup with the serial and its dive', (
      tester,
    ) async {
      // Assign is a whole-record operation: it runs once the dive is
      // unlocked with nothing to save (issue #4527).
      await tester.pumpWidget(
        _buildCard(dive: diveWithSerial('180777'), unlocked: true),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Assign transmitter'));
      await tester.pumpAndSettle();

      expect(find.text('NEW_PAGE 180777 dive-1'), findsOneWidget);
    });
  });

  group('trip cylinders', () {
    testWidgets('a linked tank names its trip cylinder and bottle', (
      tester,
    ) async {
      final dive = _makeDive([
        _makeTank().copyWith(tripCylinderId: 'a'),
      ]).copyWith(tripId: 't1');
      await tester.pumpWidget(
        _buildCard(
          dive: dive,
          extraOverrides: [
            tripCylinderLabelsAtProvider((
              tripId: 't1',
              atMillis: dive.effectiveEntryTime.millisecondsSinceEpoch,
            )).overrideWith(
              (ref) async => {'a': (label: 'Truck 2', bottle: '14')},
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Truck 2 · Cylinder 14'), findsOneWidget);
    });

    testWidgets('an unlinked tank shows no trip cylinder line', (tester) async {
      await tester.pumpWidget(
        _buildCard(dive: _makeDive([_makeTank()]).copyWith(tripId: 't1')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tank-trip-cylinder-tank-1')), findsNothing);
      expect(find.textContaining(' · Cylinder'), findsNothing);
    });
  });

  testWidgets('title carries an info icon', (tester) async {
    await tester.pumpWidget(
      _buildCard(dive: _makeDive([_makeTank()]), cylinderSacs: [_makeSac()]),
    );
    await tester.pumpAndSettle();
    expect(find.byType(InfoButton), findsOneWidget);
    expect(await openEveryInfoSheet(tester), greaterThan(0));
  });

  group('one source for gas used and rates (#5308)', () {
    // 55 minutes at 6 m, a transmitter that stopped after six minutes.
    final profile = [
      const DiveProfilePoint(timestamp: 0, depth: 0),
      for (var t = 30; t <= 3300; t += 30)
        DiveProfilePoint(timestamp: t, depth: 6),
      const DiveProfilePoint(timestamp: 3330, depth: 0),
    ];
    final dive = _makeDive([
      _makeTank(startPressure: 204, endPressure: 81),
    ]).copyWith(profile: profile, runtime: const Duration(seconds: 3330));
    final partial = {
      'tank-1': [
        for (var t = 10; t <= 370; t += 5)
          TankPressurePoint(
            tankId: 'tank-1',
            timestamp: t,
            pressure: 204.5 - 18.6 * (t - 10) / 360,
          ),
      ],
    };
    List<CylinderSac> rows() => const GasAnalysisService().calculateCylinderSac(
      dive: dive,
      profile: profile,
      tankPressures: partial,
    );
    String gasUsedText(WidgetTester tester) => tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? '')
        .firstWhere((t) => t.startsWith('Gas used'));

    testWidgets('a series that stops early is flagged', (tester) async {
      await tester.pumpWidget(
        _buildCard(
          dive: dive,
          cylinderSacs: rows(),
          tankPressures: partial,
          locale: const Locale('en'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tank-partial-series-tank-1')), findsOne);
      expect(
        find.textContaining('Transmitter readings cover 6 of 56 min'),
        findsOne,
      );
    });

    testWidgets('editing an unchanged dive shows the locked figures', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildCard(
          dive: dive,
          cylinderSacs: rows(),
          tankPressures: partial,
          locale: const Locale('en'),
        ),
      );
      await tester.pumpAndSettle();
      final locked = gasUsedText(tester);

      await tester.pumpWidget(
        _buildCard(
          dive: dive,
          // A stored row that no longer matches the dive: the sitting must
          // not read it.
          cylinderSacs: [_makeSac(tankVolume: 0.0111)],
          tankPressures: partial,
          unlocked: true,
          locale: const Locale('en'),
        ),
      );
      await tester.pumpAndSettle();
      expect(gasUsedText(tester), locked);
      // 204 to 81 bar of the 11.1 L cylinder, not the stored row's size.
      expect(locked, contains('${rows().single.gasUsedLiters!.round()} L'));
    });
  });
}
