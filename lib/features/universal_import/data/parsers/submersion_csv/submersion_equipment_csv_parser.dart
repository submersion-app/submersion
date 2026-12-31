import 'dart:typed_data';

import 'package:submersion/core/constants/enum_display_lookup.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/export/csv/codec/csv_attribute_codec.dart';
import 'package:submersion/core/services/export/csv/codec/csv_column.dart';
import 'package:submersion/core/services/export/csv/codec/csv_list_codec.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_dependency.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_options.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/models/import_warning.dart';
import 'package:submersion/features/universal_import/data/parsers/import_parser.dart';
import 'package:submersion/features/universal_import/data/parsers/submersion_csv/equipment_csv_tags.dart';
import 'package:submersion/features/universal_import/data/parsers/submersion_csv/submersion_csv_table.dart';

/// Reads Submersion's equipment CSV export (either unit mode) back into
/// equipment maps, attributes, assembly parts and tags included.
class SubmersionEquipmentCsvParser implements ImportParser {
  const SubmersionEquipmentCsvParser();

  @override
  List<ImportFormat> get supportedFormats => const [
    ImportFormat.submersionEquipmentCsv,
  ];

  static Map<String, dynamic> _attribute(CsvAttribute a) => {
    'key': a.key,
    'isCustom': a.isCustom,
    'valueText': a.valueText,
    'valueNum': a.valueNum,
  };

  /// The status [text] names, or null when it is blank, unknown or from a
  /// file older than the column: the importer then goes by Active alone.
  static EquipmentStatus? _status(String? text) =>
      enumByDisplayName(EquipmentStatus.values, (v) => v.displayName, text);

  /// A calendar date from the file as local midnight, the way the app's
  /// date pickers store equipment dates.
  static DateTime? _local(DateTime? utcDate) => utcDate == null
      ? null
      : DateTime(utcDate.year, utcDate.month, utcDate.day);

