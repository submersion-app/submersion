import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_attribute_keys.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_suggestion.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_suggestion_url.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_units.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_suggestion_preview.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_value_text.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_l10n.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A field of a record the diver can correct: its stable key, its label
/// and the record's value now, each on screen and in English for the
/// curators, who read the issue in English whatever the app's language.
typedef _CorrectableField = ({
  String key,
  String label,
  String englishLabel,
  String current,
  String englishCurrent,
});

List<_CorrectableField> _fieldsOf(
  AppLocalizations l10n,
  UnitFormatter units,
  EquipmentCatalogueRecord record,
) {
  final en = AppLocalizationsEn();
  final notListed = l10n.equipment_catalogueCompare_notListed;
  final englishNotListed = en.equipment_catalogueCompare_notListed;
  return [
    (
      key: 'model',
      label: l10n.equipment_edit_modelLabel,
      englishLabel: en.equipment_edit_modelLabel,
      current: record.model,
      englishCurrent: record.model,
    ),
    (
      key: 'manufacturer',
      label: l10n.equipment_catalogueBrowser_makerLabel,
      englishLabel: en.equipment_catalogueBrowser_makerLabel,
      current: record.manufacturer,
      englishCurrent: record.manufacturer,
    ),
    (
      key: 'equipmentType',
      label: l10n.equipment_catalogueBrowser_typeLabel,
      englishLabel: en.equipment_catalogueBrowser_typeLabel,
      current: record.type.localizedName(l10n),
      englishCurrent: record.type.localizedName(en),
    ),
    // Only the keys the catalogue's schema takes: anything else would be
    // refused by its validator.
    for (final def in catalogueAttributeDefs(record.type))
      (
        key: def.key,
        label: attributeLabel(l10n, def.key),
        englishLabel: attributeLabel(en, def.key),
        current: catalogueValueText(l10n, units, record, def.key) ?? notListed,
        englishCurrent:
            catalogueValueText(en, units, record, def.key) ?? englishNotListed,
      ),
    for (final (kind, label, english, url) in [
      (
        'product',
        l10n.equipment_manufacturer_product,
        en.equipment_manufacturer_product,
        record.links.product,
      ),
      (
        'manual',
        l10n.equipment_manufacturer_manual,
        en.equipment_manufacturer_manual,
        record.links.manual,
      ),
      (
        'support',
        l10n.equipment_manufacturer_support,
        en.equipment_manufacturer_support,
        record.links.support,
      ),
    ])
      (
        key: 'links.$kind',
        label: label,
        englishLabel: english,
        current: url ?? notListed,
        englishCurrent: url ?? englishNotListed,
      ),
    (
      key: 'other',
      label: l10n.equipment_catalogueSuggest_somethingElse,
      englishLabel: en.equipment_catalogueSuggest_somethingElse,
      current: '',
      englishCurrent: '',
    ),
  ];
}

/// Asks what to correct in [record] (issue #5301): the field, the value
/// suggested in its place, a source and a note, and shows what will be
/// public before Open: the correction as [fit] shortens it to fit its link,
/// then the fields the link adds ([postedContext]). Null when the diver
/// cancels.
Future<CatalogueCorrection?> showCatalogueCorrectionDialog(
  BuildContext context, {
  required EquipmentCatalogueRecord record,
  DateTime? catalogueDate,
  CatalogueCorrection Function(CatalogueCorrection correction)? fit,
  List<String> Function(CatalogueCorrection correction)? postedContext,
}) => showDialog<CatalogueCorrection>(
  context: context,
  builder: (_) => _CorrectionDialog(
    record: record,
    catalogueDate: catalogueDate,
    fit: fit,
    postedContext: postedContext,
  ),
);

/// Whether [key] holds a figure, whose unit the diver is asked to give
/// when the dialog does not show one.
bool _isFigure(String key) =>
    switch (EquipmentAttributeCatalog.defFor(key)?.kind) {
      AttributeKind.number ||
      AttributeKind.thickness ||
      AttributeKind.focalLength => true,
      _ => false,
    };

/// The unit a figure for [key] is typed in, in the diver's settings: empty
/// for a key with no unit, and for one always read in metric.
String _unitFor(String key, UnitFormatter units) {
  final def = EquipmentAttributeCatalog.defFor(key);
  if (def == null ||
      def.metricOnly ||
      def.dimension == AttributeDimension.none ||
      (def.kind != AttributeKind.number &&
          def.kind != AttributeKind.thickness)) {
    return '';
  }
  return attributeUnitSymbol(def.dimension, units);
}

class _CorrectionDialog extends ConsumerStatefulWidget {
  const _CorrectionDialog({
    required this.record,
    this.catalogueDate,
    this.fit,
    this.postedContext,
  });

