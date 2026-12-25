import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/bulk_edit/bulk_edit_field_set.dart';
import 'package:submersion/features/rules/domain/entities/rule_action.dart';
import 'package:submersion/features/rules/domain/rule_field_value.dart';
import 'package:submersion/features/rules/domain/rule_subject.dart';
import 'package:submersion/features/rules/domain/site_rule_field.dart';
import 'package:submersion/features/rules/presentation/rule_action_groups.dart';
import 'package:submersion/features/rules/presentation/widgets/rule_action_picker_sheet.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The action picker's groups and their order (#5997).
void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final de = lookupAppLocalizations(const Locale('de'));

  List<String> keysOf(RuleSubject subject) => [
    for (final s in ruleActionSections(subject))
      for (final t in s.templates) t.key,
  ];

  List<String> labelsIn(RuleSubject subject, RuleActionGroup group) => [
    for (final s in ruleActionSections(subject))
      if (s.group == group)
        for (final t in s.templates) t.pickerLabel(en),
  ];

  test('every dive action sits in exactly one group', () {
    final expected = <String>{
      for (final c in DiveCollection.values)
        for (final m in MembershipMode.values)
          RuleActionTemplate.diveMembership(c, m).key,
      const RuleActionTemplate.append(RuleSubject.dives).key,
      for (final f in kRuleSettableDiveFields)
        RuleActionTemplate.diveField(f).key,
    };

    final keys = keysOf(RuleSubject.dives);

    expect(keys.toSet(), expected);
    expect(keys, hasLength(expected.length));
  });

  test('every site action sits in exactly one group', () {
    final expected = <String>{
      for (final c in SiteCollection.values)
        for (final m in MembershipMode.values)
          RuleActionTemplate.siteMembership(c, m).key,
      const RuleActionTemplate.append(RuleSubject.sites).key,
      for (final f in SiteRuleField.values) RuleActionTemplate.siteField(f).key,
    };

    final keys = keysOf(RuleSubject.sites);

    expect(keys.toSet(), expected);
    expect(keys, hasLength(expected.length));
  });

  test('fields a rule cannot set have no slot', () {
    for (final f in BulkField.values) {
      expect(
        diveFieldSlot(f) == null,
        !kRuleSettableDiveFields.contains(f),
        reason: f.name,
      );
    }
  });

  test('ruleActionTemplates follows the grouped order', () {
    expect([
      for (final t in ruleActionTemplates(RuleSubject.dives)) t.key,
    ], keysOf(RuleSubject.dives));
  });

  test('dive groups come in their display order', () {
    expect(
      [for (final s in ruleActionSections(RuleSubject.dives)) s.group],
      [
        RuleActionGroup.lists,
        RuleActionGroup.diveStats,
        RuleActionGroup.organization,
        RuleActionGroup.waterConditions,
        RuleActionGroup.weather,
        RuleActionGroup.decoComputer,
        RuleActionGroup.rebreather,
        RuleActionGroup.equipment,
        RuleActionGroup.notes,
      ],
    );
  });

  test('site groups come in their display order', () {
    expect(
      [for (final s in ruleActionSections(RuleSubject.sites)) s.group],
      [
        RuleActionGroup.lists,
        RuleActionGroup.location,
        RuleActionGroup.site,
        RuleActionGroup.accessSafety,
        RuleActionGroup.description,
      ],
    );
  });

  test('the rebreather group leads with the dive mode', () {
    expect(labelsIn(RuleSubject.dives, RuleActionGroup.rebreather), [
      'Dive mode',
      'Low setpoint',
      'High setpoint',
      'Deco setpoint',
      'Diluent (O2/He)',
      'Scrubber type',
      'Scrubber duration',
    ]);
  });

  test('the deco group keeps GF low before GF high', () {
    expect(labelsIn(RuleSubject.dives, RuleActionGroup.decoComputer), [
      'Dive computer model',
      'Deco algorithm',
      'GF low',
      'GF high',
      'Conservatism',
      'Altitude',
      'Surface pressure',
      'Surface interval',
    ]);
  });

  test('equipment collections share a group with exposure protection', () {
    expect(labelsIn(RuleSubject.dives, RuleActionGroup.equipment), [
      'Add equipment',
      'Remove equipment',
      'Add equipment sets',
      'Remove equipment sets',
      'Exposure protection',
    ]);
  });

  test('the dive lists group pairs add and remove', () {
    expect(labelsIn(RuleSubject.dives, RuleActionGroup.lists), [
      'Add dive types',
      'Remove dive types',
      'Add tags',
      'Remove tags',
      'Add buddies',
      'Remove buddies',
      'Add courses',
      'Remove courses',
    ]);
  });

  test('the site location group runs from country to body of water', () {
    expect(labelsIn(RuleSubject.sites, RuleActionGroup.location), [
      'Country',
      'Region',
      'City',
      'Island',
      'Body of water',
    ]);
  });

  test('a field entry drops the verb in the picker only', () {
    const t = RuleActionTemplate.diveField(BulkField.diveMode);

    expect(t.pickerLabel(en), 'Dive mode');
    expect(t.label(en), 'Set dive mode');
  });

  test('a picker label starts with a capital in German too', () {
    expect(
      const RuleActionTemplate.diveField(BulkField.setpointLow).pickerLabel(de),
      'Niedriger Setpoint',
    );
    expect(
      const RuleActionTemplate.diveField(
        BulkField.excludedFromStats,
      ).pickerLabel(de),
      'Von Statistiken ausgeschlossen',
    );
  });

  test('membership and append entries keep their full label', () {
    const add = RuleActionTemplate.diveMembership(
      DiveCollection.tags,
      MembershipMode.add,
    );
    const append = RuleActionTemplate.append(RuleSubject.sites);

    expect(add.pickerLabel(en), add.label(en));
    expect(append.pickerLabel(en), 'Append to description');
  });

  test('every group has a name in every language', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final l = lookupAppLocalizations(locale);
      for (final g in RuleActionGroup.values) {
        expect(g.localizedName(l), isNotEmpty, reason: '$locale ${g.name}');
      }
    }
  });

  group('a heading is found by the name the app gives its topic', () {
    void expectFound(
      RuleActionGroup group,
      RuleSubject subject,
      Locale locale,
      String Function(AppLocalizations l) term,
    ) {
      final l = lookupAppLocalizations(locale);
      final whole = ruleActionSections(
        subject,
      ).firstWhere((s) => s.group == group);
      final found = filterRuleActionSections(
        ruleActionSections(subject),
        term(l),
        l,
      ).where((s) => s.group == group);

      expect(
        found.expand((s) => s.templates).map((t) => t.key),
        whole.templates.map((t) => t.key),
        reason: '$locale: "${term(l)}" in "${group.localizedName(l)}"',
      );
    }

    for (final locale in AppLocalizations.supportedLocales) {
      test('$locale', () {
        expectFound(
          RuleActionGroup.weather,
          RuleSubject.dives,
          locale,
          (l) => l.diveLog_detail_subsection_weather,
        );
        expectFound(
          RuleActionGroup.rebreather,
          RuleSubject.dives,
          locale,
          (l) => l.query_dives_diveMode,
        );
        expectFound(
          RuleActionGroup.site,
          RuleSubject.sites,
          locale,
          (l) => l.navTrack_review_diveSite,
        );
      });
    }

    test('the Hebrew rebreather', () {
      expectFound(
        RuleActionGroup.rebreather,
        RuleSubject.dives,
        const Locale('he'),
        (l) => l.diveField_category_rebreather,
      );
    });
  });

  group('search', () {
    List<String> shown(RuleSubject subject, String query) => [
      for (final s in filterRuleActionSections(
        ruleActionSections(subject),
        query,
        en,
      ))
        for (final t in s.templates) t.pickerLabel(en),
    ];

    test('an empty query keeps every section', () {
      expect(
        filterRuleActionSections(
          ruleActionSections(RuleSubject.dives),
          '  ',
          en,
        ),
        hasLength(ruleActionSections(RuleSubject.dives).length),
      );
    });

    test('a group name shows the whole group', () {
      expect(
        shown(RuleSubject.dives, 'rebreather'),
        labelsIn(RuleSubject.dives, RuleActionGroup.rebreather),
      );
    });

    test('an entry name shows only that entry', () {
      expect(shown(RuleSubject.dives, 'swell'), ['Swell height']);
    });

    test('the full label with its verb still matches', () {
      expect(shown(RuleSubject.dives, 'set swell'), ['Swell height']);
    });

    test('a match keeps its group, others are dropped', () {
      final sections = filterRuleActionSections(
        ruleActionSections(RuleSubject.dives),
        'swell',
        en,
      );

      expect(
        [for (final s in sections) s.group],
        [RuleActionGroup.waterConditions],
      );
    });

    test('search ignores case and accents', () {
      expect(
        filterRuleActionSections(
          ruleActionSections(RuleSubject.dives),
          'bootskapitan',
          de,
        ).expand((s) => s.templates).map((t) => t.pickerLabel(de)),
        ['Bootskapitän'],
      );
    });

    test('a query without a match leaves nothing', () {
      expect(shown(RuleSubject.dives, 'zzzz'), isEmpty);
    });
  });
}
