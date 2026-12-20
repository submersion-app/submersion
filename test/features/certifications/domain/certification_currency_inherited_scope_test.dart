import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/domain/entities/credential_currency.dart';
import 'package:submersion/features/certifications/domain/entities/currency_event.dart';
import 'package:submersion/features/certifications/domain/entities/currency_pref.dart';
import 'package:submersion/features/certifications/domain/entities/currency_rule.dart';
import 'package:submersion/features/certifications/domain/entities/dive_activity_index.dart';
import 'package:submersion/features/certifications/domain/services/certification_currency_engine.dart';

/// VDST left more_agencies_refresher for its own vdst_refresher (issue
/// #5735). What a diver logged or set against the old rule on a VDST card
/// still counts, and a diver's own copy of the old rule does not double up
/// with the new one. The CMAS brevet a VDST grade includes, added as a
/// second credential, brings no rule of its own.
final _t0 = DateTime(2026);

Certification _cert(
  String id,
  CertificationAgency agency,
  CertificationLevel level,
) => Certification(
  id: id,
  name: id,
  agency: agency.name,
  level: level.name,
  createdAt: _t0,
  updatedAt: _t0,
);

CurrencyRule _rule(
  String id, {
  required List<CertificationAgency> agencies,
  required List<CertificationLevel> levels,
  int lapse = 365,
  bool builtIn = true,
  String? supersedes,
}) => CurrencyRule(
  id: id,
  name: id,
  clockKind: CurrencyClockKind.activity,
  agencies: agencies,
  levels: levels,
  lapseDays: lapse,
  leadDays: 185,
  isBuiltIn: builtIn,
  supersedesRuleId: supersedes,
  createdAt: _t0,
  updatedAt: _t0,
);

CurrencyPref _pref(String certId, String ruleId, {bool muted = false}) =>
    CurrencyPref(
      id: '$certId-$ruleId',
      certificationId: certId,
      ruleId: ruleId,
      muted: muted,
      createdAt: _t0,
      updatedAt: _t0,
    );

CurrencyEvent _event(String certId, DateTime date, String ruleId) =>
    CurrencyEvent(
      id: 'e-$certId-$ruleId',
      certificationId: certId,
      ruleId: ruleId,
      eventType: CurrencyEventType.refresher,
      eventDate: date,
      createdAt: _t0,
      updatedAt: _t0,
    );

