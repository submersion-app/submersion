import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';

/// What the agency picker shows for one search and group (issue #1648): the
/// diver's custom agencies, the built-ins A to Z, then Other.
class AgencyPickerSections {
  const AgencyPickerSections({
    required this.yours,
    required this.builtIn,
    required this.other,
  });

  final List<AgencyEntry> yours;
  final List<AgencyEntry> builtIn;

  /// [CertificationAgency.other], or null when the filter hides it.
  final AgencyEntry? other;

  bool get isEmpty => yours.isEmpty && builtIn.isEmpty && other == null;
}

/// Filters [agencies] (a catalog's picker list) by [query], matched against
/// the acronym and the full name ignoring case and accents, and by [group].
/// A group shows only built-ins filed under it, so custom agencies and Other
/// appear only under All. [labelOf] gives the name a row shows, so a query
/// in the diver's language finds Other by its translated name.
AgencyPickerSections filterAgencies(
  List<AgencyEntry> agencies, {
  String query = '',
  AgencyGroup? group,
  String Function(AgencyEntry)? labelOf,
}) {
  final needle = _searchKey(query);
  bool matches(AgencyEntry e) {
    if (needle.isEmpty) return true;
    if (_searchKey(e.name).contains(needle)) return true;
    if (labelOf != null && _searchKey(labelOf(e)).contains(needle)) {
      return true;
    }
    final full = e.builtIn?.fullName ?? '';
    return full.isNotEmpty && _searchKey(full).contains(needle);
  }

  final yours = <AgencyEntry>[];
  final builtIn = <AgencyEntry>[];
  AgencyEntry? other;
  for (final e in agencies) {
    if (!matches(e)) continue;
    final b = e.builtIn;
    if (b == CertificationAgency.other) {
      if (group == null) other = e;
    } else if (b == null) {
      if (group == null) yours.add(e);
    } else if (group == null || b.groups.contains(group)) {
      builtIn.add(e);
    }
  }
  builtIn.sort((a, b) => compareTextForSort(a.name, b.name));
  return AgencyPickerSections(yours: yours, builtIn: builtIn, other: other);
}

final _separators = RegExp(r'[^\p{L}\p{N}]', unicode: true);

/// Case- and accent-folded text without spaces or punctuation, so 'nss cds'
/// and 'nsscds' both find NSS-CDS, and 'kdp cmas' finds KDP/CMAS.
String _searchKey(String text) => textSortKey(text).replaceAll(_separators, '');
