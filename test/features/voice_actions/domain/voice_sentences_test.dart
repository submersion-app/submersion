import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/voice_actions/domain/voice_answer.dart';
import 'package:submersion/features/voice_actions/domain/voice_question.dart';
import 'package:submersion/features/voice_actions/domain/voice_sentences.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  const metric = UnitFormatter(AppSettings());
  // Ten past midnight, so a day count taken from hours would be wrong.
  final now = DateTime.utc(2026, 12, 23, 0, 10);

  Dive dive({
    required DateTime entry,
    String? site = 'Blue Hole',
    double? maxDepth = 18.3,
    Duration? runtime = const Duration(minutes: 42),
    Duration? bottomTime,
    DateTime? exit,
    bool isDraft = false,
  }) => Dive(
    id: 'd',
    dateTime: entry,
    entryTime: entry,
    exitTime: exit,
    site: site == null ? null : DiveSite(id: 's', name: site),
    maxDepth: maxDepth,
    runtime: runtime,
    bottomTime: bottomTime,
    isDraft: isDraft,
  );

  String say(Dive dive, {AppLocalizations? l10n, UnitFormatter? units}) =>
      lastDiveSentence(
        l10n: l10n ?? en,
        units: units ?? metric,
        dive: dive,
        nowWallClockUtc: now,
      );

  final threeDaysAgo = DateTime.utc(2026, 12, 20, 10);

  group('the last dive', () {
    test('names the day, the site, the depth and the runtime', () {
      expect(
        say(dive(entry: threeDaysAgo)),
        '3 days ago at Blue Hole, 18.3 m, 42 minutes.',
      );
    });

    test('counts calendar days, not hours', () {
      expect(
        say(dive(entry: DateTime.utc(2026, 12, 22, 23, 30))),
        startsWith('Yesterday at Blue Hole'),
      );
    });

    test('says one minute in the singular', () {
      expect(
        say(dive(entry: threeDaysAgo, runtime: const Duration(minutes: 1))),
        endsWith('18.3 m, 1 minute.'),
      );
    });

    test('a dive with only a date is only a day', () {
      expect(
        say(
          dive(
            entry: DateTime.utc(2026, 12, 23),
            site: null,
            maxDepth: null,
            runtime: null,
          ),
        ),
        'Today.',
      );
    });

    test('leaves out what the dive does not have', () {
      expect(
        say(dive(entry: threeDaysAgo, site: null, runtime: null)),
        '3 days ago, 18.3 m.',
      );
      expect(
        say(dive(entry: threeDaysAgo, site: '  ', maxDepth: null)),
        '3 days ago, 42 minutes.',
      );
      expect(
        say(dive(entry: threeDaysAgo, maxDepth: 0, runtime: Duration.zero)),
        '3 days ago at Blue Hole.',
      );
    });

    test('names the date from the 31st day on', () {
      final day30 = DateTime.utc(2026, 11, 23, 10);
      final day31 = DateTime.utc(2026, 11, 22, 10);
      expect(say(dive(entry: day30)), startsWith('30 days ago at'));
      expect(
        say(dive(entry: day31)),
        startsWith('On ${metric.formatDate(day31)} at Blue Hole'),
      );
    });

    test('uses the diver depth unit', () {
      expect(
        say(
          dive(entry: threeDaysAgo),
          units: const UnitFormatter(AppSettings(depthUnit: DepthUnit.feet)),
        ),
        contains('60.0 ft'),
      );
    });

    test('does not report bottom time or a draft as a runtime', () {
      expect(
        say(
          dive(
            entry: threeDaysAgo,
            runtime: null,
            bottomTime: const Duration(minutes: 40),
          ),
        ),
        isNot(contains('minute')),
      );
      expect(
        say(
          dive(
            entry: threeDaysAgo,
            runtime: null,
            exit: threeDaysAgo.add(const Duration(minutes: 50)),
            isDraft: true,
          ),
        ),
        isNot(contains('minute')),
      );
    });
  });

  test('the yearly count', () {
    expect(
      divesThisYearSentence(en, 0),
      "You haven't logged any dives this year.",
    );
    expect(divesThisYearSentence(en, 1), "You've logged 1 dive this year.");
    expect(divesThisYearSentence(en, 24), "You've logged 24 dives this year.");
  });

  test('each reason for not answering has its own sentence', () {
    final reasons = VoiceAnswerKind.values.where(
      (k) => k != VoiceAnswerKind.answered,
    );
    final sentences = {for (final k in reasons) voiceRefusalSentence(en, k)};
    expect(sentences, hasLength(reasons.length));
    expect(
      voiceRefusalSentence(en, VoiceAnswerKind.locked),
      'Submersion is locked. Open the app to see your dives.',
    );
    expect(
      () => voiceRefusalSentence(en, VoiceAnswerKind.answered),
      throwsArgumentError,
    );
  });

  test('a question is found by its wire name', () {
    for (final q in VoiceQuestion.values) {
      expect(VoiceQuestion.fromWireName(q.wireName), q);
    }
    expect(VoiceQuestion.fromWireName('nope'), isNull);
    expect(VoiceQuestion.fromWireName(null), isNull);
  });

  for (final locale in AppLocalizations.supportedLocales) {
    test('every sentence reads cleanly in $locale', () {
      final l10n = lookupAppLocalizations(locale);
      final sentences = [
        for (final days in [0, 1, 2, 3, 11, 40])
          say(
            dive(entry: now.subtract(Duration(days: days))),
            l10n: l10n,
          ),
        for (final minutes in [1, 2, 3, 42])
          say(
            dive(
              entry: threeDaysAgo,
              runtime: Duration(minutes: minutes),
            ),
            l10n: l10n,
          ),
        for (final n in [0, 1, 2, 3, 11, 100]) divesThisYearSentence(l10n, n),
        for (final k in VoiceAnswerKind.values)
          if (k != VoiceAnswerKind.answered) voiceRefusalSentence(l10n, k),
      ];
      for (final s in sentences) {
        expect(s.trim(), isNotEmpty);
        expect(s, isNot(matches(RegExp(r'[{}]|null|, ,|,,|\.\.'))));
      }
      expect(sentences.first, contains('Blue Hole'));
      expect(divesThisYearSentence(l10n, 24), contains('24'));
    });
  }
}
