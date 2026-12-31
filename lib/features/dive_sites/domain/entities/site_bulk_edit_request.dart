import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart'
    show DiveSite, DiveSitesCompanion;
import 'package:submersion/shared/bulk_edit/bulk_membership_editor.dart';

/// How an entry or exit methods edit is applied to each selected site.
enum SiteMethodsMode { add, remove, replace }

/// One entry or exit methods change across the selected sites (#1973).
/// Methods are a list on each site's row, so the change is worked out per
/// site from the list it already holds.
class SiteMethodsOp {
  final SiteMethodsMode mode;
  final List<EntryMethod> methods;

  const SiteMethodsOp({required this.mode, required this.methods});

  /// [current] after this change: an add appends what is missing in the
  /// order picked, keeping the site's own order first; a remove drops the
  /// named methods; a replace is exactly [methods], so an empty replace
  /// clears.
  List<EntryMethod> applyTo(List<EntryMethod> current) => switch (mode) {
    SiteMethodsMode.add => [
      ...current,
      for (final m in methods.toSet())
        if (!current.contains(m)) m,
    ],
    SiteMethodsMode.remove => [
      for (final m in current)
        if (!methods.contains(m)) m,
    ],
    SiteMethodsMode.replace => methods.toSet().toList(),
  };
}

/// One bulk edit of sites (#1973).
///
/// [siteIds] are the sites to write, already narrowed to those the profile
/// may edit. [scalars] holds only the switched-on columns among country,
/// region, city, island, body of water, water type and difficulty. The
/// country code and the entry and exit method columns are never in it: they
/// depend on each site's stored values, so the service derives them per
/// site ([countryChanged], [entryMethods], [exitMethods]).
class SiteBulkEditRequest {
  final List<String> siteIds;
  final DiveSitesCompanion scalars;

  /// Whether [scalars] carries the country, so each site's code is read
  /// afresh from it.
  final bool countryChanged;
  final SiteMethodsOp? entryMethods;
  final SiteMethodsOp? exitMethods;
  final MembershipDelta tags;
  final MembershipDelta types;

  const SiteBulkEditRequest({
    required this.siteIds,
    this.scalars = const DiveSitesCompanion(),
    this.countryChanged = false,
    this.entryMethods,
    this.exitMethods,
    this.tags = MembershipDelta.empty,
    this.types = MembershipDelta.empty,
  });

  /// True when the request would change nothing on any site.
  bool get isEmpty =>
      scalars.toColumns(false).isEmpty &&
      entryMethods == null &&
      exitMethods == null &&
      tags.isEmpty &&
      types.isEmpty;
}

/// What a bulk site edit needs to be undone: the row of each site it
/// wrote as it was, the columns whose value it changed on each (Drift names,
/// such as `country_code`), and the tag and type links of the ids it
/// touched.
class SiteBulkEditSnapshot {
  /// The rows of [writtenSiteIds] before the edit.
  final Map<String, DiveSite> priorRows;

  /// Per written site, the columns whose stored value the edit changed. A
  /// column it wrote with the value already there is not among them, so
  /// undo never puts it back over a later change.
  final Map<String, Set<String>> changedColumns;

  /// The sites whose row the edit wrote; a site it would not have changed
  /// is not among them, and undo leaves it alone.
  final Set<String> writtenSiteIds;

  /// The sites whose tag or type links the edit changed.
  final Set<String> tagChangedSiteIds;
  final Set<String> typeChangedSiteIds;

  final Map<String, List<String>> priorTagIds;
  final Map<String, List<String>> priorTypeIds;
  final List<String> touchedTagIds;
  final List<String> touchedTypeIds;

  /// The edited sites that belong to a shared site library, which undo
  /// stamps as the edit did.
  final Set<String> librarySiteIds;

  const SiteBulkEditSnapshot({
    this.priorRows = const {},
    this.changedColumns = const {},
    this.writtenSiteIds = const {},
    this.tagChangedSiteIds = const {},
    this.typeChangedSiteIds = const {},
    this.priorTagIds = const {},
    this.priorTypeIds = const {},
    this.touchedTagIds = const [],
    this.touchedTypeIds = const [],
    this.librarySiteIds = const {},
  });

  /// How many sites the edit changed in any way.
  int get changedSiteCount =>
      {...writtenSiteIds, ...tagChangedSiteIds, ...typeChangedSiteIds}.length;

  static const empty = SiteBulkEditSnapshot();
}
