import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/training/domain/flag_catalogue.dart';
import 'package:submersion/features/training/presentation/flag_strings.dart';
import 'package:submersion/features/training/presentation/pages/flags_page.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/master_detail/pane_header_bar.dart';

import '../../../../helpers/mock_providers.dart';

Future<AppLocalizations> _pump(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1,
  Locale locale = const Locale('en'),
  bool embedded = false,
  ThemeData? theme,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
      ],
      child: MaterialApp(
        theme: theme,
        home: FlagsPage(embedded: embedded),
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return AppLocalizations.delegate.load(locale);
}

Finder get _list => find.byKey(const ValueKey('flags_list'));

Future<void> _scrollTo(WidgetTester tester, Finder finder) =>
    tester.scrollUntilVisible(
      finder,
      300,
      maxScrolls: 400,
      scrollable: find.descendant(of: _list, matching: find.byType(Scrollable)),
    );

Finder _card(String id) => find.byKey(ValueKey('flag_card_$id'));

Finder _inCard(String id, Finder matching) =>
    find.descendant(of: _card(id), matching: matching);

void main() {
  testWidgets('shows the note first, then the four groups in order, then the '
      'sources line', (tester) async {
    final l10n = await _pump(tester);

    var lastTop = tester
        .getRect(find.text(l10n.training_flags_briefingNote))
        .top;
    for (final group in FlagGroup.values) {
      final title = find.text(flagGroupTitle(l10n, group));
      await _scrollTo(tester, title);
      final top = tester.getRect(title).top;
      if (group == FlagGroup.diveFlags) expect(top, greaterThan(lastTop));
      lastTop = top;
    }
    await _scrollTo(tester, find.text(l10n.training_flags_sources));
    expect(
      tester.getRect(find.text(l10n.training_flags_sources)).top,
      greaterThan(tester.getRect(_card(kFlagCatalogue.last.id)).bottom),
    );
  });

  testWidgets('a card for every entry with its name and meaning; a where line '
      'only on regional entries', (tester) async {
    final l10n = await _pump(tester);

    for (final e in kFlagCatalogue) {
      await _scrollTo(tester, _card(e.id));
      final t = flagText(l10n, e);
      expect(_inCard(e.id, find.text(t.name)), findsOneWidget, reason: e.id);
      expect(_inCard(e.id, find.text(t.means)), findsOneWidget, reason: e.id);
      expect(
        _inCard(e.id, find.byType(Text)),
        findsNWidgets(e.regional ? 3 : 2),
        reason: e.id,
      );
      if (e.regional) {
        expect(_inCard(e.id, find.text(t.where!)), findsOneWidget);
      }
    }
  });

  testWidgets('dive and beach flags sit in a 3:2 frame, code flags in a '
      'square one, boat signals in a 3:4 one', (tester) async {
    await _pump(tester);

    const expected = {
      FlagGroup.diveFlags: 3 / 2,
      FlagGroup.boatSignals: 3 / 4,
      FlagGroup.codeFlags: 1.0,
      FlagGroup.beachFlags: 3 / 2,
    };
    for (final e in kFlagCatalogue) {
      await _scrollTo(tester, _card(e.id));
      final frame = tester.widget<AspectRatio>(
        _inCard(e.id, find.byType(AspectRatio)),
      );
      expect(frame.aspectRatio, expected[e.group], reason: e.id);
      final image = tester.widget<Image>(_inCard(e.id, find.byType(Image)));
      expect(image.fit, BoxFit.contain, reason: '${e.id} shown whole');
    }
  });

  testWidgets('night lights sit on the night plate, flags on the light plate, '
      'in dark mode', (tester) async {
    await _pump(tester, theme: ThemeData.dark());

    Color plateOf(String id) {
      final box = tester.widget<DecoratedBox>(
        _inCard(id, find.byKey(const ValueKey('reference_picture_backing'))),
      );
      return (box.decoration as BoxDecoration).color!;
    }

    await _scrollTo(tester, _card('night_lights'));
    expect(plateOf('night_lights'), AppColors.nightArtworkPlate);
    expect(plateOf('day_shape'), AppColors.artworkPlate);
    await _scrollTo(tester, _card('victor'));
    expect(plateOf('victor'), AppColors.artworkPlate);
  });

  testWidgets('cards in a row start their text level', (tester) async {
    final l10n = await _pump(tester);

    await _scrollTo(tester, _card('night_lights'));
    double titleTop(String id) => tester
        .getRect(
          _inCard(
            id,
            find.text(
              flagText(
                l10n,
                kFlagCatalogue.singleWhere((e) => e.id == id),
              ).name,
            ),
          ),
        )
        .top;
    expect(titleTop('night_lights'), titleTop('day_shape'));
    // A tall N over C beside a square flag in the code flags group.
    await _scrollTo(tester, _card('november_charlie'));
    expect(titleTop('november_charlie'), titleTop('whiskey'));
  });

  testWidgets('phone at text scale 2 in German lays out without overflow', (
    tester,
  ) async {
    await _pump(
      tester,
      size: const Size(360, 780),
      textScale: 2,
      locale: const Locale('de'),
    );

    await _scrollTo(tester, _card(kFlagCatalogue.last.id));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Arabic lays out right to left', (tester) async {
    final l10n = await _pump(tester, locale: const Locale('ar'));

    expect(
      Directionality.of(tester.element(_card('alpha'))),
      TextDirection.rtl,
    );
    expect(flagText(l10n, kFlagCatalogue.first).name, contains('A'));
    // A name short enough for one line shows which edge text starts from.
    final oscar = kFlagCatalogue.singleWhere((e) => e.id == 'oscar');
    await _scrollTo(tester, _card('oscar'));
    final title = tester.getRect(
      _inCard('oscar', find.text(flagText(l10n, oscar).name)),
    );
    final card = tester.getRect(_card('oscar'));
    expect(
      card.right - title.right,
      lessThan(title.left - card.left),
      reason: 'the name sits against the right edge',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('on its own page: an app bar titled Flags and shapes', (
    tester,
  ) async {
    final l10n = await _pump(tester);

    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text(l10n.training_reference_flags_title),
      ),
      findsOneWidget,
    );
    expect(find.byType(PaneHeaderBar), findsNothing);
  });

  testWidgets('in the desktop pane: a pane header titled Flags and shapes', (
    tester,
  ) async {
    final l10n = await _pump(
      tester,
      size: const Size(1400, 900),
      embedded: true,
    );

    expect(
      find.descendant(
        of: find.byType(PaneHeaderBar),
        matching: find.text(l10n.training_reference_flags_title),
      ),
      findsOneWidget,
    );
    expect(find.byType(AppBar), findsNothing);
    final handle = tester.ensureSemantics();
    await tester.pump();
    expect(
      tester.getSemantics(find.text(l10n.training_reference_flags_title)),
      isSemantics(isHeader: true),
    );
    handle.dispose();
  });
}
