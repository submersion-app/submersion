import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/training/domain/signal_catalogue.dart';
import 'package:submersion/features/training/presentation/reference_topics.dart';
import 'package:submersion/features/training/presentation/signal_strings.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  for (final locale in AppLocalizations.supportedLocales) {
    test('every signal and group has its words in $locale', () async {
      final l10n = await AppLocalizations.delegate.load(locale);
      for (final e in kSignalCatalogue) {
        final t = signalText(l10n, e);
        for (final s in [t.name, t.how, t.means]) {
          expect(s.trim(), isNotEmpty, reason: '$locale ${e.id}');
        }
      }
      for (final g in SignalGroup.values) {
        expect(signalGroupTitle(l10n, g).trim(), isNotEmpty);
      }
      expect(l10n.nav_reference.trim(), isNotEmpty);
      for (final topic in ReferenceTopic.values) {
        expect(referenceTopicTitle(l10n, topic).trim(), isNotEmpty);
        expect(referenceTopicSubtitle(l10n, topic).trim(), isNotEmpty);
      }
      expect(l10n.training_reference_pickTopic.trim(), isNotEmpty);
      expect(l10n.training_signals_briefingNote.trim(), isNotEmpty);
      expect(l10n.training_signals_credit, contains('CC BY-SA 3.0'));
      // The four drawn tiles are Submersion's, not from Commons.
      expect(l10n.training_signals_credit, contains('Wikimedia Commons'));
      expect(l10n.training_signals_credit, contains('Submersion'));
    });
  }

  test('an id the catalogue lacks is an error, not a blank card', () async {
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    expect(
      () => signalText(en, const SignalEntry('nope', SignalGroup.basics)),
      throwsArgumentError,
    );
  });

  test('other languages are translated, not English fallbacks', () async {
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    for (final locale in AppLocalizations.supportedLocales) {
      if (locale.languageCode == 'en') continue;
      final l10n = await AppLocalizations.delegate.load(locale);
      for (final e in kSignalCatalogue) {
        expect(
          signalText(l10n, e).how,
          isNot(signalText(en, e).how),
          reason: '$locale ${e.id}',
        );
        expect(
          signalText(l10n, e).means,
          isNot(signalText(en, e).means),
          reason: '$locale ${e.id}',
        );
      }
      expect(
        l10n.training_signals_briefingNote,
        isNot(en.training_signals_briefingNote),
      );
      for (final topic in ReferenceTopic.values) {
        expect(
          referenceTopicSubtitle(l10n, topic),
          isNot(referenceTopicSubtitle(en, topic)),
          reason: '$locale ${topic.id}',
        );
      }
      expect(l10n.nav_reference, isNot(en.nav_reference), reason: '$locale');
    }
  });

  test('English words match the RSTC signals', () async {
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    SignalText of(String id) =>
        signalText(en, kSignalCatalogue.singleWhere((e) => e.id == id));
    expect(of('up').how, contains('thumb pointing up'));
    expect(of('light_emergency').how, startsWith('Rapidly'));
    // The RSTC reserve signal, as its illustration shows: a fist held up
    // steady, palm side forward, not pressed to the chest.
    expect(of('low_on_air').how, contains('palm side forward'));
    expect(of('low_on_air').how, isNot(contains('against')));
    expect(signalGroupTitle(en, SignalGroup.light), 'Light signals');
  });
}
