import 'package:submersion/core/text/fuzzy_match.dart' show foldForSearch;
import 'package:submersion/features/dive_log/domain/bulk_edit/bulk_edit_field_set.dart';
import 'package:submersion/features/rules/domain/entities/rule_action.dart';
import 'package:submersion/features/rules/domain/rule_field_value.dart';
import 'package:submersion/features/rules/domain/rule_subject.dart';
import 'package:submersion/features/rules/domain/site_rule_field.dart';
import 'package:submersion/features/rules/presentation/widgets/rule_action_picker_sheet.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The headings of the action picker (#5997), declared in display order:
/// the dive groups first, then the site groups. [lists] serves both.
enum RuleActionGroup {
  lists,
  diveStats,
  organization,
  waterConditions,
  weather,
  decoComputer,
  rebreather,
  equipment,
  notes,
  location,
  site,
  accessSafety,
  description;

  String localizedName(AppLocalizations l) => switch (this) {
    lists => l.rules_pickerGroup_lists,
    diveStats => l.rules_pickerGroup_diveStats,
    organization => l.rules_pickerGroup_organization,
    waterConditions => l.rules_pickerGroup_waterConditions,
    weather => l.rules_pickerGroup_weather,
    decoComputer => l.rules_pickerGroup_decoComputer,
    rebreather => l.rules_pickerGroup_rebreather,
    equipment => l.rules_pickerGroup_equipment,
    notes => l.rules_pickerGroup_notes,
    location => l.rules_pickerGroup_location,
    site => l.rules_pickerGroup_site,
    accessSafety => l.rules_pickerGroup_accessSafety,
    description => l.rules_pickerGroup_description,
  };
}

/// Where an action sits in the picker: its group, and its rank in it.
typedef RuleActionSlot = (RuleActionGroup group, int rank);

/// One heading of the picker with its entries, in display order.
class RuleActionSection {
  const RuleActionSection(this.group, this.templates);

  final RuleActionGroup group;
  final List<RuleActionTemplate> templates;
}

/// The slot of a settable dive field, or null for a field a rule cannot set
/// (see [kRuleSettableDiveFields]). Exhaustive, so a new [BulkField] does not
/// compile until it is placed.
RuleActionSlot? diveFieldSlot(BulkField f) => switch (f) {
  BulkField.rating => (RuleActionGroup.diveStats, 0),
  BulkField.isFavorite => (RuleActionGroup.diveStats, 1),
  BulkField.excludedFromStats => (RuleActionGroup.diveStats, 2),
  BulkField.excludedFromGasStats => (RuleActionGroup.diveStats, 3),
  BulkField.trip => (RuleActionGroup.organization, 0),
  BulkField.diveCenter => (RuleActionGroup.organization, 1),
  BulkField.diveOperator => (RuleActionGroup.organization, 2),
  BulkField.boatName => (RuleActionGroup.organization, 3),
  BulkField.boatCaptain => (RuleActionGroup.organization, 4),
  BulkField.cost => (RuleActionGroup.organization, 5),
  BulkField.costCurrency => (RuleActionGroup.organization, 6),
  BulkField.waterType => (RuleActionGroup.waterConditions, 0),
  BulkField.visibility => (RuleActionGroup.waterConditions, 1),
  BulkField.currentDirection => (RuleActionGroup.waterConditions, 2),
  BulkField.currentStrength => (RuleActionGroup.waterConditions, 3),
  BulkField.swellHeight => (RuleActionGroup.waterConditions, 4),
  BulkField.surfaceConditions => (RuleActionGroup.waterConditions, 5),
  BulkField.entryMethod => (RuleActionGroup.waterConditions, 6),
  BulkField.exitMethod => (RuleActionGroup.waterConditions, 7),
  BulkField.cloudCover => (RuleActionGroup.weather, 0),
  BulkField.precipitation => (RuleActionGroup.weather, 1),
  BulkField.weatherConditions => (RuleActionGroup.weather, 2),
  BulkField.windSpeed => (RuleActionGroup.weather, 3),
  BulkField.windDirection => (RuleActionGroup.weather, 4),
  BulkField.humidity => (RuleActionGroup.weather, 5),
  BulkField.weatherDescription => (RuleActionGroup.weather, 6),
  BulkField.diveComputerModel => (RuleActionGroup.decoComputer, 0),
  BulkField.decoAlgorithm => (RuleActionGroup.decoComputer, 1),
  BulkField.gradientFactorLow => (RuleActionGroup.decoComputer, 2),
  BulkField.gradientFactorHigh => (RuleActionGroup.decoComputer, 3),
  BulkField.decoConservatism => (RuleActionGroup.decoComputer, 4),
  BulkField.altitude => (RuleActionGroup.decoComputer, 5),
  BulkField.surfacePressure => (RuleActionGroup.decoComputer, 6),
  BulkField.surfaceInterval => (RuleActionGroup.decoComputer, 7),
  BulkField.diveMode => (RuleActionGroup.rebreather, 0),
  BulkField.setpointLow => (RuleActionGroup.rebreather, 1),
  BulkField.setpointHigh => (RuleActionGroup.rebreather, 2),
  BulkField.setpointDeco => (RuleActionGroup.rebreather, 3),
  BulkField.diluentGas => (RuleActionGroup.rebreather, 4),
  BulkField.scrubberType => (RuleActionGroup.rebreather, 5),
  BulkField.scrubberDuration => (RuleActionGroup.rebreather, 6),
  // After the equipment collections (ranks 0 to 3).
  BulkField.exposureProtection => (RuleActionGroup.equipment, 10),
  BulkField.site ||
  BulkField.waterTemp ||
  BulkField.airTemp ||
  BulkField.diverRole ||
  BulkField.notes => null,
};

