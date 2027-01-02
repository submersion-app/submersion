import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_types/domain/dive_type_name_key.dart';
import 'package:submersion/features/universal_import/data/csv/models/import_configuration.dart';
import 'package:submersion/features/universal_import/data/csv/models/parsed_csv.dart';
import 'package:submersion/features/universal_import/data/csv/models/transformed_rows.dart';
import 'package:submersion/features/universal_import/data/csv/pipeline/csv_transformer.dart';
import 'package:submersion/features/universal_import/data/csv/transforms/date_order.dart';
import 'package:submersion/features/universal_import/data/models/field_mapping.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_warning.dart';

void main() {
  late CsvTransformer transformer;

  setUp(() {
    transformer = CsvTransformer();
  });

  group('CsvTransformer', () {
    test('maps columns to target fields', () {
      // Without date/time, rows should be skipped (no dateTime).
      // Add date column to make rows valid.
      const csvWithDate = ParsedCsv(
        headers: ['Dive No', 'Max Depth', 'Site Name', 'Notes', 'Date'],
        rows: [
          ['1', '25.5', 'Blue Hole', 'Great dive', '2024-06-15'],
          ['2', '30.0', 'Reef Wall', 'Saw a turtle', '2024-06-16'],
        ],
      );

      const configWithDate = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Dive No', targetField: 'diveNumber'),
              ColumnMapping(sourceColumn: 'Max Depth', targetField: 'maxDepth'),
              ColumnMapping(sourceColumn: 'Site Name', targetField: 'siteName'),
              ColumnMapping(sourceColumn: 'Notes', targetField: 'notes'),
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
            ],
          ),
        },
      );

      final result = transformer.transform(csvWithDate, configWithDate);

      expect(result.rows, hasLength(2));
      expect(result.rows[0]['diveNumber'], 1);
      expect(result.rows[0]['maxDepth'], 25.5);
      expect(result.rows[0]['siteName'], 'Blue Hole');
      expect(result.rows[0]['notes'], 'Great dive');
      expect(result.rows[1]['diveNumber'], 2);
      expect(result.rows[1]['maxDepth'], 30.0);
      expect(result.rows[1]['siteName'], 'Reef Wall');
    });

    test('combines date and time into UTC dateTime', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Time', 'Max Depth'],
        rows: [
          ['2024-06-15', '14:30', '25.5'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(sourceColumn: 'Time', targetField: 'time'),
              ColumnMapping(sourceColumn: 'Max Depth', targetField: 'maxDepth'),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      final dateTime = result.rows[0]['dateTime'] as DateTime;
      expect(dateTime.isUtc, isTrue);
      expect(dateTime.year, 2024);
      expect(dateTime.month, 6);
      expect(dateTime.day, 15);
      expect(dateTime.hour, 14);
      expect(dateTime.minute, 30);
    });

    test('reads a weather conditions cell into a set (#5578)', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Time', 'Weather Conditions'],
        rows: [
          ['2024-06-15', '14:30', 'Fog; Storm'],
          ['2024-06-16', '14:30', 'Mist'],
        ],
      );
      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(sourceColumn: 'Time', targetField: 'time'),
              ColumnMapping(
                sourceColumn: 'Weather Conditions',
                targetField: 'weatherConditions',
              ),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows[0]['weatherConditions'], {
        WeatherCondition.fog,
        WeatherCondition.storm,
      });
      expect(result.rows[1]['weatherConditions'], isNull);
    });

    test('applies hmsToSeconds transform for duration', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Duration'],
        rows: [
          ['2024-06-15', '1:05:30'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(
                sourceColumn: 'Duration',
                targetField: 'duration',
                transform: ValueTransform.hmsToSeconds,
              ),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      final duration = result.rows[0]['duration'] as Duration;
      // 1 hour + 5 minutes + 30 seconds = 3930 seconds
      expect(duration.inSeconds, 3930);
    });

    test('applies minutesToSeconds transform for duration', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Duration'],
        rows: [
          ['2024-06-15', '45'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(
                sourceColumn: 'Duration',
                targetField: 'duration',
                transform: ValueTransform.minutesToSeconds,
              ),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      final duration = result.rows[0]['duration'] as Duration;
      expect(duration.inSeconds, 2700);
    });

    // The import summary shows coded warnings only, grouped by code.
    group('summary codes', () {
      const noDate = ParsedCsv(
        headers: ['Max Depth'],
        rows: [
          ['25.5'],
        ],
      );
      const depthOnly = FieldMapping(
        name: 'Test',
        columns: [
          ColumnMapping(sourceColumn: 'Max Depth', targetField: 'maxDepth'),
        ],
      );

      test('a dive-list row with no dateTime is an unreadable date', () {
        // Listed by row in the summary's card for dives that did not import.
        final result = transformer.transform(
          noDate,
          const ImportConfiguration(mappings: {'primary': depthOnly}),
        );

        expect(result.warnings.single.code, ImportWarningCode.unreadableDate);
      });

      test('a profile row with no dateTime is not a skipped dive', () {
        // Profile rows are samples, not dives: reporting them as skipped dives
        // would overstate the loss.
        final result = transformer.transform(
          noDate,
          const ImportConfiguration(mappings: {'dive_profile': depthOnly}),
          fileRole: 'dive_profile',
        );

        expect(result.warnings.single.code, ImportWarningCode.diagnostic);
      });

      test('a value a transform rejects is a value not converted', () {
        final result = transformer.transform(
          const ParsedCsv(
            headers: ['Date', 'Duration'],
            rows: [
              ['2024-06-15', 'not-a-duration'],
            ],
          ),
          const ImportConfiguration(
            mappings: {
              'primary': FieldMapping(
                name: 'Test',
                columns: [
                  ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
                  ColumnMapping(
                    sourceColumn: 'Duration',
                    targetField: 'duration',
                    transform: ValueTransform.hmsToSeconds,
                  ),
                ],
              ),
            },
          ),
        );

        expect(
          result.warnings.single.code,
          ImportWarningCode.valuesNotConverted,
        );
      });

      test('a role with no mapping is an error: it yields no rows', () {
        final result = transformer.transform(
          noDate,
          const ImportConfiguration(mappings: {'primary': depthOnly}),
          fileRole: 'nonexistent',
        );

        expect(result.warnings.single.severity, ImportWarningSeverity.error);
      });
    });

    group('gas percentages (#3930)', () {
      const gasMapping = FieldMapping(
        name: 'Gas',
        columns: [
          ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
          ColumnMapping(sourceColumn: 'O2', targetField: 'o2Percent_1'),
          ColumnMapping(sourceColumn: 'He', targetField: 'hePercent_1'),
        ],
      );

      TransformedRows transformGas(String o2, String he) =>
          transformer.transform(
            ParsedCsv(
              headers: const ['Date', 'O2', 'He'],
              rows: [
                ['2024-01-15', o2, he],
              ],
            ),
            const ImportConfiguration(mappings: {'primary': gasMapping}),
          );

      test('reads a plain percentage as a number', () {
        final result = transformGas('32', '10.5');

        expect(result.rows.single['o2Percent_1'], 32.0);
        expect(result.rows.single['hePercent_1'], 10.5);
        expect(result.warnings, isEmpty);
      });

      test('warns about a cell it cannot read rather than dropping it', () {
        final result = transformGas('EAN32', '0');

        expect(result.rows.single.containsKey('o2Percent_1'), isFalse);
        expect(
          result.warnings.single.code,
          ImportWarningCode.valuesNotConverted,
        );
        expect(result.warnings.single.field, 'o2Percent_1');
      });

      for (final cell in ['NaN', 'Infinity', '-Infinity', '-5', '150']) {
        test('warns about $cell, which is not a percentage', () {
          final result = transformGas(cell, '0');

          expect(result.rows.single.containsKey('o2Percent_1'), isFalse);
          expect(result.warnings.single.field, 'o2Percent_1');
        });
      }

      test('accepts both ends of the percentage range', () {
        final result = transformGas('100', '0');

        expect(result.rows.single['o2Percent_1'], 100.0);
        expect(result.rows.single['hePercent_1'], 0.0);
        expect(result.warnings, isEmpty);
      });

      TransformedRows transformGasDefault(String defaultValue) =>
          transformer.transform(
            const ParsedCsv(
              headers: ['Date', 'O2'],
              rows: [
                ['2024-01-15', ''],
              ],
            ),
            ImportConfiguration(
              mappings: {
                'primary': FieldMapping(
                  name: 'Gas default',
                  columns: [
                    const ColumnMapping(
                      sourceColumn: 'Date',
                      targetField: 'date',
                    ),
                    ColumnMapping(
                      sourceColumn: 'O2',
                      targetField: 'o2Percent_1',
                      defaultValue: defaultValue,
                    ),
                  ],
                ),
              },
            ),
          );

      test('reads a default value as a number, like a cell', () {
        final result = transformGasDefault('32');

        expect(result.rows.single['o2Percent_1'], 32.0);
      });

      for (final defaultValue in ['150', 'Infinity', 'EAN32']) {
        test('refuses a default of $defaultValue', () {
          final result = transformGasDefault(defaultValue);

          expect(result.rows.single['o2Percent_1'], isNull);
        });
      }

      test('does not read a comma decimal as a larger number', () {
        final result = transformGas('31,0', '0');

        expect(result.rows.single.containsKey('o2Percent_1'), isFalse);
        expect(result.warnings, hasLength(1));
      });
    });

    test('skips rows with no valid dateTime and warns', () {
      const csv = ParsedCsv(
        headers: ['Max Depth', 'Notes'],
        rows: [
          ['25.5', 'No date here'],
          ['30.0', 'Also no date'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Max Depth', targetField: 'maxDepth'),
              ColumnMapping(sourceColumn: 'Notes', targetField: 'notes'),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, isEmpty);
      expect(result.warnings, isNotEmpty);
      expect(
        result.warnings.any(
          (w) =>
              w.severity == ImportWarningSeverity.warning &&
              w.message.contains('dateTime'),
        ),
        isTrue,
      );
    });

    test('resolves informal times (am -> 9:00, pm -> 14:00)', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Time', 'Max Depth'],
        rows: [
          ['2024-06-15', 'am', '25.5'],
          ['2024-06-15', 'pm', '30.0'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(sourceColumn: 'Time', targetField: 'time'),
              ColumnMapping(sourceColumn: 'Max Depth', targetField: 'maxDepth'),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(2));

      final dt1 = result.rows[0]['dateTime'] as DateTime;
      expect(dt1.hour, 9); // 'am' defaults to 9:00

      final dt2 = result.rows[1]['dateTime'] as DateTime;
      expect(dt2.hour, 14); // 'pm' defaults to 14:00
    });

    test('applies feetToMeters transform', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Max Depth'],
        rows: [
          ['2024-06-15', '100'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(
                sourceColumn: 'Max Depth',
                targetField: 'maxDepth',
                transform: ValueTransform.feetToMeters,
              ),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      // 100 feet = 30.5 meters (rounded to 1 decimal)
      expect(result.rows[0]['maxDepth'], closeTo(30.5, 0.1));
    });

    test('uses defaultValue when source column is empty', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Max Depth', 'Dive Type'],
        rows: [
          ['2024-06-15', '25.5', ''],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(sourceColumn: 'Max Depth', targetField: 'maxDepth'),
              ColumnMapping(
                sourceColumn: 'Dive Type',
                targetField: 'diveType',
                transform: ValueTransform.diveTypeMap,
                defaultValue: 'recreational',
              ),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      expect(result.rows[0]['diveType'], 'recreational');
    });

    test('handles combined dateTime column', () {
      const csv = ParsedCsv(
        headers: ['Date/Time', 'Max Depth'],
        rows: [
          ['2024-06-15 14:30:00', '25.5'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date/Time', targetField: 'dateTime'),
              ColumnMapping(sourceColumn: 'Max Depth', targetField: 'maxDepth'),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      final dateTime = result.rows[0]['dateTime'] as DateTime;
      expect(dateTime.year, 2024);
      expect(dateTime.month, 6);
      expect(dateTime.day, 15);
      expect(dateTime.hour, 14);
      expect(dateTime.minute, 30);
    });

    test('sets importVersion to 2 on each row', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Max Depth'],
        rows: [
          ['2024-06-15', '25.5'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(sourceColumn: 'Max Depth', targetField: 'maxDepth'),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      expect(result.rows[0]['importVersion'], 2);
    });

    test('sets fileRole on result', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Max Depth'],
        rows: [
          ['2024-06-15', '25.5'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'dive_profile': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(sourceColumn: 'Max Depth', targetField: 'maxDepth'),
            ],
          ),
        },
      );

      final result = transformer.transform(
        csv,
        config,
        fileRole: 'dive_profile',
      );

      expect(result.fileRole, 'dive_profile');
    });

    test('handles case-insensitive column matching', () {
      const csv = ParsedCsv(
        headers: ['DATE', 'max depth'],
        rows: [
          ['2024-06-15', '25.5'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'date', targetField: 'date'),
              ColumnMapping(sourceColumn: 'Max Depth', targetField: 'maxDepth'),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      expect(result.rows[0]['maxDepth'], 25.5);
    });

    test('applies visibilityScale transform', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Visibility'],
        rows: [
          ['2024-06-15', 'excellent'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(
                sourceColumn: 'Visibility',
                targetField: 'visibility',
                transform: ValueTransform.visibilityScale,
              ),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      expect(result.rows[0]['visibility'], 'excellent');
    });

    test('applies ratingScale transform', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Rating'],
        rows: [
          ['2024-06-15', '8'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(
                sourceColumn: 'Rating',
                targetField: 'rating',
                transform: ValueTransform.ratingScale,
              ),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      // 8 on a 1-10 scale => 8/2 = 4
      expect(result.rows[0]['rating'], 4);
    });

    test('returns empty TransformedRows for missing fileRole mapping', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Max Depth'],
        rows: [
          ['2024-06-15', '25.5'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [ColumnMapping(sourceColumn: 'Date', targetField: 'date')],
          ),
        },
      );

      final result = transformer.transform(
        csv,
        config,
        fileRole: 'nonexistent',
      );

      expect(result.rows, isEmpty);
      expect(result.warnings, hasLength(1));
      expect(result.warnings.first.message, contains('No field mapping'));
    });

    test(
      'strips number suffix for double field recognition (startPressure_1)',
      () {
        const csv = ParsedCsv(
          headers: ['Date', 'Start Pressure 1'],
          rows: [
            ['2024-06-15', '200'],
          ],
        );

        const config = ImportConfiguration(
          mappings: {
            'primary': FieldMapping(
              name: 'Test',
              columns: [
                ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
                ColumnMapping(
                  sourceColumn: 'Start Pressure 1',
                  targetField: 'startPressure_1',
                ),
              ],
            ),
          },
        );

        final result = transformer.transform(csv, config);

        expect(result.rows, hasLength(1));
        // startPressure_1 should be recognized as a double field after stripping
        // the _1 suffix, and parsed as a double.
        expect(result.rows[0]['startPressure_1'], isA<double>());
        expect(result.rows[0]['startPressure_1'], 200.0);
      },
    );

    test('infers rating field via _inferType', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Rating'],
        rows: [
          ['2024-06-15', '7'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(sourceColumn: 'Rating', targetField: 'rating'),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      // 7 on a 1-10 scale -> 7/2 = 3.5 -> 4
      expect(result.rows[0]['rating'], isA<int>());
      expect(result.rows[0]['rating'], 4);
    });

    test('infers visibility field via _inferType', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Visibility'],
        rows: [
          ['2024-06-15', 'murky'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(
                sourceColumn: 'Visibility',
                targetField: 'visibility',
              ),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      expect(result.rows[0]['visibility'], 'poor');
    });

    test('infers diveType field via _inferType', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Dive Type'],
        rows: [
          ['2024-06-15', 'wreck'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(sourceColumn: 'Dive Type', targetField: 'diveType'),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      expect(result.rows[0]['diveType'], 'wreck');
    });

    // Issue #2203: an unrecognised dive type is preserved as its slug, and
    // the row carries it as a diveTypeIds entry so DiveTypeExtractor creates
    // a real custom dive type for it. Without that the junction row would
    // reference a dive_types row that does not exist.
    test('promotes an unrecognised diveType to a custom type reference', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Dive Type'],
        rows: [
          ['2024-06-15', 'Cenote'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(sourceColumn: 'Dive Type', targetField: 'diveType'),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows[0]['diveType'], 'cenote');
      expect(result.rows[0]['diveTypeIds'], ['cenote']);
    });

    test('carries a dive type in another script with its name (#6232)', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Dive Type'],
        rows: [
          ['2024-06-15', 'ナイト'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(sourceColumn: 'Dive Type', targetField: 'diveType'),
            ],
          ),
        },
      );

      final row = transformer.transform(csv, config).rows.single;

      final key = diveTypeNameKey('ナイト');
      expect(row['diveTypeIds'], [key]);
      expect(row['diveTypeNames'], {key: 'ナイト'});
    });

    // The extractor names a type from its slug when the row does not name it,
    // which would store "Cenote Dive" as "Cenote dive". The diver's own
    // spelling is available here, so the row carries it.
    test('names a promoted dive type as the diver spelled it', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Dive Type'],
        rows: [
          ['2024-06-15', 'Sidemount / CCR'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(sourceColumn: 'Dive Type', targetField: 'diveType'),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows[0]['diveTypeIds'], ['sidemount_ccr']);
      expect(result.rows[0]['diveTypeNames'], {
        'sidemount_ccr': 'Sidemount / CCR',
      });
    });

    // A built-in needs no custom dive type, so the row must not gain a
    // diveTypeIds entry: that would put every ordinary import's built-in
    // types on the review step as though they were new.
    test('does not promote a built-in diveType', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Dive Type'],
        rows: [
          ['2024-06-15', 'Wreck'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(sourceColumn: 'Dive Type', targetField: 'diveType'),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows[0]['diveType'], 'wreck');
      expect(result.rows[0].containsKey('diveTypeIds'), isFalse);
    });

    test('emits warning when explicit transform fails on malformed value', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Duration'],
        rows: [
          ['2024-06-15', 'not-a-duration'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(
                sourceColumn: 'Duration',
                targetField: 'duration',
                transform: ValueTransform.hmsToSeconds,
              ),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      // The transform failed, so 'duration' should not be in the row.
      expect(result.rows[0].containsKey('duration'), isFalse);
      // A warning should have been emitted about the failed transform.
      expect(
        result.warnings.any(
          (w) =>
              w.severity == ImportWarningSeverity.info &&
              w.message.contains('hmsToSeconds') &&
              w.message.contains('not-a-duration'),
        ),
        isTrue,
      );
    });

    test('infers duration as minutes when value has no colons', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Duration'],
        rows: [
          ['2024-06-15', '45'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(sourceColumn: 'Duration', targetField: 'duration'),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      final duration = result.rows[0]['duration'] as Duration;
      // 45 minutes = 2700 seconds
      expect(duration.inSeconds, 2700);
    });

    test('infers a duration written with its unit (#1809)', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Duration'],
        rows: [
          ['2024-06-15', '45 min'],
          ['2024-06-16', '1h 5m'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(sourceColumn: 'Duration', targetField: 'duration'),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows[0]['duration'], const Duration(minutes: 45));
      expect(result.rows[1]['duration'], const Duration(minutes: 65));
    });

    test('_coerceDefault applies transform to default value', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Depth'],
        rows: [
          ['2024-06-15', ''],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(
                sourceColumn: 'Depth',
                targetField: 'maxDepth',
                transform: ValueTransform.feetToMeters,
                defaultValue: '100',
              ),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      // 100 ft -> ~30.5 m via feetToMeters transform on the default value.
      expect(result.rows[0]['maxDepth'], closeTo(30.5, 0.1));
    });

    test('_coerceDefault infers double for double target field', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Max Depth'],
        rows: [
          ['2024-06-15', ''],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(
                sourceColumn: 'Max Depth',
                targetField: 'maxDepth',
                defaultValue: '25.5',
              ),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      expect(result.rows[0]['maxDepth'], isA<double>());
      expect(result.rows[0]['maxDepth'], 25.5);
    });

    test('_coerceDefault infers integer for diveNumber field', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Dive No'],
        rows: [
          ['2024-06-15', ''],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(
                sourceColumn: 'Dive No',
                targetField: 'diveNumber',
                defaultValue: '99',
              ),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      expect(result.rows[0]['diveNumber'], isA<int>());
      expect(result.rows[0]['diveNumber'], 99);
    });

    test('_coerceDefault infers rating for rating field', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Rating'],
        rows: [
          ['2024-06-15', ''],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(
                sourceColumn: 'Rating',
                targetField: 'rating',
                defaultValue: '3',
              ),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      expect(result.rows[0]['rating'], isA<int>());
      expect(result.rows[0]['rating'], 3);
    });

    test('_coerceDefault returns string for unrecognized field', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Notes'],
        rows: [
          ['2024-06-15', ''],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(
                sourceColumn: 'Notes',
                targetField: 'notes',
                defaultValue: 'No notes',
              ),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      expect(result.rows[0]['notes'], 'No notes');
    });

    test('skips column when source column index exceeds row length', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Depth', 'Extra'],
        rows: [
          ['2024-06-15', '25.5'], // row shorter than headers
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(sourceColumn: 'Depth', targetField: 'maxDepth'),
              ColumnMapping(sourceColumn: 'Extra', targetField: 'notes'),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      expect(result.rows[0]['maxDepth'], 25.5);
      expect(result.rows[0].containsKey('notes'), isFalse);
    });

    test('infers duration as hms when value contains colons', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Duration'],
        rows: [
          ['2024-06-15', '1:05:30'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(sourceColumn: 'Duration', targetField: 'duration'),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      final duration = result.rows[0]['duration'] as Duration;
      // 1 hour + 5 minutes + 30 seconds = 3930 seconds
      expect(duration.inSeconds, 3930);
    });

    test('recognizes diveNum as integer field via _inferType', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Dive Num'],
        rows: [
          ['2024-06-15', '42'],
        ],
      );

      const config = ImportConfiguration(
        mappings: {
          'primary': FieldMapping(
            name: 'Test',
            columns: [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ColumnMapping(sourceColumn: 'Dive Num', targetField: 'diveNum'),
            ],
          ),
        },
      );

      final result = transformer.transform(csv, config);

      expect(result.rows, hasLength(1));
      expect(result.rows[0]['diveNum'], isA<int>());
      expect(result.rows[0]['diveNum'], 42);
    });
  });

  group('CsvTransformer custom field columns (#1814)', () {
    const dateOnly = FieldMapping(
      name: 'Test',
      columns: [ColumnMapping(sourceColumn: 'Date', targetField: 'date')],
    );

    test('reads every non-empty custom:<key> cell into customFields', () {
      const csv = ParsedCsv(
        headers: ['Date', 'custom:camera', 'custom:formula', 'custom:empty'],
        rows: [
          ['2024-06-15', 'GoPro', "'=1+1", ''],
          ['2024-06-16', '', '', ''],
        ],
      );

      final result = transformer.transform(
        csv,
        const ImportConfiguration(mappings: {'primary': dateOnly}),
      );

      expect(result.rows[0]['customFields'], [
        {'key': 'camera', 'value': 'GoPro'},
        {'key': 'formula', 'value': '=1+1'},
      ]);
      expect(result.rows[1].containsKey('customFields'), isFalse);
    });

    test('keeps whitespace around a custom field value', () {
      const csv = ParsedCsv(
        headers: ['Date', 'custom:note'],
        rows: [
          ['2024-06-15', '  two\nlines  '],
          ['2024-06-16', '   '],
        ],
      );

      final result = transformer.transform(
        csv,
        const ImportConfiguration(mappings: {'primary': dateOnly}),
      );

      expect(result.rows[0]['customFields'], [
        {'key': 'note', 'value': '  two\nlines  '},
      ]);
      expect(result.rows[1].containsKey('customFields'), isFalse);
    });

    test('leaves a custom column the mapping claims to that mapping', () {
      const csv = ParsedCsv(
        headers: ['Date', 'custom:buddy'],
        rows: [
          ['2024-06-15', 'Alex'],
        ],
      );

      final result = transformer.transform(
        csv,
        const ImportConfiguration(
          mappings: {
            'primary': FieldMapping(
              name: 'Test',
              columns: [
                ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
                ColumnMapping(
                  sourceColumn: 'custom:buddy',
                  targetField: 'buddy',
                ),
              ],
            ),
          },
        ),
      );

      expect(result.rows.single['buddy'], 'Alex');
      expect(result.rows.single.containsKey('customFields'), isFalse);
    });
  });

  // ---------------------------------------------------------------------------
  // Issue #1828: the day/month order is decided per column.
  group('CsvTransformer: date order', () {
    ImportConfiguration configFor(List<ColumnMapping> columns) =>
        ImportConfiguration(
          mappings: {'primary': FieldMapping(name: 'Test', columns: columns)},
        );

    final dateAndTime = configFor(const [
      ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
      ColumnMapping(sourceColumn: 'Time', targetField: 'time'),
    ]);

    List<DateTime> datesOf(TransformedRows result) => [
      for (final row in result.rows) row['dateTime'] as DateTime,
    ];

    test('one day above 12 makes the whole column day first', () {
      // A UK logbook: only the second row proves the order, and it must fix
      // the reading of the ambiguous first row as well.
      const csv = ParsedCsv(
        headers: ['Date', 'Time'],
        rows: [
          ['03/04/1991', '09:00'],
          ['15/04/1991', '10:00'],
        ],
      );

      final result = CsvTransformer(
        localeDateOrder: DateOrder.monthFirst,
      ).transform(csv, dateAndTime);

      expect(datesOf(result), [
        DateTime.utc(1991, 4, 3, 9),
        DateTime.utc(1991, 4, 15, 10),
      ]);
      expect(result.warnings, isEmpty);
    });

    test('one second field above 12 makes the column month first', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Time'],
        rows: [
          ['03/04/1991', '09:00'],
          ['04/15/1991', '10:00'],
        ],
      );

      final result = CsvTransformer(
        localeDateOrder: DateOrder.dayFirst,
      ).transform(csv, dateAndTime);

      expect(datesOf(result), [
        DateTime.utc(1991, 3, 4, 9),
        DateTime.utc(1991, 4, 15, 10),
      ]);
    });

    test('an ambiguous column follows the device locale', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Time'],
        rows: [
          ['03/04/1991', '09:00'],
          ['01/02/1992', '10:00'],
        ],
      );

      final uk = CsvTransformer(
        localeDateOrder: DateOrder.dayFirst,
      ).transform(csv, dateAndTime);
      final us = CsvTransformer(
        localeDateOrder: DateOrder.monthFirst,
      ).transform(csv, dateAndTime);

      expect(datesOf(uk), [
        DateTime.utc(1991, 4, 3, 9),
        DateTime.utc(1992, 2, 1, 10),
      ]);
      expect(datesOf(us), [
        DateTime.utc(1991, 3, 4, 9),
        DateTime.utc(1992, 1, 2, 10),
      ]);
    });

    test('a date-only column is read in the detected order', () {
      // Rows without a time go through the informal-time pass, which must use
      // the same order.
      const csv = ParsedCsv(
        headers: ['Date'],
        rows: [
          ['03/04/1991'],
          ['15/04/1991'],
        ],
      );

      final result = CsvTransformer(localeDateOrder: DateOrder.monthFirst)
          .transform(
            csv,
            configFor(const [
              ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
            ]),
          );

      expect(datesOf(result).map((d) => (d.month, d.day)), [(4, 3), (4, 15)]);
    });

    test('reports the order it read the dates in', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Time'],
        rows: [
          ['15/04/1991', '10:00'],
        ],
      );

      final result = CsvTransformer(
        localeDateOrder: DateOrder.monthFirst,
      ).transform(csv, dateAndTime);

      expect(result.dateOrder, DateOrder.dayFirst);
    });

    test('an ambiguous column prefers a given fallback to the locale', () {
      // A profile file follows the order its dive list proved, so the two
      // files' dates agree and the profiles attach.
      const csv = ParsedCsv(
        headers: ['Date', 'Time'],
        rows: [
          ['03/04/1991', '09:00'],
        ],
      );

      final result = CsvTransformer(
        localeDateOrder: DateOrder.monthFirst,
      ).transform(csv, dateAndTime, fallbackDateOrder: DateOrder.dayFirst);

      expect(datesOf(result), [DateTime.utc(1991, 4, 3, 9)]);
    });

    test('a combined date-time column is detected on its own', () {
      const csv = ParsedCsv(
        headers: ['When'],
        rows: [
          ['03/04/1991 09:00'],
          ['15/04/1991 14:30'],
        ],
      );

      final result = CsvTransformer(localeDateOrder: DateOrder.monthFirst)
          .transform(
            csv,
            configFor(const [
              ColumnMapping(sourceColumn: 'When', targetField: 'dateTime'),
            ]),
          );

      expect(datesOf(result), [
        DateTime.utc(1991, 4, 3, 9),
        DateTime.utc(1991, 4, 15, 14, 30),
      ]);
    });
  });

  // ---------------------------------------------------------------------------
  group('CsvTransformer: skipped rows', () {
    const dateAndTime = ImportConfiguration(
      mappings: {
        'primary': FieldMapping(
          name: 'Test',
          columns: [
            ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
            ColumnMapping(sourceColumn: 'Time', targetField: 'time'),
          ],
        ),
      },
    );

    test('a skipped row carries a code and its spreadsheet row', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Time'],
        rows: [
          ['2024-06-15', '09:00'],
          ['Spring 2024', '10:00'],
        ],
      );

      final result = CsvTransformer().transform(csv, dateAndTime);

      expect(result.rows, hasLength(1));
      final skipped = result.warnings.single;
      expect(skipped.code, ImportWarningCode.unreadableDate);
      expect(skipped.entityType, ImportEntityType.dives);
      // Header is row 1, so the second data row is row 3.
      expect(skipped.sourceRow, 3);
      expect(skipped.message, startsWith('Row 3:'));
    });

    test('uses the row numbers the parser recorded', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Time'],
        rows: [
          ['2024-06-15', '09:00'],
          ['someday', '10:00'],
        ],
        sourceRowNumbers: [2, 7],
      );

      final result = CsvTransformer().transform(csv, dateAndTime);

      expect(result.warnings.single.sourceRow, 7);
    });

    test('a failed transform names the same spreadsheet row', () {
      // Both kinds of row message can appear in one import, so they must not
      // count rows differently.
      const csv = ParsedCsv(
        headers: ['Date', 'Duration'],
        rows: [
          ['2024-06-15', 'not-a-duration'],
        ],
      );

      final result = CsvTransformer().transform(
        csv,
        const ImportConfiguration(
          mappings: {
            'primary': FieldMapping(
              name: 'Test',
              columns: [
                ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
                ColumnMapping(
                  sourceColumn: 'Duration',
                  targetField: 'duration',
                  transform: ValueTransform.hmsToSeconds,
                ),
              ],
            ),
          },
        ),
      );

      expect(result.warnings.single.message, startsWith('Row 2:'));
    });

    test('an unreadable value names the same spreadsheet row', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Max Depth'],
        rows: [
          ['2024-06-15', 'deep'],
        ],
      );

      final result = CsvTransformer().transform(
        csv,
        const ImportConfiguration(
          mappings: {
            'primary': FieldMapping(
              name: 'Test',
              columns: [
                ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
                ColumnMapping(
                  sourceColumn: 'Max Depth',
                  targetField: 'maxDepth',
                ),
              ],
            ),
          },
        ),
      );

      final warning = result.warnings.single;
      expect(warning.message, startsWith('Row 2:'));
      expect(warning.sourceRow, 2);
    });

    test('an unreadable date with no time is skipped, not dated 1970', () {
      const csv = ParsedCsv(
        headers: ['Date'],
        rows: [
          ['Spring 2024'],
        ],
      );

      final result = CsvTransformer().transform(
        csv,
        const ImportConfiguration(
          mappings: {
            'primary': FieldMapping(
              name: 'Test',
              columns: [
                ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
              ],
            ),
          },
        ),
      );

      expect(result.rows, isEmpty);
      expect(result.warnings.single.code, ImportWarningCode.unreadableDate);
    });

    test('a skipped profile sample is not reported as a skipped dive', () {
      const csv = ParsedCsv(
        headers: ['Date', 'Time'],
        rows: [
          ['someday', '10:00'],
        ],
      );

      final result = CsvTransformer().transform(
        csv,
        const ImportConfiguration(
          mappings: {
            'dive_profile': FieldMapping(
              name: 'Profile',
              columns: [
                ColumnMapping(sourceColumn: 'Date', targetField: 'date'),
                ColumnMapping(sourceColumn: 'Time', targetField: 'time'),
              ],
            ),
          },
        ),
        fileRole: 'dive_profile',
      );

      // Recorded, but as a diagnostic: the summary never shows it.
      expect(result.warnings.single.code, ImportWarningCode.diagnostic);
    });
  });
}
