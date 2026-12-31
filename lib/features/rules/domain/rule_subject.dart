import 'package:submersion/core/query/domain/query_subject.dart';

/// What a logbook rule applies to (#3513). Fixed once the rule exists: its
/// condition and actions are written for one subject.
enum RuleSubject {
  dives,
  sites;

  QuerySubject get querySubject => switch (this) {
    RuleSubject.dives => QuerySubject.dives,
    RuleSubject.sites => QuerySubject.sites,
  };
}

/// When a rule runs on its own. Running on demand is always possible and is
/// not a trigger.
///
/// [afterEdit] (#4411) runs a rule on a dive or site a hand save made newly
/// match its condition: one it matched before the save is left alone. A
/// condition that reads what its own action writes can still be made true
/// by removing that value ("not of type Wreck", then Wreck taken off), and
/// the rule then puts it back.
enum RuleTrigger { afterImport, afterManualCreate, afterEdit }

/// What started one run of the rules, as the history shows it.
enum RuleRunTrigger {
  imported,
  createdByHand,
  onDemandAll,
  onDemandSelection,
  edited,
}

/// Reads the stored comma-joined trigger names, dropping any this version
/// does not know (a newer app may add triggers).
Set<RuleTrigger> parseRuleTriggers(String stored) => {
  for (final name in stored.split(','))
    for (final t in RuleTrigger.values)
      if (t.name == name.trim()) t,
};

/// The stored form of [triggers], in declaration order so equal sets store
/// equal strings. Names in [keeping] (the stored form being replaced) that
/// this version does not know stay, after them: a newer app's trigger must
/// survive an edit made here.
String formatRuleTriggers(Set<RuleTrigger> triggers, {String keeping = ''}) {
  final known = {for (final t in RuleTrigger.values) t.name};
  return [
    for (final t in RuleTrigger.values)
      if (triggers.contains(t)) t.name,
    for (final name in keeping.split(','))
      if (name.trim().isNotEmpty && !known.contains(name.trim())) name.trim(),
  ].join(',');
}
