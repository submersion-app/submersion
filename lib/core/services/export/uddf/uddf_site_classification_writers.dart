import 'package:xml/xml.dart';

import 'package:submersion/core/services/export/uddf/uddf_tag_writers.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_dive_type_link.dart';
import 'package:submersion/features/site_types/domain/entities/site_type_entity.dart';

/// UDDF writers for dive site types and site tags (issue #1765), shared by
/// the full backup and the dives-only export so their two `<site>` builders
/// cannot drift apart (the #1735 lesson). UDDF has no standard element for
/// either; both are Submersion extensions the full importer reads back.
class UddfSiteClassificationWriters {
  const UddfSiteClassificationWriters._();

  /// Inside a `<site>`: the site's type slugs and tag references. Writes
  /// nothing for an unclassified site.
  static void writeSiteRefs(
    XmlBuilder builder, {
    required List<String> siteTypeIds,
    required List<String> tagIds,
  }) {
    if (siteTypeIds.isNotEmpty) {
      builder.element(
        'sitetypes',
        nest: () {
          for (final id in siteTypeIds) {
            builder.element('sitetyperef', nest: id);
          }
        },
      );
    }
    UddfTagWriters.writeTagRefs(builder, tagIds);
  }

  /// Inside `<applicationdata><submersion>`: the custom site types. Built-ins
  /// are referenced by slug and never defined; every install seeds them.
  static void writeCustomSiteTypeDefinitions(
    XmlBuilder builder,
    List<SiteTypeEntity> types,
  ) {
    final custom = types.where((t) => !t.isBuiltIn).toList();
    if (custom.isEmpty) return;
    builder.element(
      'sitetypes',
      nest: () {
        for (final type in custom) {
          builder.element(
            'sitetype',
            attributes: {'id': type.id},
            nest: () {
              builder.element('name', nest: type.name);
              builder.element('sortorder', nest: type.sortOrder.toString());
            },
          );
        }
      },
    );
  }

  /// Inside a `<site>`: the site's own dive type list (issue #2026). Written
  /// only when the site has one; an empty element is an empty list, which
  /// differs from no element (the site follows its types).
  static void writeSiteDiveTypes(XmlBuilder builder, List<String>? ids) {
    if (ids == null) return;
    builder.element(
      'sitedivetypes',
      nest: () {
        for (final id in ids) {
          builder.element('divetyperef', nest: id);
        }
      },
    );
  }

  /// Inside `<applicationdata><submersion>`: the diver's edits to which
  /// dive types each site type adds (issue #2026). Ids are slugs for
  /// built-ins and the file's own ids for custom types, which the importer
  /// maps as it maps every other reference.
  static void writeSiteTypeDiveTypeLinks(
    XmlBuilder builder,
    List<SiteTypeDiveTypeLink> links,
  ) {
    if (links.isEmpty) return;
    builder.element(
      'sitetypedivetypes',
      nest: () {
        for (final link in links) {
          builder.element(
            'link',
            attributes: {
              'sitetype': link.siteTypeId,
              'divetype': link.diveTypeId,
              'linked': link.linked.toString(),
            },
          );
        }
      },
    );
  }
}
