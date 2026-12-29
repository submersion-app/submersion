import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/export/csv/csv_export_service.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

/// A trip not dated yet exports with empty date and duration cells, never a
/// made-up date (issue #5287).
void main() {
  final made = DateTime(2026, 12, 1);

  List<String> rowOf(String csv, String name) => csv
      .split(RegExp(r'\r?\n'))
      .firstWhere((line) => line.startsWith(name))
      .split(',');

  test('an undated trip has empty date cells, a dated one keeps them', () {
    final csv = CsvExportService().generateTripsCsvContent([
      Trip(id: 'u', name: 'Raja Ampat', createdAt: made, updatedAt: made),
      Trip(
        id: 'd',
        name: 'Bonaire',
        startDate: DateTime(2027, 3, 3),
        endDate: DateTime(2027, 3, 10),
        createdAt: made,
        updatedAt: made,
      ),
    ]);

    final undated = rowOf(csv, 'Raja Ampat');
    expect(undated.sublist(2, 5), ['', '', '']);
    final dated = rowOf(csv, 'Bonaire');
    expect(dated[2], isNotEmpty);
    expect(dated[4], '8');
  });
}
