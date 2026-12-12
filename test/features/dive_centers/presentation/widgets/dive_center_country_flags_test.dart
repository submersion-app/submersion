import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/pages/dive_center_detail_page.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_list_item.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dense_dive_center_list_tile.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_list_content.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/country_flag.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

/// Dive center rows and the detail header show the center's country flag,
/// read from its country text, behind the Dive Centers switch (issue #5333).
DiveCenter _center({String? city = 'Cozumel', String? country = 'Mexico'}) {
  final now = DateTime(2026);
  return DiveCenter(
    id: 'c1',
    name: 'Dressel Divers',
    city: city,
    country: country,
    createdAt: now,
    updatedAt: now,
  );
}

Finder _flag(String code) =>
    find.byWidgetPredicate((w) => w is CountryFlag && w.code == code);

final _pin = find.byIcon(Icons.location_on_outlined);

void main() {
  final rows = <String, Widget Function(DiveCenter)>{
    'detailed': (c) => DiveCenterListItem(center: c),
    'compact': (c) => DiveCenterListItem(center: c, mode: ListViewMode.compact),
    'dense': (c) => DenseDiveCenterListTile(center: c, diveCount: 3),
  };

  Future<void> pumpRow(
    WidgetTester tester,
    Widget row, {
    required bool flags,
  }) async {
    await tester.pumpWidget(
      testApp(
        overrides: [
          diveCenterDiveCountProvider.overrideWith((ref, id) => 3),
          showDiveCenterCountryFlagsProvider.overrideWithValue(flags),
        ],
        child: row,
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final entry in rows.entries) {
    group('${entry.key} row', () {
      testWidgets('shows the country flag', (tester) async {
        await pumpRow(tester, entry.value(_center()), flags: true);
        expect(_flag('MX'), findsOneWidget);
        expect(find.text('Cozumel, Mexico'), findsOneWidget);
      });

      testWidgets('shows none with the switch off', (tester) async {
        await pumpRow(tester, entry.value(_center()), flags: false);
        expect(find.byType(CountryFlag), findsNothing);
        expect(find.text('Cozumel, Mexico'), findsOneWidget);
      });

      testWidgets('shows none for a country it cannot read', (tester) async {
        await pumpRow(
          tester,
          entry.value(_center(country: 'Atlantis')),
          flags: true,
        );
        expect(find.byType(CountryFlag), findsNothing);
      });
    });
  }

  testWidgets('dense row: a truncated location starts right after the flag', (
    tester,
  ) async {
    final center = _center(city: 'Cozumel, Quintana Roo, San Miguel');
    await pumpRow(tester, rows['dense']!(center), flags: true);
    final paragraph = tester.renderObject<RenderParagraph>(
      find.text(center.fullLocationString!),
    );
    expect(paragraph.didExceedMaxLines, isTrue);
    expect(
      paragraph.getOffsetForCaret(const TextPosition(offset: 0), Rect.zero).dx,
      closeTo(0, 0.5),
    );
  });

  testWidgets('dense row: a truncated location without a flag keeps the '
      'column edge', (tester) async {
    final center = _center(city: 'Cozumel, Quintana Roo, San Miguel');
    await pumpRow(tester, rows['dense']!(center), flags: false);
    final text = find.text(center.fullLocationString!);
    final paragraph = tester.renderObject<RenderParagraph>(text);
    expect(paragraph.didExceedMaxLines, isTrue);
    final glyphsEnd = paragraph
        .getBoxesForSelection(
          TextSelection(
            baseOffset: 0,
            extentOffset: center.fullLocationString!.length,
          ),
        )
        .map((box) => box.right)
        .reduce((a, b) => a > b ? a : b);
    final column = find.ancestor(
      of: text,
      matching: find.byWidgetPredicate((w) => w is SizedBox && w.width == 100),
    );
    // The last drawn glyph ends at the column's edge, in line with the
    // other rows' locations.
    expect(
      tester.getTopLeft(text).dx + glyphsEnd,
      closeTo(tester.getTopRight(column).dx, 0.5),
    );
  });

  group('detailed row pin', () {
    testWidgets('the flag takes the pin\'s place', (tester) async {
      await pumpRow(tester, rows['detailed']!(_center()), flags: true);
      expect(_pin, findsNothing);
    });

    testWidgets('the pin returns with the switch off', (tester) async {
      await pumpRow(tester, rows['detailed']!(_center()), flags: false);
      expect(_pin, findsOneWidget);
    });

    testWidgets('the pin stays for a country it cannot read', (tester) async {
      await pumpRow(
        tester,
        rows['detailed']!(_center(country: 'Atlantis')),
        flags: true,
      );
      expect(_pin, findsOneWidget);
    });
  });

  group('detail header', () {
    setUp(setUpTestDatabase);
    tearDown(tearDownTestDatabase);

    Future<void> pumpDetail(
      WidgetTester tester, {
      required bool flags,
      String? city = 'Cozumel',
    }) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final center = await DiveCenterRepository().createDiveCenter(
        _center(city: city).copyWith(id: ''),
      );
      final overrides = await getBaseOverrides();
      final router = GoRouter(
        initialLocation: '/dive-centers/${center.id}',
        routes: [
          GoRoute(
            path: '/dive-centers/:id',
            builder: (_, s) =>
                DiveCenterDetailPage(centerId: s.pathParameters['id']!),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...overrides,
            showDiveCenterCountryFlagsProvider.overrideWithValue(flags),
          ],
          child: MaterialApp.router(
            locale: const Locale('en'),
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the flag takes the pin\'s place', (tester) async {
      await pumpDetail(tester, flags: true);
      expect(_flag('MX'), findsOneWidget);
      expect(_pin, findsNothing);
    });

    testWidgets('a city-only line still names the country to screen readers', (
      tester,
    ) async {
      // Disposed in finally: the end-of-test handle check runs before any
      // addTearDown callback.
      final semantics = tester.ensureSemantics();
      try {
        await pumpDetail(tester, flags: true);
        expect(find.bySemanticsLabel('Cozumel, Mexico'), findsOneWidget);
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('a line already showing the country is read once', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        await pumpDetail(tester, flags: true, city: null);
        expect(find.bySemanticsLabel(RegExp('Mexico, Mexico')), findsNothing);
        expect(_flag('MX'), findsOneWidget);
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('the pin returns with the switch off', (tester) async {
      await pumpDetail(tester, flags: false);
      expect(find.byType(CountryFlag), findsNothing);
      expect(_pin, findsOneWidget);
    });
  });
}
