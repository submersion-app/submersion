/// Every table a query can root at or reach through a relation.
///
/// The first nine are list subjects (they get a query entry point on their
/// list page, PRs 1 to 4 of #2365). The rest are child tables reachable only
/// through a relation.
enum QuerySubject {
  dives,
  sites,
  equipment,
  trips,
  buddies,
  centers,
  certifications,
  courses,
  species,
  tags,
  diveTypes,
  computers,
  tanks,
  weights,
  customFields,
  sightings,
  media,
  equipmentAttributes,

  /// Site classification types (#1765), a relation target of sites.
  siteTypes,

  /// A dive's safety review findings (#2195), a relation target of dives.
  findings,

  /// Custom certification agencies (issue #690): name-only, for resolving
  /// typed and spoken agency values. No registry entity; never a query root
  /// or a relation target.
  certificationAgencies,

  /// Custom certification levels (issue #690): name-only, as above.
  certificationLevels,

  /// Records with no list query of their own: global search roots at them
  /// (#3882).
  equipmentSets,
  documents,
  divePlans,
  gpsTracks,
  navTracks,

  /// The diver's own per-dive roles (#4409), a relation target of dives
  /// (`dives.myRole`). Last, so no earlier subject's index moves.
  diveRoles,

  /// The diver's buddy groups (#5814), a relation target of buddies
  /// (`buddies.groups`). Last, so no earlier subject's index moves.
  buddyGroups,
}
