import 'package:submersion/core/domain/catalogue_seen.dart';
import 'package:submersion/core/utils/geo_math.dart';
import 'package:submersion/features/dive_sites/domain/catalogue_gaps/catalogue_gap_field.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_catalogue_answers.dart';
import 'package:submersion/features/dive_sites/domain/services/catalogue_site_mapping.dart';
import 'package:submersion/features/dive_sites/domain/services/catalogue_site_visibility.dart';

/// A catalogue record's change to a value a linked site holds (issue
/// #5218): what the record said when the diver last saw it ([was]), what it
/// says now ([now]) and the site's value ([yours]), each in the canonical
/// form of [siteCatalogueValue]. It starts ticked when the site's value is
/// the old one.
typedef SiteFieldUpdate = ({
  Object was,
  Object now,
  Object yours,
  bool startTicked,
});

/// The key under which `seen` keeps the sea name a fill wrote in the
/// diver's place-name language, beside the record's own English one, so a
/// taken value is recognised later.
const kSeenBodyOfWaterShown = 'bodyOfWaterShown';

String? _text(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

List<Object?>? _depth(double? min, double? max) =>
    min == null && max == null ? null : [min, max];

List<String>? _sorted(Iterable<String> values) {
  final list = values.toList()..sort();
  return list.isEmpty ? null : list;
}

/// [field] of [record] (or of [site], whose types are [typeIds]) in the form
/// `seen` remembers and the update compares: depth as the min and max pair,
/// lists sorted, text trimmed, the website as the fill writes it. Null when
/// empty, and always for the position, which is never an update.
Object? siteCatalogueValue(
  CatalogueGapField field, {
  DiveSite? site,
  CatalogueSite? record,
  Set<String> typeIds = const {},
}) {
  if (record != null) {
    return switch (field) {
      CatalogueGapField.position => null,
      CatalogueGapField.depth => _depth(record.minDepth, record.maxDepth),
      CatalogueGapField.country => _text(record.country),
      CatalogueGapField.region => _text(record.region),
      CatalogueGapField.city => _text(record.locality),
      CatalogueGapField.island => _text(record.island),
      CatalogueGapField.bodyOfWater => _text(record.bodyOfWater),
      CatalogueGapField.waterType => record.waterType?.name,
      CatalogueGapField.siteTypes => _sorted(record.typeIds),
      CatalogueGapField.entry => _sorted(
        record.entryMethods.map((m) => m.name),
      ),
      CatalogueGapField.difficulty => record.difficulty?.name,
      CatalogueGapField.hazards => _text(record.hazards),
      CatalogueGapField.description => _text(record.description),
      CatalogueGapField.website => catalogueWebsiteText(record.website),
    };
  }
  if (site == null) return null;
  return switch (field) {
    CatalogueGapField.position => null,
    CatalogueGapField.depth => _depth(site.minDepth, site.maxDepth),
    CatalogueGapField.country => _text(site.country),
    CatalogueGapField.region => _text(site.region),
    CatalogueGapField.city => _text(site.city),
    CatalogueGapField.island => _text(site.island),
    CatalogueGapField.bodyOfWater => _text(site.bodyOfWater),
    CatalogueGapField.waterType => site.waterType?.name,
    CatalogueGapField.siteTypes => _sorted(typeIds),
    CatalogueGapField.entry => _sorted(site.entryMethods.map((m) => m.name)),
    CatalogueGapField.difficulty => site.difficulty?.name,
    CatalogueGapField.hazards => _text(site.hazards),
    CatalogueGapField.description => _text(site.description),
    CatalogueGapField.website => _text(site.website),
  };
}

/// What the diver sees of [record], as `seen` remembers it: every field it
/// states except the position. With [bodyOfWaterShown], the sea name a
/// fill wrote in the diver's language is kept beside the record's own.
Map<String, Object> siteCatalogueSeenValues(
  CatalogueSite record, {
  String? bodyOfWaterShown,
}) => {
  for (final field in CatalogueGapField.values)
    field.name: ?siteCatalogueValue(field, record: record),
  if (_text(bodyOfWaterShown) case final shown?)
    if (shown != _text(record.bodyOfWater)) kSeenBodyOfWaterShown: shown,
};

/// The updates [record] offers [site], a site linked to it, whose types are
/// [siteTypeIds] (issue #5218).
///
/// A field is an update when the record states it now, the diver last saw
/// a different value there, and the site holds a value of its own that is
/// not the new one; it starts ticked when the site's value is the old one.
/// A field the record newly states or no longer states, an empty field (a
/// gap, offered by `catalogueOfferFor`) and the position are never
/// updates; place fields follow the place rule. Only a catalogue dated
/// [catalogueDate], no older than the one the diver last saw, offers any.
///
/// Site types live beside the site and the diver may add their own, so the
/// site's value is only its types the record ever stated (the old ones or
/// the new): a type the diver added never makes an update start unticked.
Map<CatalogueGapField, SiteFieldUpdate> catalogueUpdatesFor(
  DiveSite site, {
  required CatalogueSite record,
  required Set<String> siteTypeIds,
  required DateTime? catalogueDate,
}) {
  final seen = site.catalogueAnswers.seen[record.id];
  if (site.catalogueId != record.id ||
      seen == null ||
      !catalogueMayUse(catalogueDate, seen)) {
    return const {};
  }
  final siteAt = site.location;
  final recordAt = record.location;
  final atRecordsPlace =
      siteAt == null ||
      (recordAt != null &&
          distanceMeters(siteAt, recordAt) <= kCataloguePairRadiusMeters);
  final updates = <CatalogueGapField, SiteFieldUpdate>{};
  for (final field in CatalogueGapField.values) {
    if (field == CatalogueGapField.position) continue;
    if (!atRecordsPlace && CatalogueGapField.place.contains(field)) continue;
    final now = siteCatalogueValue(field, record: record);
    final was = seen.values[field.name];
    if (now == null || was == null || catalogueSeenEquals(now, was)) continue;
    if (field == CatalogueGapField.siteTypes &&
        (was is! List || now is! List)) {
      continue;
    }
    final yours = field == CatalogueGapField.siteTypes
        ? _sorted(
            siteTypeIds.where(
              (id) => (was as List).contains(id) || (now as List).contains(id),
            ),
          )
        : siteCatalogueValue(field, site: site);
    if (yours == null || catalogueSeenEquals(yours, now)) continue;
    final shown = field == CatalogueGapField.bodyOfWater
        ? seen.values[kSeenBodyOfWaterShown]
        : null;
    updates[field] = (
      was: was,
      now: now,
      yours: yours,
      startTicked:
          catalogueSeenEquals(yours, was) || catalogueSeenEquals(yours, shown),
    );
  }
  return updates;
}

/// The site's types once it takes the record's [now] types in place of
/// [was]: the new ones are added, and only an old one the record dropped is
/// removed. A type the diver added stays.
Set<String> siteTypesAfterUpdate({
  required Set<String> current,
  required List<Object?> was,
  required List<Object?> now,
}) => {
  for (final id in current)
    if (!was.contains(id) || now.contains(id)) id,
  ...now.whereType<String>(),
};

/// [answers] with what the diver saw of [record] (issue #5218), once they
/// answered about it: every field it states, dated [catalogueDate].
///
/// The fields in [unsettled] keep what was remembered of them, so an update
/// the diver has not answered stays offered. Linking ([linking]) starts
/// afresh, and what was remembered of any other record is dropped. With
/// [bodyOfWaterShown], the sea name the fill wrote in the diver's language
/// is kept beside the record's. Nothing is written when [catalogueDate] is
/// unknown or older than the one the diver last saw the record in.
SiteCatalogueAnswers siteAnswersSeeing(
  SiteCatalogueAnswers answers,
  CatalogueSite record, {
  required bool linking,
  required DateTime? catalogueDate,
  Set<CatalogueGapField> unsettled = const {},
  String? bodyOfWaterShown,
}) {
  final base = answers.withSeenOnlyFor(linking ? null : record.id);
  final before = base.seen[record.id];
  if (catalogueDate == null || !catalogueMayUse(catalogueDate, before)) {
    return base;
  }
  final skipped = linking
      ? const <String>{}
      : {for (final f in unsettled) f.name};
  final now = siteCatalogueSeenValues(
    record,
    bodyOfWaterShown: bodyOfWaterShown,
  );
  final sea = CatalogueGapField.bodyOfWater.name;
  final settlesSea = !skipped.contains(sea);
  // The sea name shown before goes only when the sea it named is settled
  // to another value, or a new shown name replaces it.
  final dropsShown =
      settlesSea &&
      (!catalogueSeenEquals(before?.values[sea], now[sea]) ||
          now.containsKey(kSeenBodyOfWaterShown));
  final values = <String, Object>{
    for (final MapEntry(:key, :value) in (before?.values ?? const {}).entries)
      if (!(dropsShown && key == kSeenBodyOfWaterShown)) key: value,
    for (final MapEntry(:key, :value) in now.entries)
      if (!skipped.contains(key) &&
          !(key == kSeenBodyOfWaterShown && !settlesSea))
        key: value,
  };
  return base.copyWith(
    seen: {
      ...base.seen,
      record.id: CatalogueSeen(
        asOf: before != null && before.asOf.isAfter(catalogueDate)
            ? before.asOf
            : catalogueDate.toUtc(),
        values: values,
      ),
    },
  );
}
