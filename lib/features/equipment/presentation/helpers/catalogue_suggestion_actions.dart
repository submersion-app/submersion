import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/utils/app_version.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_suggestion.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_suggestion_url.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/first_stage_specs.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_correction_dialog.dart';
import 'package:submersion/features/equipment/presentation/catalogue_browser/catalogue_new_model_dialog.dart';
import 'package:submersion/features/equipment/presentation/helpers/equipment_web_link_launcher.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_l10n.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_units.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/utils/link_open.dart';

/// The running app's version for a suggestion; one that cannot be read
/// (the web build fetches version.json) must not cost the diver the
/// suggestion they just wrote.
Future<String> _appVersion(WidgetRef ref) async {
  try {
    return formatAppVersion(await ref.read(packageInfoProvider.future));
  } catch (_) {
    return 'unknown';
  }
}

Future<void> _open(BuildContext context, WidgetRef ref, Uri uri) =>
    openLinkOrOfferCopy(
      context,
      uri,
      launch: ref.read(equipmentWebLinkLaunchProvider),
    );

/// A model page's "Suggest a correction" (issue #5301): asks what to
/// correct in [record], then opens the prefilled issue in the catalogue
/// repository in the diver's browser. Nothing is sent from the app.
Future<void> suggestCatalogueCorrection(
  BuildContext context,
  WidgetRef ref,
  EquipmentCatalogueRecord record,
) async {
  final catalogueDate = ref.read(equipmentCatalogueProvider).value?.generatedAt;
  final locale = Localizations.localeOf(context).toLanguageTag();
  // Read first: the preview fits the text to the link it will be posted in.
  final version = await _appVersion(ref);
  if (!context.mounted) return;
  final correction = await showCatalogueCorrectionDialog(
    context,
    record: record,
    catalogueDate: catalogueDate,
    fit: (c) => fitCatalogueCorrection(c, locale: locale, appVersion: version),
    postedContext: (c) =>
        catalogueCorrectionContextLines(c, locale: locale, appVersion: version),
  );
  if (correction == null || !context.mounted) return;
  await _open(
    context,
    ref,
    buildCatalogueCorrectionUrl(
      correction: correction,
      locale: locale,
      appVersion: version,
    ),
  );
}

/// [attr] as a public issue shows it: English labels and choices, in the
/// diver's units.
String _englishValue(EquipmentAttribute attr, UnitFormatter units) {
  final en = AppLocalizationsEn();
  final def = EquipmentAttributeCatalog.defFor(attr.key);
  if (def?.kind == AttributeKind.choice && attr.valueText != null) {
    return attributeChoiceLabel(en, attr.key, attr.valueText!);
  }
  final shown = formatAttributeValue(attr, def, units, en);
  return shown.isEmpty ? attr.valueText ?? '${attr.valueNum ?? ''}' : shown;
}

/// [item] with the specs its page shows: a regulator with one first stage
/// part takes that part's connection, ports and ratings in place of its own
/// (issue #5807). With several it has none of them, as the catalogue does
/// not say which first stage a model describes, and neither has one whose
/// parts cannot be read: its own may be the unused ones.
Future<EquipmentItem> _asShown(WidgetRef ref, EquipmentItem item) async {
  if (item.type != EquipmentType.regulator) return item;
  try {
    final parts = await ref
        .read(equipmentComponentRepositoryProvider)
        .getComponents(item.id);
    return switch (firstStagesOf(item, parts)) {
      [] => item,
      [final stage] => withFirstStageSpecsOf(item, stage),
      _ => withoutFirstStageSpecs(item),
    };
  } catch (error, stackTrace) {
    const LoggerService('suggestCatalogueModel').warning(
      'Could not read the parts of regulator ${item.id}',
      error: error,
      stackTrace: stackTrace,
    );
    return withoutFirstStageSpecs(item);
  }
}

/// "Suggest a model" (issue #5301): from one of the diver's items not in
/// the catalogue ([item], whose catalogue specs are offered, each with a
/// tick), or from the browser ([type], [maker] and [model] as typed there).
/// Opens the prefilled issue in the diver's browser; nothing is sent from
/// the app, and nothing of the item but its maker, model, type and the
/// specs the diver keeps.
Future<void> suggestCatalogueModel(
  BuildContext context,
  WidgetRef ref, {
  EquipmentItem? item,
  EquipmentType? type,
  String? maker,
  String? model,
}) async {
  final units = ref.read(unitFormatterProvider);
  final en = AppLocalizationsEn();
  final locale = Localizations.localeOf(context).toLanguageTag();
  final shown = item == null ? null : await _asShown(ref, item);
  if (!context.mounted) return;
  final initial = CatalogueNewModel(
    maker: (item?.brand ?? maker ?? '').trim(),
    model: (item?.model ?? model ?? '').trim(),
    type: item?.type ?? type ?? EquipmentType.other,
    specLines: shown == null
        ? const []
        : newModelSpecLines(
            shown,
            label: (key) => attributeLabel(en, key),
            shown: (attr) => _englishValue(attr, units),
          ),
  );
  // Read first: the preview fits the text to the link it will be posted in.
  final version = await _appVersion(ref);
  if (!context.mounted) return;
  final suggestion = await showCatalogueNewModelDialog(
    context,
    initial: initial,
    fit: (m) => fitCatalogueNewModel(m, locale: locale, appVersion: version),
    postedContext: (m) =>
        catalogueNewModelContextLines(m, locale: locale, appVersion: version),
  );
  if (suggestion == null || !context.mounted) return;
  await _open(
    context,
    ref,
    buildCatalogueNewModelUrl(
      model: suggestion,
      locale: locale,
      appVersion: version,
    ),
  );
}
