import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_shared_dives_section.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/dive_number_badge_expectations.dart';
import '../../../../helpers/mock_providers.dart';

Future<void> _pumpSection(WidgetTester tester, List<Dive> dives) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        diveIdsForBuddyProvider(
          'b1',
        ).overrideWith((ref) async => [for (final d in dives) d.id]),
        divesForBuddyProvider('b1').overrideWith((ref) async => dives),
      ],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: BuddySharedDivesSection(buddyId: 'b1'),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('rows show the measured runtime, as the trip Dives tab does', (
    tester,
  ) async {
    await _pumpSection(tester, [
      Dive(
        id: 'a',
        diveNumber: 3,
        dateTime: DateTime(2026, 3, 8, 9),
        runtime: const Duration(minutes: 52),
        bottomTime: const Duration(minutes: 47),
      ),
    ]);

    expect(find.text('52 min'), findsOneWidget);
    expect(find.textContaining('47'), findsNothing);
  });

  testWidgets('a dive without a site reads as an unknown site', (tester) async {
    final handle = tester.ensureSemantics();
    await _pumpSection(tester, [
      Dive(id: 'a', diveNumber: 3, dateTime: DateTime(2026, 3, 8, 9)),
    ]);

    expect(find.text('Unknown Site'), findsOneWidget);
    // The row's own label is one line of the merged node it joins.
    expect(
      find.bySemanticsLabel(RegExp(r'(^|\n)Dive 3 at Unknown Site(\n|$)')),
      findsOneWidget,
    );
    handle.dispose();
  });

  // A row is its own screen reader button. Without a container, a lone row
  // merged into the card's node, so the "Shared Dives" heading read as part
  // of the button that opens the dive.
  testWidgets('a lone row is its own button, apart from the card heading', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pumpSection(tester, [
      Dive(id: 'a', diveNumber: 3, dateTime: DateTime(2026, 3, 8, 9)),
    ]);

    final node = tester.getSemantics(
      find.bySemanticsLabel(RegExp(r'(^|\n)Dive 3 at Unknown Site')),
    );
    expect(node.label, startsWith('Dive 3 at Unknown Site'));
    expect(node.label, isNot(contains('Shared Dives')));
    expect(node.flagsCollection.isButton, isTrue);
    // The label already names the number and site; the badge and title are
    // not read a second time.
    expect(node.label, isNot(contains('#3')));
    expect('Unknown Site'.allMatches(node.label), hasLength(1));
    handle.dispose();
  });

  // #4497: the badge was a fixed 40 point box, so a four digit dive number
  // wrapped onto two lines in the shared dives card.
  testWidgets('dive numbers past 999 stay on one line in their badges', (
    tester,
  ) async {
    final dives = [
      Dive(id: 'a', diveNumber: 1234, dateTime: DateTime(2026, 3, 8, 14)),
      Dive(id: 'b', diveNumber: 999, dateTime: DateTime(2026, 3, 7, 9)),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          diveIdsForBuddyProvider('b1').overrideWith((ref) async => ['a', 'b']),
          divesForBuddyProvider('b1').overrideWith((ref) async => dives),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: BuddySharedDivesSection(buddyId: 'b1'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expectDiveNumberOnOneLineInBadge(tester, '#1234');
    expectDiveNumberOnOneLineInBadge(tester, '#999');
  });
  // Under the test font every glyph is a full square, as wide as a large
  // accessibility text size makes them. The heading and the "View All" link
  // shared one row that could not give, and overflowed a narrow phone.
  testWidgets('the heading and View All fit a narrow phone', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.reset);
    await _pumpSection(tester, [
      Dive(id: 'a', diveNumber: 3, dateTime: DateTime(2026, 3, 8, 9)),
    ]);

    expect(tester.takeException(), isNull);
    expect(find.text('Shared Dives'), findsOneWidget);
    expect(find.text('View All (1)'), findsOneWidget);
    // The link drops under the heading rather than off the card.
    final card = tester.getRect(find.byType(Card));
    expect(
      tester.getRect(find.text('View All (1)')).right,
      lessThanOrEqualTo(card.right),
    );
  });

  testWidgets('with room, View All sits beside the heading', (tester) async {
    await _pumpSection(tester, [
      Dive(id: 'a', diveNumber: 3, dateTime: DateTime(2026, 3, 8, 9)),
    ]);

    expect(
      tester.getCenter(find.text('View All (1)')).dy,
      moreOrLessEquals(
        tester.getCenter(find.text('Shared Dives')).dy,
        epsilon: 1,
      ),
    );
    expect(
      tester.getTopLeft(find.text('View All (1)')).dx,
      greaterThan(tester.getTopRight(find.text('Shared Dives')).dx),
    );
    // At the card's trailing edge, inside its 16 point padding.
    expect(
      tester.getRect(find.byType(TextButton)).right,
      moreOrLessEquals(
        tester.getRect(find.byType(Card)).right - 4 - 16,
        epsilon: 1,
      ),
    );
  });

  // Issue #5470: a named dive goes by its name, as its card in the Dives tab
  // does; its site moves to the date line so the row stays two lines.
  group('named dive', () {
    Dive named({String? name = 'Deep Dive #3', String? site = 'Reef'}) => Dive(
      id: 'a',
      diveNumber: 3,
      name: name,
      dateTime: DateTime(2026, 3, 8, 9),
      site: site == null ? null : DiveSite(id: 's1', name: site),
    );

    testWidgets('shows the name, then the site beside the date', (
      tester,
    ) async {
      await _pumpSection(tester, [named()]);

      expect(find.text('Deep Dive #3'), findsOneWidget);
      expect(find.text('Reef'), findsOneWidget);
      expect(find.text('· Mar 8, 2026'), findsOneWidget);
      // The site sits on the date line, below the name.
      expect(
        tester.getTopLeft(find.text('Reef')).dy,
        greaterThan(tester.getTopLeft(find.text('Deep Dive #3')).dy),
      );
    });

    testWidgets('a long site shortens before the date does', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(700, 800);
      addTearDown(tester.view.reset);
      await _pumpSection(tester, [
        named(site: 'San Francisco Wall on the far side of the island'),
      ]);

      final site = tester.renderObject<RenderParagraph>(
        find
            .descendant(
              of: find.text('San Francisco Wall on the far side of the island'),
              matching: find.byType(RichText),
            )
            .first,
      );
      expect(site.didExceedMaxLines, isTrue);
      final date = tester.renderObject<RenderParagraph>(
        find
            .descendant(
              of: find.text('· Mar 8, 2026'),
              matching: find.byType(RichText),
            )
            .first,
      );
      expect(date.didExceedMaxLines, isFalse);
      expect(date.size.width, date.getMaxIntrinsicWidth(double.infinity));
    });

    testWidgets('an unnamed dive keeps its site title and bare date', (
      tester,
    ) async {
      await _pumpSection(tester, [named(name: '  ')]);

      expect(find.text('Reef'), findsOneWidget);
      expect(find.text('Mar 8, 2026'), findsOneWidget);
    });

    testWidgets('a named dive without a site shows the date alone', (
      tester,
    ) async {
      await _pumpSection(tester, [named(site: null)]);

      expect(find.text('Deep Dive #3'), findsOneWidget);
      expect(find.text('Mar 8, 2026'), findsOneWidget);
      expect(find.textContaining('Unknown Site'), findsNothing);
    });

    // A dive with no number has no "Dive N at Site" label to name its site,
    // so the site on the date line must stay readable.
    testWidgets('a row without a dive number still reads its site', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pumpSection(tester, [
        Dive(
          id: 'a',
          name: 'Deep Dive #3',
          dateTime: DateTime(2026, 3, 8, 9),
          site: const DiveSite(id: 's1', name: 'Reef'),
        ),
      ]);

      final node = tester.getSemantics(
        find.bySemanticsLabel(RegExp(r'^Deep Dive #3')),
      );
      expect(node.label, contains('Reef'));
      expect('Deep Dive #3'.allMatches(node.label), hasLength(1));
      handle.dispose();
    });

    testWidgets('the row reads its name first', (tester) async {
      final handle = tester.ensureSemantics();
      await _pumpSection(tester, [named()]);

      final node = tester.getSemantics(
        find.bySemanticsLabel(RegExp(r'^Deep Dive #3, Dive 3 at Reef')),
      );
      expect(node.flagsCollection.isButton, isTrue);
      expect('Deep Dive #3'.allMatches(node.label), hasLength(1));
      // The site on the date line is not read a second time.
      expect('Reef'.allMatches(node.label), hasLength(1));
      handle.dispose();
    });
  });
}
