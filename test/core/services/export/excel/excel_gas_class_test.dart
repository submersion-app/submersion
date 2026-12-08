import 'package:excel_community/excel_community.dart' as xl;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/services/export/excel/excel_export_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// Issue #5510: the Statistics sheet's gas counts name each open-circuit dive
/// by its bottom gas, as Insights does, not by whichever cylinder is first.
void main() {
  Future<Map<String, String?>> gasCounts(List<Dive> dives) async {
    final bytes = await ExcelExportService().generateExcelBytes(
      dives: dives,
      sites: const [],
      equipment: const [],
      depthUnit: DepthUnit.meters,
      temperatureUnit: TemperatureUnit.celsius,
      pressureUnit: PressureUnit.bar,
      volumeUnit: VolumeUnit.liters,
      dateFormat: DateFormatPreference.yyyymmdd,
    );
    final sheet = xl.Excel.decodeBytes(bytes).tables['Statistics']!;
    return {
      for (final row in sheet.rows)
        if (row.first?.value?.toString() case final label?
            when label.endsWith(' Dives'))
          label: row[1]?.value?.toString(),
    };
  }

  DiveTank tank(String id, TankRole role, double o2, [double he = 0]) =>
      DiveTank(
        id: id,
        role: role,
        gasMix: GasMix(o2: o2, he: he),
      );

  Dive dive(String id, List<DiveTank> tanks, {DiveMode mode = DiveMode.oc}) =>
      Dive(
        id: id,
        dateTime: DateTime.utc(2026, 7, 1, 10),
        diveMode: mode,
        tanks: tanks,
      );

  test('a deco bottle listed first does not make an air dive nitrox', () async {
    final counts = await gasCounts([
      dive('air', [
        tank('a0', TankRole.deco, 50),
        tank('a1', TankRole.backGas, 21),
      ]),
    ]);
    expect(counts['Air Dives'], '1');
    expect(counts['Nitrox (EANx) Dives'], '0');
  });

  test('a trimix dive with nitrox deco is trimix', () async {
    final counts = await gasCounts([
      dive('tx', [
        tank('t0', TankRole.deco, 50),
        tank('t1', TankRole.backGas, 21, 35),
      ]),
    ]);
    expect(counts['Trimix Dives'], '1');
    expect(counts['Nitrox (EANx) Dives'], '0');
  });

  test('a CCR dive keeps its own row', () async {
    final counts = await gasCounts([
      dive('ccr', [
        tank('c0', TankRole.diluent, 21),
        tank('c1', TankRole.oxygenSupply, 100),
      ], mode: DiveMode.ccr),
    ]);
    expect(counts['CCR Dives'], '1');
    expect(counts['Air Dives'], '0');
  });
}
