import 'package:submersion/core/constants/certification_enums.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/domain/entities/currency_event.dart';
import 'package:submersion/features/certifications/domain/entities/currency_pref.dart';
import 'package:submersion/features/certifications/domain/entities/currency_rule.dart';

/// A built-in rule that took one agency over from another built-in rule.
typedef InheritedCurrencyScope = ({String from, CertificationAgency agency});

/// Built-in rules keyed by id, each with the rule and agency it took over
/// (issue #5735). VDST left more_agencies_refresher for its own
/// vdst_refresher at v459, so what a diver logged or set against
/// more_agencies_refresher on a VDST card still counts for vdst_refresher:
/// a refresher course, a mute, an interval override. Nothing stored is
/// rewritten; the engine reads the old rows on the new rule's behalf.
const Map<String, InheritedCurrencyScope> kInheritedCurrencyScopes = {
  'vdst_refresher': (
    from: 'more_agencies_refresher',
    agency: CertificationAgency.vdst,
  ),
};

bool _holds(Certification cert, CertificationAgency agency) =>
    cert.credentials.any((c) => CertificationAgency.fromId(c.agency) == agency);

Set<String> _holders(
  List<Certification> certifications,
  CertificationAgency agency,
) => {
  for (final c in certifications)
    if (_holds(c, agency)) c.id,
};

/// [events] plus, for each event logged against a rule another built-in
/// took over, on a card holding the agency it took, the same event logged
/// against the rule that took it.
List<CurrencyEvent> withInheritedEvents(
  List<CurrencyEvent> events,
  List<Certification> certifications,
) {
  final inherited = <CurrencyEvent>[];
  for (final MapEntry(key: ruleId, value: scope)
      in kInheritedCurrencyScopes.entries) {
    final holders = _holders(certifications, scope.agency);
    for (final e in events) {
      if (e.ruleId == scope.from && holders.contains(e.certificationId)) {
        inherited.add(e.copyWith(ruleId: ruleId));
      }
    }
  }
  return inherited.isEmpty ? events : [...events, ...inherited];
}

/// [prefs] plus, for each pref of a rule another built-in took over, on a
/// card holding the agency it took, the same pref for the rule that took
/// it. A pref the card already has for that rule wins.
List<CurrencyPref> withInheritedPrefs(
  List<CurrencyPref> prefs,
  List<Certification> certifications,
) {
  final own = {for (final p in prefs) (p.certificationId, p.ruleId)};
  final inherited = <CurrencyPref>[];
  for (final MapEntry(key: ruleId, value: scope)
      in kInheritedCurrencyScopes.entries) {
    final holders = _holders(certifications, scope.agency);
    for (final p in prefs) {
      if (p.ruleId == scope.from &&
          holders.contains(p.certificationId) &&
          !own.contains((p.certificationId, ruleId))) {
        inherited.add(p.copyWith(ruleId: ruleId));
      }
    }
  }
  return inherited.isEmpty ? prefs : [...prefs, ...inherited];
}

/// [matched] without a built-in that took an agency over, on a card where
/// the diver's own copy of the rule it took it from still matches a
/// credential of that agency. The copy already stands for it there, with
/// the diver's own interval; keeping both would show the card twice.
List<CurrencyRule> withoutInheritedDoubles(
  Certification cert,
  List<CurrencyRule> matched,
  bool Function(CurrencyRule rule, CertificationCredential credential) matches,
) {
  final covered = {
    for (final MapEntry(key: ruleId, value: scope)
        in kInheritedCurrencyScopes.entries)
      if (matched.any(
        (r) =>
            !r.isBuiltIn &&
            r.supersedesRuleId == scope.from &&
            cert.credentials.any(
              (c) =>
                  CertificationAgency.fromId(c.agency) == scope.agency &&
                  matches(r, c),
            ),
      ))
        ruleId,
  };
  if (covered.isEmpty) return matched;
  return [
    for (final r in matched)
      if (!(r.isBuiltIn && covered.contains(r.id))) r,
  ];
}
