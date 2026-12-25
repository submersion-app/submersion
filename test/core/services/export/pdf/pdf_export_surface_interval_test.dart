import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/pdf_templates.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/services/export/pdf/pdf_export_service.dart';
import 'package:submersion/core/services/pdf_templates/pdf_date_formatter.dart';
import 'package:submersion/core/services/pdf_templates/pdf_template_builder.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/equipment/domain/models/equipment_arrangement.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/pdf_roboto.dart';
import '../../../../helpers/test_database.dart';

/// Records the dives a template is asked to print, and prints nothing.
class _RecordingBuilder implements PdfTemplateBuilder {
  List<Dive>? dives;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #buildPdf) {
      dives = invocation.namedArguments[#dives] as List<Dive>;
      return Future<List<int>>.value(const <int>[]);
    }
    return super.noSuchMethod(invocation);
  }
}

/// Issue #5999 follow-up: a dive carries only a stored surface interval, so
/// the logbook printed none for a manually logged dive until the export
/// filled in the gap the dive page shows.
void main() {
  final dates = PdfDateFormatter(
    dateFormat: DateFormatPreference.ddmmyyyy,
    timeFormat: TimeFormat.twentyFourHour,
  );
  const units = UnitFormatter(AppSettings());
  final first = DateTime.utc(2026, 3, 1, 9);
  final second = DateTime.utc(2026, 3, 1, 14);

  setUpAll(loadPdfRoboto);
  tearDownAll(unloadPdfRoboto);

  setUp(() async {
    await setUpTestDatabase();
    await DiveRepository().createDive(
      Dive(
        id: 'd1',
        diveNumber: 1,
        dateTime: first,
        entryTime: first,
        exitTime: first.add(const Duration(hours: 1)),
      ),
    );
    await DiveRepository().createDive(
      Dive(id: 'd2', diveNumber: 2, dateTime: second, entryTime: second),
    );
  });

  tearDown(tearDownTestDatabase);

  Future<Map<String, Duration?>> printed(PdfTemplate template) async {
    final builder = _RecordingBuilder();
    final service = PdfExportService(templateFor: (_) => builder);
    final listed = await DiveRepository().getAllDives();
    expect(
      listed.every((d) => d.surfaceInterval == null),
      isTrue,
      reason: 'nothing is stored',
    );
    await service.generateDivePdfBytes(
      listed,
      dates: dates,
      units: units,
      options: PdfExportOptions(template: template),
      gearArrangement: EquipmentArrangement.defaults,
    );
    return {for (final d in builder.dives!) d.id: d.surfaceInterval};
  }

  for (final template in [PdfTemplate.detailed, PdfTemplate.nauiStyle]) {
    test('the ${template.name} logbook receives the computed gap', () async {
      final intervals = await printed(template);

      expect(intervals['d2'], const Duration(hours: 4));
      expect(intervals['d1'], isNull);
    });
  }

  test('a template that prints no interval reads none', () async {
    final intervals = await printed(PdfTemplate.simple);

    expect(intervals.values, everyElement(isNull));
  });
}
