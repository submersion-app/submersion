import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/training/domain/signal_catalogue.dart';
import 'package:submersion/features/training/presentation/pages/hand_signals_page.dart';
import 'package:submersion/features/training/presentation/signal_strings.dart';
import 'package:submersion/features/training/presentation/widgets/signal_card.dart';
import 'package:submersion/features/training/presentation/widgets/signal_group_grid.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/master_detail/pane_header_bar.dart';

import '../../../../helpers/mock_providers.dart';

Future<AppLocalizations> _pump(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1,
  Locale locale = const Locale('en'),
  bool embedded = false,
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
        home: HandSignalsPage(embedded: embedded),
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

Finder get _list => find.byKey(const ValueKey('hand_signals_list'));

/// Scrolls the list until [finder] shows. At large text in the test font
/// the list runs to tens of thousands of pixels, past the default 50 steps.
Future<void> _scrollTo(WidgetTester tester, Finder finder) =>
    tester.scrollUntilVisible(
      finder,
      300,
      maxScrolls: 400,
      scrollable: find.descendant(of: _list, matching: find.byType(Scrollable)),
    );

Finder _card(String id) => find.byKey(ValueKey('signal_card_$id'));

void main() {
  testWidgets('shows the briefing note first, then every group in order', (
    tester,
  ) async {
    final l10n = await _pump(tester);

    final note = tester.getRect(find.text(l10n.training_signals_briefingNote));
    var lastTop = note.top;
    for (final group in SignalGroup.values) {
      final title = find.text(signalGroupTitle(l10n, group));
      await _scrollTo(tester, title);
      final top = tester.getRect(title).top;
      if (group == SignalGroup.basics) {
        expect(top, greaterThan(lastTop));
      }
      lastTop = top;
    }
  });

  testWidgets('shows a card with its words for every signal', (tester) async {
    final l10n = await _pump(tester);

    for (final e in kSignalCatalogue) {
      await _scrollTo(tester, _card(e.id));
      final t = signalText(l10n, e);
      for (final s in [t.name, t.how, t.means]) {
        expect(
          find.descendant(of: _card(e.id), matching: find.text(s)),
          findsOneWidget,
          reason: '${e.id}: $s',
        );
      }
    }
  });

  testWidgets('the credit line closes the list', (tester) async {
    final l10n = await _pump(tester);

    await _scrollTo(tester, find.text(l10n.training_signals_credit));
    final credit = tester.getRect(find.text(l10n.training_signals_credit));
    final lastCard = tester.getRect(_card(kSignalCatalogue.last.id));
    expect(credit.top, greaterThan(lastCard.bottom));
  });

  testWidgets('phone at text scale 2 lays out without overflow', (
    tester,
  ) async {
    await _pump(tester, size: const Size(360, 780), textScale: 2);

    await _scrollTo(tester, _card(kSignalCatalogue.last.id));
    expect(tester.takeException(), isNull);
  });

  testWidgets('cards in one row share a height with long German text', (
    tester,
  ) async {
    await _pump(tester, size: const Size(360, 780), locale: const Locale('de'));

    final ok = tester.getRect(_card('ok'));
    final problem = tester.getRect(_card('problem'));
    expect(problem.top, ok.top, reason: 'two to a row on a phone');
    expect(problem.height, ok.height);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tablet-width window adds columns before a card grows past '
      'its maximum width', (tester) async {
    // 680 wide leaves 648 for the grid: two columns would make each card
    // over 300 wide.
    await _pump(tester, size: const Size(680, 900));

    for (final id in ['ok', 'problem', 'up']) {
      expect(
        tester.getSize(_card(id)).width,
        lessThanOrEqualTo(kSignalCardMaxWidth),
        reason: id,
      );
    }
  });

  testWidgets('on its own page: an app bar titled Hand signals', (
    tester,
  ) async {
    final l10n = await _pump(tester);

    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text(l10n.training_reference_handSignals_title),
      ),
      findsOneWidget,
    );
    expect(find.byType(PaneHeaderBar), findsNothing);
  });

  testWidgets('in the desktop pane: a header titled Hand signals and four or '
      'more cards a row', (tester) async {
    final l10n = await _pump(
      tester,
      size: const Size(1400, 900),
      embedded: true,
    );

    expect(
      find.descendant(
        of: find.byType(PaneHeaderBar),
        matching: find.text(l10n.training_reference_handSignals_title),
      ),
      findsOneWidget,
    );
    expect(find.byType(AppBar), findsNothing);
    final handle = tester.ensureSemantics();
    await tester.pump();
    expect(
      tester.getSemantics(find.text(l10n.training_reference_handSignals_title)),
      isSemantics(isHeader: true),
      reason: 'the pane names its topic as a heading',
    );
    handle.dispose();
    final top = tester.getRect(_card('ok')).top;
    for (final id in ['problem', 'up', 'down']) {
      expect(tester.getRect(_card(id)).top, top, reason: id);
    }
  });

  testWidgets('a card reads as one node: name, how and means', (tester) async {
    final l10n = await _pump(tester);
    final handle = tester.ensureSemantics();

    final t = signalText(l10n, kSignalCatalogue.first);
    // A merged node keeps its children's words in its data, not its own
    // label.
    final label = tester
        .getSemantics(find.byType(SignalCard).first)
        .getSemanticsData()
        .label;
    expect(label, contains(t.name));
    expect(label, contains(t.how));
    expect(label, contains(t.means));
    handle.dispose();
  });
}