void main() {
  final moreAgencies = _rule(
    'more_agencies_refresher',
    agencies: const [CertificationAgency.susv],
    levels: const [CertificationLevel.cmas2StarDiver],
  );
  final vdstRefresher = _rule(
    'vdst_refresher',
    agencies: const [CertificationAgency.vdst],
    levels: const [
      CertificationLevel.vdstDtsa2,
      CertificationLevel.cmas2StarDiver,
    ],
  );
  final legacyVdst = _cert(
    'v',
    CertificationAgency.vdst,
    CertificationLevel.cmas2StarDiver,
  );
  final susv = _cert(
    's',
    CertificationAgency.susv,
    CertificationLevel.cmas2StarDiver,
  );
  final longAgo = DiveActivityIndex(lastDiveAt: DateTime(2020, 1, 1));
  final now = DateTime(2026, 1, 1);

  List<CredentialCurrency> run({
    required List<Certification> certs,
    required List<CurrencyRule> rules,
    List<CurrencyPref> prefs = const [],
    List<CurrencyEvent> events = const [],
  }) => evaluateCurrency(
    certifications: certs,
    rules: rules,
    prefs: prefs,
    events: events,
    activity: longAgo,
    now: now,
  );

  test('a mute set on more_agencies_refresher carries to vdst_refresher', () {
    final s = run(
      certs: [legacyVdst],
      rules: [moreAgencies, vdstRefresher],
      prefs: [_pref('v', 'more_agencies_refresher', muted: true)],
    ).single;
    expect(s.rule.id, 'vdst_refresher');
    expect(s.muted, isTrue);
  });

  test("vdst_refresher's own pref wins over the inherited one", () {
    final s = run(
      certs: [legacyVdst],
      rules: [moreAgencies, vdstRefresher],
      prefs: [
        _pref('v', 'more_agencies_refresher', muted: true),
        _pref('v', 'vdst_refresher'),
      ],
    ).single;
    expect(s.muted, isFalse);
  });

  test('a refresher logged against more_agencies_refresher on a VDST card '
      'resets vdst_refresher', () {
    final s = run(
      certs: [legacyVdst],
      rules: [moreAgencies, vdstRefresher],
      events: [_event('v', DateTime(2025, 12, 1), 'more_agencies_refresher')],
    ).single;
    expect(s.origin, CurrencyAnchorOrigin.ledgerEvent);
    expect(s.severity, CurrencySeverity.current);
  });

  test("another agency's more_agencies_refresher event and pref stay its "
      'own', () {
    final statuses = run(
      certs: [legacyVdst, susv],
      rules: [moreAgencies, vdstRefresher],
      prefs: [_pref('s', 'more_agencies_refresher', muted: true)],
      events: [_event('s', DateTime(2025, 12, 1), 'more_agencies_refresher')],
    );
    final vdst = statuses.singleWhere((s) => s.certification.id == 'v');
    expect(vdst.rule.id, 'vdst_refresher');
    expect(vdst.muted, isFalse);
    expect(vdst.origin, CurrencyAnchorOrigin.lastDive);
    final other = statuses.singleWhere((s) => s.certification.id == 's');
    expect(other.rule.id, 'more_agencies_refresher');
    expect(other.muted, isTrue);
  });

  test('the CMAS credential a VDST grade implies adds no refresher of its '
      'own', () {
    final generic = _rule(
      'generic_refresher',
      agencies: const [CertificationAgency.cmas],
      levels: const [CertificationLevel.cmas2StarDiver],
    );
    final withPreset = Certification(
      id: 'p',
      name: 'p',
      agency: CertificationAgency.vdst.name,
      level: CertificationLevel.vdstDtsa2.name,
      additionalCredentials: const [
        CertificationCredential(agency: 'cmas', level: 'cmas2StarDiver'),
      ],
      createdAt: _t0,
      updatedAt: _t0,
    );
    final statuses = run(certs: [withPreset], rules: [generic, vdstRefresher]);
    expect(statuses.map((s) => s.rule.id), ['vdst_refresher']);
  });

  test('a CMAS credential the card does not imply still counts', () {
    final generic = _rule(
      'generic_refresher',
      agencies: const [CertificationAgency.cmas],
      levels: const [CertificationLevel.cmas3StarDiver],
    );
    final separate = Certification(
      id: 'q',
      name: 'q',
      agency: CertificationAgency.vdst.name,
      level: CertificationLevel.vdstDtsa2.name,
      additionalCredentials: const [
        CertificationCredential(agency: 'cmas', level: 'cmas3StarDiver'),
      ],
      createdAt: _t0,
      updatedAt: _t0,
    );
    final statuses = run(certs: [separate], rules: [generic, vdstRefresher]);
    expect(statuses.map((s) => s.rule.id).toSet(), {
      'generic_refresher',
      'vdst_refresher',
    });
  });

  test("a diver's own copy of more_agencies_refresher that still lists VDST "
      'stands for vdst_refresher on the cards it matches', () {
    final copy = _rule(
      'mine',
      agencies: const [CertificationAgency.susv, CertificationAgency.vdst],
      levels: const [CertificationLevel.cmas2StarDiver],
      lapse: 730,
      builtIn: false,
      supersedes: 'more_agencies_refresher',
    );
    final newVdst = _cert(
      'n',
      CertificationAgency.vdst,
      CertificationLevel.vdstDtsa2,
    );
    final statuses = run(
      certs: [legacyVdst, newVdst],
      rules: [moreAgencies, vdstRefresher, copy],
    );
    final legacy = statuses.where((s) => s.certification.id == 'v');
    expect(legacy.map((s) => s.rule.id), ['mine']);
    expect(legacy.single.lapseDays, 730);
    // The copy does not list the new VDST levels, so vdst_refresher still
    // covers a card saved with one.
    final fresh = statuses.where((s) => s.certification.id == 'n');
    expect(fresh.map((s) => s.rule.id), ['vdst_refresher']);
  });
}