RuleActionSlot siteFieldSlot(SiteRuleField f) => switch (f) {
  SiteRuleField.country => (RuleActionGroup.location, 0),
  SiteRuleField.region => (RuleActionGroup.location, 1),
  SiteRuleField.city => (RuleActionGroup.location, 2),
  SiteRuleField.island => (RuleActionGroup.location, 3),
  SiteRuleField.bodyOfWater => (RuleActionGroup.location, 4),
  SiteRuleField.waterType => (RuleActionGroup.site, 0),
  SiteRuleField.difficulty => (RuleActionGroup.site, 1),
  SiteRuleField.minDepth => (RuleActionGroup.site, 2),
  SiteRuleField.maxDepth => (RuleActionGroup.site, 3),
  SiteRuleField.altitude => (RuleActionGroup.site, 4),
  SiteRuleField.entryMethod => (RuleActionGroup.accessSafety, 0),
  SiteRuleField.exitMethod => (RuleActionGroup.accessSafety, 1),
  SiteRuleField.accessNotes => (RuleActionGroup.accessSafety, 2),
  SiteRuleField.parkingInfo => (RuleActionGroup.accessSafety, 3),
  SiteRuleField.mooringNumber => (RuleActionGroup.accessSafety, 4),
  SiteRuleField.hazards => (RuleActionGroup.accessSafety, 5),
};

/// A collection's slot; its add and remove entries take the two ranks
/// [rank] * 2 and [rank] * 2 + 1, so they stay side by side.
RuleActionSlot diveCollectionSlot(DiveCollection c) => switch (c) {
  DiveCollection.diveTypes => (RuleActionGroup.lists, 0),
  DiveCollection.tags => (RuleActionGroup.lists, 1),
  DiveCollection.buddies => (RuleActionGroup.lists, 2),
  DiveCollection.courses => (RuleActionGroup.lists, 3),
  DiveCollection.equipment => (RuleActionGroup.equipment, 0),
  DiveCollection.equipmentSets => (RuleActionGroup.equipment, 1),
};

RuleActionSlot siteCollectionSlot(SiteCollection c) => switch (c) {
  SiteCollection.siteTypes => (RuleActionGroup.lists, 0),
  SiteCollection.tags => (RuleActionGroup.lists, 1),
};

RuleActionSlot? _slotOf(RuleActionTemplate t) {
  if (t.diveField case final f?) return diveFieldSlot(f);
  if (t.siteField case final f?) return siteFieldSlot(f);
  final collection = switch ((t.diveCollection, t.siteCollection)) {
    (final c?, _) => diveCollectionSlot(c),
    (_, final c?) => siteCollectionSlot(c),
    _ => null,
  };
  if (collection != null) {
    final (group, rank) = collection;
    return (group, rank * 2 + (t.mode?.index ?? 0));
  }
  return t.subject == RuleSubject.dives
      ? (RuleActionGroup.notes, 0)
      : (RuleActionGroup.description, 0);
}

List<RuleActionTemplate> _allTemplates(RuleSubject subject) =>
    switch (subject) {
      RuleSubject.dives => [
        for (final c in DiveCollection.values)
          for (final m in MembershipMode.values)
            RuleActionTemplate.diveMembership(c, m),
        const RuleActionTemplate.append(RuleSubject.dives),
        for (final f in kRuleSettableDiveFields)
          RuleActionTemplate.diveField(f),
      ],
      RuleSubject.sites => [
        for (final c in SiteCollection.values)
          for (final m in MembershipMode.values)
            RuleActionTemplate.siteMembership(c, m),
        const RuleActionTemplate.append(RuleSubject.sites),
        for (final f in SiteRuleField.values) RuleActionTemplate.siteField(f),
      ],
    };

/// The picker's headings for a [subject] rule, each with its entries in
/// rank order. Groups without an entry are left out.
List<RuleActionSection> ruleActionSections(RuleSubject subject) {
  final byGroup = <RuleActionGroup, List<(int, RuleActionTemplate)>>{};
  for (final t in _allTemplates(subject)) {
    final slot = _slotOf(t);
    // A settable field without a slot is a bug the groups test reports.
    if (slot == null) continue;
    (byGroup[slot.$1] ??= []).add((slot.$2, t));
  }
  return [
    for (final g in RuleActionGroup.values)
      if (byGroup[g] case final entries?)
        RuleActionSection(g, [
          for (final e in [...entries]..sort((a, b) => a.$1.compareTo(b.$1)))
            e.$2,
        ]),
  ];
}

/// [sections] narrowed to [query]: an entry matches on its picker label or
/// its full label, and a match on the group name keeps the whole group.
/// Case and accents are ignored; an empty query keeps everything.
List<RuleActionSection> filterRuleActionSections(
  List<RuleActionSection> sections,
  String query,
  AppLocalizations l,
) {
  final q = foldForSearch(query.trim());
  if (q.isEmpty) return sections;
  bool hit(String s) => foldForSearch(s).contains(q);
  return [
    for (final s in sections)
      if (hit(s.group.localizedName(l)))
        s
      else if ([
            for (final t in s.templates)
              if (hit(t.pickerLabel(l)) || hit(t.label(l))) t,
          ]
          case final kept when kept.isNotEmpty)
        RuleActionSection(s.group, kept),
  ];
}