  final EquipmentCatalogueRecord record;
  final DateTime? catalogueDate;
  final CatalogueCorrection Function(CatalogueCorrection correction)? fit;
  final List<String> Function(CatalogueCorrection correction)? postedContext;

  @override
  ConsumerState<_CorrectionDialog> createState() => _CorrectionDialogState();
}

class _CorrectionDialogState extends ConsumerState<_CorrectionDialog> {
  final _suggested = TextEditingController();
  final _source = TextEditingController();
  final _note = TextEditingController();
  String? _fieldKey;
  bool _showErrors = false;

  @override
  void initState() {
    super.initState();
    // The preview follows what is typed.
    _source.addListener(_changed);
    _note.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _suggested.dispose();
    _source.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final record = widget.record;
    final fields = _fieldsOf(l10n, units, record);
    // The first spec the record gives, else the model's name.
    final fieldKey = _fieldKey ??= fields
        .firstWhere(
          (f) => record.attributes.containsKey(f.key),
          orElse: () => fields.first,
        )
        .key;
    final field = fields.firstWhere((f) => f.key == fieldKey);
    final typed = _suggested.text.trim();
    final suggestedMissing = typed.isEmpty;
    // A figure is typed in the diver's unit, shown beside the field and
    // kept with the value, so a curator knows what to convert from.
    final unit = _unitFor(field.key, units);
    final suggested =
        unit.isEmpty ||
            typed.isEmpty ||
            typed.toLowerCase().endsWith(unit.toLowerCase())
        ? typed
        : '$typed $unit';
    final draft = CatalogueCorrection(
      recordId: record.id,
      maker: record.manufacturer,
      model: record.model,
      type: record.type,
      fieldLabel: field.englishLabel,
      fieldKey: field.key,
      current: field.englishCurrent,
      suggested: suggested,
      source: _source.text,
      note: _note.text,
      catalogueDate: widget.catalogueDate,
    );
    // What the link will carry, shortened to fit when it is very long.
    final shown = widget.fit?.call(draft) ?? draft;

    void open() {
      if (suggestedMissing) {
        setState(() => _showErrors = true);
        return;
      }
      Navigator.of(context).pop(draft);
    }

    return AlertDialog(
      title: Text(l10n.equipment_catalogueSuggest_correctionTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${record.manufacturer} ${record.model}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: Spacing.s12),
            DropdownButtonFormField<String>(
              key: const ValueKey('correction-field'),
              initialValue: fieldKey,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: l10n.equipment_catalogueSuggest_field,
              ),
              items: [
                for (final f in fields)
                  DropdownMenuItem(
                    value: f.key,
                    child: Text(f.label, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (key) => setState(() => _fieldKey = key),
            ),
            if (field.key != 'other') ...[
              const SizedBox(height: Spacing.s12),
              InputDecorator(
                decoration: InputDecoration(
                  labelText: l10n.equipment_catalogueSuggest_current,
                ),
                child: Text(field.current),
              ),
            ],
            const SizedBox(height: Spacing.s12),
            TextField(
              key: const ValueKey('correction-suggested'),
              controller: _suggested,
              maxLength: kSuggestionValueMax,
              decoration: InputDecoration(
                labelText: l10n.equipment_catalogueSuggest_suggested,
                suffixText: unit.isEmpty ? null : unit,
                helperText: unit.isEmpty && _isFigure(field.key)
                    ? l10n.equipment_catalogueSuggest_suggestedHelp
                    : null,
                errorText: _showErrors && suggestedMissing
                    ? l10n.equipment_catalogueSuggest_suggestedRequired
                    : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: Spacing.s12),
            CatalogueSourceAndNoteFields(source: _source, note: _note),
            const SizedBox(height: Spacing.s16),
            CatalogueSuggestionPreview(
              lines: [
                catalogueCorrectionRecordText(shown),
                // As posted: the curators' English label.
                '${l10n.equipment_catalogueSuggest_field}: '
                    '${shown.fieldLabel}',
                if (shown.current.isNotEmpty)
                  '${l10n.equipment_catalogueSuggest_current}: '
                      '${shown.current}',
                '${l10n.equipment_catalogueSuggest_suggested}: '
                    '${shown.suggested}',
                if (shown.source?.trim().isNotEmpty ?? false)
                  '${l10n.equipment_catalogueSuggest_source}: '
                      '${shown.source!.trim()}',
                if (shown.note?.trim().isNotEmpty ?? false) shown.note!.trim(),
                ...?widget.postedContext?.call(shown),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          key: const ValueKey('suggest-open'),
          onPressed: open,
          child: Text(l10n.equipment_catalogueSuggest_open),
        ),
      ],
    );
  }
}
