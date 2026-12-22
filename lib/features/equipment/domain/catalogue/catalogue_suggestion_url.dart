import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_attribute_keys.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_suggestion.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/marine_life/domain/services/species_suggestion_url.dart'
    show speciesSuggestionMaxUrlLength;
import 'package:submersion/shared/utils/longest_fitting_prefix.dart';

/// Where catalogue suggestions land: the repository the records are edited
/// in, so an issue sits beside the pull request that answers it. The app
/// sends nothing; the diver posts the issue from their own browser.
const String catalogueSuggestionRepository =
    'submersion-app/equipment-catalogue';

/// The issue forms under that repository's `.github/ISSUE_TEMPLATE/`. Their
/// field ids are the query keys below; the forms apply their own labels.
const String catalogueCorrectionTemplate = 'catalogue-correction.yml';
const String catalogueNewModelTemplate = 'new-model.yml';

String? _filled(String? value) {
  final trimmed = value?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}

String _isoDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

Uri _issue(Map<String, String> query) => Uri.https(
  'github.com',
  '/$catalogueSuggestionRepository/issues/new',
  query,
);

bool _fits(Uri uri) => uri.toString().length <= speciesSuggestionMaxUrlLength;

/// Trims each text field of [fields], in order, to the longest prefix with
/// which [build] still fits; a field listed with a floor of 1 is cut only
/// as a last resort and never to nothing. Returns the fields as they fit.
Map<String, String> _fitted(
  Map<String, String> fields,
  List<(String, int)> trimOrder,
  Uri Function(Map<String, String> fields) build,
) {
  final current = Map<String, String>.of(fields);
  for (final (key, floor) in trimOrder) {
    final value = current[key];
    if (value == null) continue;
    current[key] = longestFittingPrefix(value, (v) {
      final trial = Map<String, String>.of(current)..[key] = v;
      return _fits(build(trial));
    }, floor: floor);
  }
  return current;
}

/// The record as a correction issue names it: "Bigblue AL1200NP (light)".
String catalogueCorrectionRecordText(CatalogueCorrection c) =>
    '${c.maker} ${c.model} (${c.type.name})';

/// [uri]'s values for [keys], as "key: value" lines, in [keys] order.
List<String> _postedLines(Uri uri, List<String> keys) {
  final query = uri.queryParameters;
  return [
    for (final key in keys)
      if (query[key] case final value?) '$key: $value',
  ];
}

Map<String, String> _correctionFields(CatalogueCorrection c) => {
  'suggested': c.suggested,
  // "Something else" has no current value to quote.
  'current': ?_filled(c.current),
  'source': ?_filled(c.source),
  'note': ?_filled(c.note),
};

Uri _correctionUri(
  CatalogueCorrection c,
  Map<String, String> f,
  String locale,
  String appVersion,
) => _issue({
  'template': catalogueCorrectionTemplate,
  'title': 'Correction: ${c.maker} ${c.model}',
  'record_id': c.recordId,
  'record': catalogueCorrectionRecordText(c),
  'field': '${c.fieldLabel} (${c.fieldKey})',
  'current': ?f['current'],
  'suggested': f['suggested']!,
  'source': ?f['source'],
  'note': ?f['note'],
  if (c.catalogueDate case final date?) 'catalogue_date': _isoDate(date),
  'app_version': appVersion,
  'locale': locale,
});

/// [correction] as its issue link will carry it. The free text gives way
/// when the link would pass [speciesSuggestionMaxUrlLength]: the note
/// first, then the source, then the current and suggested values; the
/// record's maker and model never, since they are short and name the
/// record. The dialog previews this, so the diver sees what is posted.
CatalogueCorrection fitCatalogueCorrection(
  CatalogueCorrection correction, {
  required String locale,
  required String appVersion,
}) {
  final f = _fitted(_correctionFields(correction), const [
    ('note', 0),
    ('source', 0),
    ('current', 1),
    ('suggested', 1),
  ], (f) => _correctionUri(correction, f, locale, appVersion));
  return correction.copyWith(
    suggested: f['suggested'],
    current: f['current'] ?? '',
    source: f['source'] ?? '',
    note: f['note'] ?? '',
  );
}