  @override
  Future<ImportPayload> parse(
    Uint8List fileBytes, {
    ImportOptions? options,
  }) async {
    final table = SubmersionCsvTable.parse(fileBytes);
    final dateFormat = table.dateFormatOf('Purchase Date');
    final warnings = <ImportWarning>[
      for (final header in table.unreadableUnitColumns(const [
        CsvColumns.buoyancy,
        CsvColumns.dryWeight,
      ]))
        ImportWarning(
          severity: ImportWarningSeverity.warning,
          code: ImportWarningCode.diagnostic,
          message:
              'Column "$header" names a unit that cannot be read; '
              'its values were left out',
          entityType: ImportEntityType.equipment,
        ),
    ];
    final items = <Map<String, dynamic>>[];
    final componentCells = <int, String>{};
    final tags = EquipmentCsvTags();

    for (final (i, row) in table.rows.indexed) {
      final name = table.text(row, 'Name');
      if (name == null) {
        warnings.add(
          ImportWarning(
            severity: ImportWarningSeverity.error,
            message:
                'Row ${table.sourceRowOf(i)} has no equipment name and was '
                'skipped',
            entityType: ImportEntityType.equipment,
            itemIndex: i,
            field: 'Name',
          ),
        );
        continue;
      }

      warnings.addAll(
        table.cellWarnings(
          row,
          i,
          ImportEntityType.equipment,
          numbers: const ['Buoyancy', 'Dry Weight'],
          dates: const ['Purchase Date', 'Last Service', 'Next Service Due'],
          choices: const {'Status': _status},
        ),
      );
      final type =
          enumByDisplayName(
            EquipmentType.values,
            (v) => v.displayName,
            table.text(row, 'Type'),
            legacyNames: EquipmentType.legacyDisplayNames,
          ) ??
          EquipmentType.other;
      final attributes = <Map<String, dynamic>>[];
      final thickness = table.text(row, 'Thickness');
      if (thickness != null) {
        attributes.add({
          'key': EquipmentAttrKeys.thicknessMm,
          'isCustom': false,
          'valueText': thickness,
          'valueNum': parsePrimaryThickness(thickness),
        });
      }
      for (final (column, key) in const [
        (CsvColumns.buoyancy, EquipmentAttrKeys.buoyancyKg),
        (CsvColumns.dryWeight, EquipmentAttrKeys.dryWeightKg),
      ]) {
        final kg = table.quantity(row, column);
        if (kg != null) {
          attributes.add({'key': key, 'isCustom': false, 'valueNum': kg});
        }
      }
      // An unprefixed curated key read back as a custom field (a "color"
      // that is not a colour code or sits on a type without a colour, or a
      // choice the type does not list, issue #1808) goes after the row's
      // other attributes: the importer keeps the first custom field of a
      // name, and the diver's own `custom:` field wins, as it does in the
      // app.
      final strays = <Map<String, dynamic>>[];
      final pairs = splitAttributePairs(table.text(row, 'Attributes') ?? '');
      // A cylinder's gas capacity reads back at its working pressure, which
      // may come later in the cell (issue #4534).
      double? workingPressureBar;
      for (final pair in pairs.where((p) => p.startsWith('working_pressure'))) {
        final parsed = parseAttributePair(pair, dateFormat: dateFormat);
        if (parsed != null &&
            !parsed.isCustom &&
            parsed.key == EquipmentAttrKeys.workingPressureBar) {
          workingPressureBar = parsed.valueNum;
        }
      }
      for (final pair in pairs) {
        final parsed = parseAttributePair(
          pair,
          dateFormat: dateFormat,
          type: type,
          workingPressureBar: workingPressureBar,
        );
        if (parsed == null) {
          warnings.add(
            ImportWarning(
              severity: ImportWarningSeverity.warning,
              code: ImportWarningCode.diagnostic,
              message: 'Attribute "$pair" of "$name" could not be read',
              entityType: ImportEntityType.equipment,
              itemIndex: items.length,
              field: 'Attributes',
            ),
          );
        } else if (parsed.isCustom ||
            !EquipmentAttributeCatalog.isSystemKey(parsed.key)) {
          // A system attribute (a passport id) in an older export is the
          // exported cylinder's identity, not this row's; importing it would
          // give two cylinders one tag.
          final stray =
              parsed.isCustom &&
              EquipmentAttributeCatalog.defFor(
                    pair.substring(0, pair.indexOf('=')).trim(),
                  ) !=
                  null;
          (stray ? strays : attributes).add(_attribute(parsed));
        }
      }
      final status = _status(table.text(row, 'Status'));
      // A curated value whose dependency the row does not meet, such as a
      // DIN thread without a DIN connection (issue #5808), is kept as the
      // diver's own field, like a stray choice: as a curated one the save
      // would drop it. So is a buyer on gear that is not Sold (issue #6254):
      // no export writes the built-in one there, so it is the diver's own
      // field of that name, from a file older than the built-in one.
      final curatedText = {
        for (final a in attributes)
          if (a['isCustom'] != true)
            a['key'] as String: a['valueText'] as String?,
      };
      final unmet = [
        for (final a in attributes)
          if (a['isCustom'] != true)
            if (EquipmentAttributeCatalog.defFor(a['key'] as String)
                case final def?
                when !attributeDependencyMet(def, (k) => curatedText[k]) ||
                    (def.key == EquipmentAttrKeys.buyer &&
                        status != EquipmentStatus.sold))
              a,
      ];
      attributes.removeWhere(unmet.contains);
      strays.addAll([
        for (final a in unmet) {...a, 'isCustom': true},
      ]);
      attributes.addAll(strays);

      final lastService = table.date(row, 'Last Service');
      final nextDue = table.date(row, 'Next Service Due');
      // Both are UTC midnights, so the difference is whole days even
      // across a daylight-saving change.
      final interval = lastService != null && nextDue != null
          ? nextDue.difference(lastService).inDays
          : null;
      final active = table.text(row, 'Active')?.toLowerCase();

      final components = table.text(row, 'Components');
      if (components != null) componentCells[items.length] = components;
      // Tags (issue #1942): linked by the importer once the tags exist.
      final tagRefs = tags.refsFor(table.text(row, 'Tags'));
      // Location (v268): the place is matched or made by the importer.
      final locationName = table.text(row, 'Location')?.trim();

      items.add(
        <String, dynamic>{
          'uddfId': 'csv-equipment-$i',
          'name': name,
          'type': type.name,
          'brand': table.text(row, 'Brand'),
          'model': table.text(row, 'Model'),
          'serialNumber': table.text(row, 'Serial Number'),
          'size': table.text(row, 'Size'),
          'purchaseDate': _local(table.date(row, 'Purchase Date')),
          'purchasePrice': table.number(row, 'Purchase Price'),
          'purchaseCurrency': table.text(row, 'Purchase Currency'),
          'salePrice': table.number(row, 'Sale Price'),
          'saleCurrency': table.text(row, 'Sale Currency'),
          'lastServiceDate': _local(lastService),
          'serviceIntervalDays': interval != null && interval > 0
              ? interval
              : null,
          'status': status?.name,
          'isActive': active == 'yes' ? true : (active == 'no' ? false : null),
          'notes': table.text(row, 'Notes'),
          if (attributes.isNotEmpty) 'attributes': attributes,
          if (tagRefs.isNotEmpty) 'tagRefs': tagRefs,
          if (locationName != null && locationName.isNotEmpty)
            'locationName': locationName,
        }..removeWhere((_, value) => value == null),
      );
    }

    _resolveComponents(items, componentCells, warnings);

    return ImportPayload(
      entities: {
        if (items.isNotEmpty) ImportEntityType.equipment: items,
        if (tags.tags.isNotEmpty) ImportEntityType.tags: tags.tags,
      },
      warnings: warnings,
    );
  }

  /// The Components column lists part names; each resolves to the one row
  /// of this file with that name. A missing or ambiguous name is skipped
  /// with a warning rather than guessed.
  static void _resolveComponents(
    List<Map<String, dynamic>> items,
    Map<int, String> cells,
    List<ImportWarning> warnings,
  ) {
    final idsByName = <String, List<String>>{};
    for (final item in items) {
      idsByName
          .putIfAbsent(item['name'] as String, () => [])
          .add(item['uddfId'] as String);
    }
    for (final MapEntry(key: index, value: cell) in cells.entries) {
      final owner = items[index]['name'];
      final parts = <Map<String, dynamic>>[];
      for (final name in splitCsvList(
        cell,
      ).map((s) => unescapeCsvListItem(s).trim())) {
        if (name.isEmpty) continue;
        final ids = idsByName[name] ?? const [];
        if (ids.length != 1) {
          warnings.add(
            ImportWarning(
              severity: ImportWarningSeverity.warning,
              code: ImportWarningCode.diagnostic,
              message: ids.isEmpty
                  ? 'Part "$name" of "$owner" is not in this file and was '
                        'not linked'
                  : 'Part "$name" of "$owner" matches several items and '
                        'was not linked',
              entityType: ImportEntityType.equipment,
              itemIndex: index,
              field: 'Components',
            ),
          );
          continue;
        }
        parts.add({
          'componentRef': ids.single,
          'role': '',
          'sortOrder': parts.length,
        });
      }
      if (parts.isNotEmpty) items[index]['components'] = parts;
    }
  }
}
