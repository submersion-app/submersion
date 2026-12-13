import 'package:submersion/core/constants/dive_field.dart';

/// What a dive card's title shows for a dive the diver has named: the name,
/// with the site on its own line below (issue #5470).
class NamedDiveTitle {
  /// The dive's name, already trimmed.
  final String name;

  /// The site for the line under the name, or null when the dive has no
  /// site, so the card draws no empty line.
  final String? site;

  const NamedDiveTitle({required this.name, this.site});

  @override
  bool operator ==(Object other) =>
      other is NamedDiveTitle && other.name == name && other.site == site;

  @override
  int get hashCode => Object.hash(name, site);

  @override
  String toString() => 'NamedDiveTitle($name, $site)';
}

/// The name-over-site title for a dive card, or null when the card keeps
/// today's title.
///
/// It applies only when the title slot names the dive's place: the default
/// Site Name slot, or the Dive Name slot (which falls back to the site).
/// [effectiveName] is the dive's name with a blank one as null, so a dive
/// named only with spaces reads as unnamed.
NamedDiveTitle? namedDiveTitle({
  required DiveField titleField,
  String? effectiveName,
  String? siteName,
}) {
  if (effectiveName == null) return null;
  if (titleField != DiveField.siteName && titleField != DiveField.diveName) {
    return null;
  }
  final site = siteName?.trim();
  return NamedDiveTitle(
    name: effectiveName,
    site: site == null || site.isEmpty ? null : site,
  );
}