/// What a correction issue posts beyond what the diver types, as "key:
/// value" lines for the dialog's preview: the record's id, the catalogue
/// copy's date, the app's version and language, read from the link itself
/// so the preview cannot drift from it.
List<String> catalogueCorrectionContextLines(
  CatalogueCorrection correction, {
  required String locale,
  required String appVersion,
}) => _postedLines(
  _correctionUri(correction, _correctionFields(correction), locale, appVersion),
  const ['record_id', 'catalogue_date', 'app_version', 'locale'],
);

/// The prefilled correction issue for [correction], fitted as
/// [fitCatalogueCorrection] fits it.
Uri buildCatalogueCorrectionUrl({
  required CatalogueCorrection correction,
  required String locale,
  required String appVersion,
}) {
  final fitted = fitCatalogueCorrection(
    correction,
    locale: locale,
    appVersion: appVersion,
  );
  return _correctionUri(fitted, _correctionFields(fitted), locale, appVersion);
}

/// [type] as a new-model issue names it: its English name, then the key
/// the catalogue files it under ("Light (light)").
String catalogueSuggestionTypeText(EquipmentType type) =>
    '${type.displayName} (${type.name})';

Map<String, String> _newModelFields(CatalogueNewModel m) => {
  'maker': m.maker,
  'model': m.model,
  if (m.specLines.isNotEmpty) 'specs': m.specLines.join('\n'),
  'source': ?_filled(m.source),
  'note': ?_filled(m.note),
};

Uri _newModelUri(
  CatalogueNewModel m,
  Map<String, String> f,
  String locale,
  String appVersion,
) => _issue({
  'template': catalogueNewModelTemplate,
  'title': 'New model: ${f['maker']} ${f['model']}',
  'maker': f['maker']!,
  'model': f['model']!,
  'type': catalogueSuggestionTypeText(m.type),
  'specs': ?f['specs'],
  'source': ?f['source'],
  'note': ?f['note'],
  'app_version': appVersion,
  'locale': locale,
});

/// [model] as its issue link will carry it. The note gives way first, then
/// the specs, then the source, and the maker and model only as a last
/// resort, because they are what a curator acts on. The dialog previews
/// this, so the diver sees what is posted.
CatalogueNewModel fitCatalogueNewModel(
  CatalogueNewModel model, {
  required String locale,
  required String appVersion,
}) {
  final f = _fitted(_newModelFields(model), const [
    ('note', 0),
    ('specs', 0),
    ('source', 0),
    ('model', 1),
    ('maker', 1),
  ], (f) => _newModelUri(model, f, locale, appVersion));
  final specs = f['specs'] ?? '';
  return model.copyWith(
    maker: f['maker'],
    model: f['model'],
    specLines: specs.isEmpty ? const [] : specs.split('\n'),
    source: f['source'] ?? '',
    note: f['note'] ?? '',
  );
}

/// What a new-model issue posts beyond what the diver types, as "key:
/// value" lines for the dialog's preview: the app's version and language,
/// read from the link itself.
List<String> catalogueNewModelContextLines(
  CatalogueNewModel model, {
  required String locale,
  required String appVersion,
}) => _postedLines(
  _newModelUri(model, _newModelFields(model), locale, appVersion),
  const ['app_version', 'locale'],
);

/// The prefilled new-model issue for [model], fitted as
/// [fitCatalogueNewModel] fits it.
Uri buildCatalogueNewModelUrl({
  required CatalogueNewModel model,
  required String locale,
  required String appVersion,
}) {
  final fitted = fitCatalogueNewModel(
    model,
    locale: locale,
    appVersion: appVersion,
  );
  return _newModelUri(fitted, _newModelFields(fitted), locale, appVersion);
}

/// One "Label: value" line per value [item] holds for a key a catalogue
/// record of its type may carry, in [catalogueAttributeDefs] order. Keys
/// outside that list (the item's own identifier, size, prescription,
/// purchase, appearance and app-written keys) never reach a public issue.
/// [label] gives the key's English label, [shown] the value as displayed.
List<String> newModelSpecLines(
  EquipmentItem item, {
  required String Function(String key) label,
  required String Function(EquipmentAttribute attr) shown,
}) {
  final byKey = {for (final attr in item.attributes) attr.key: attr};
  return [
    for (final def in catalogueAttributeDefs(item.type))
      if (byKey[def.key] case final attr?)
        if (attr.valueText != null || attr.valueNum != null)
          '${label(def.key)}: ${shown(attr)}',
  ];
}
