import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/theme/app_theme_registry.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/providers/certification_providers.dart';
import 'package:submersion/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/diver_passport/data/services/diver_edit_save_service.dart';
import 'package:submersion/features/diver_passport/presentation/pages/diver_passport_page.dart';
import 'package:submersion/features/diver_passport/presentation/widgets/passport_stamps.dart';
import 'package:submersion/features/diver_passport/presentation/widgets/passport_surface.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_pencil.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_bar.dart';

import '../../../helpers/global_test_defaults.dart';
import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';

Certification _cert(
  String id,
  String level, {
  String? number,
  String name = '',
  DateTime? expires,
}) => Certification(
  id: id,
  name: name,
  agency: 'padi',
  level: level,
  cardNumber: number,
  expiryDate: expires,
  createdAt: DateTime(2020),
  updatedAt: DateTime(2020),
);

Diver _diver({
  String name = 'Sam Reef',
  int? priorDives,
  int? priorSeconds,
  String? email,
  String? phone,
  String? social,
}) => Diver(
  id: 'd1',
  name: name,
  priorDiveCount: priorDives,
  priorDiveTimeSeconds: priorSeconds,
  email: email,
  phone: phone,
  socialHandle: social,
  birthYear: 1984,
  createdAt: DateTime(2020),
  updatedAt: DateTime(2020),
);

/// Records each sitting's save instead of writing it.
class _FakeSave implements DiverEditSaveService {
  _FakeSave({this.fails = false});

  final bool fails;
  final saved = <Diver>[];
  final cards = <Set<String>>[];

  @override
  Future<({Diver before, Diver after})?> save({
    required String diverId,
    required Diver Function(Diver stored) apply,
    required Iterable<String> changedCardIds,
  }) async {
    if (fails) throw StateError('disk full');
    final before = _diver(email: 'sam@example.com', phone: '123');
    final after = apply(before);
    saved.add(after);
    cards.add(changedCardIds.toSet());
    return (before: before, after: after);
  }
}

Future<void> _pump(
  WidgetTester tester, {
  Diver? diver,
  List<Certification> certs = const [],
  int dives = 5,
  int seconds = 9000,
  int sites = 3,
  Size size = const Size(390, 844),
  double textScale = 1,
  bool fails = false,
  DateTime? lastDive,
  _FakeSave? save,
  ThemeData? theme,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            // The banner's bubbles never settle.
            disableAnimations: true,
          ),
          child: theme == null
              ? const DiverPassportPage()
              : Theme(data: theme, child: const DiverPassportPage()),
        ),
      ),
      GoRoute(
        path: '/certifications/new',
        builder: (_, _) => const Scaffold(body: Text('NEW-CERT')),
      ),
      GoRoute(
        path: '/certifications/:id',
        builder: (_, state) =>
            Scaffold(body: Text('CERT ${state.pathParameters['id']}')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    testAppRouter(
      router: router,
      locale: const Locale('en'),
      overrides: [
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        certificationCatalogSyncProvider.overrideWithValue(
          CertificationCatalog.builtInOnly,
        ),
        if (save != null) diverEditSaveServiceProvider.overrideWithValue(save),
        currentDiverProvider.overrideWith((ref) async => diver),
        certificationMetadataProvider.overrideWith(
          (ref) async => fails ? throw StateError('boom') : certs,
        ),
        recentDivesProvider.overrideWith(
          (ref) async => [
            if (lastDive != null) Dive(id: 'last', dateTime: lastDive),
          ],
        ),
        diveStatisticsProvider.overrideWith(
          (ref) async => DiveStatistics(
            totalDives: dives,
            totalTimeSeconds: seconds,
            maxDepth: 0,
            avgMaxDepth: 0,
            totalSites: sites,
          ),
        ),
      ],
    ),
  );
  // Not pumpAndSettle: Riverpod retries a failed provider on a timer.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  testWidgets('shows the diver, totals and both lists', (tester) async {
    await _pump(
      tester,
      diver: _diver(),
      certs: [
        _cert('ow', 'openWater', number: '12345'),
        _cert('nx', 'nitrox', expires: DateTime(2011)),
      ],
    );
    expect(find.text('Sam Reef'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('2h 30m'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.textContaining('prior'), findsNothing);
    expect(find.text('CERTIFICATIONS'), findsOneWidget);
    expect(find.text('SPECIALTIES'), findsOneWidget);
    expect(find.text('No. 12345'), findsOneWidget);
    expect(find.text('Expired'), findsOneWidget);
    expect(find.byIcon(Icons.event_busy), findsOneWidget);
  });

  testWidgets('a desktop shows two facing pages, a phone one', (tester) async {
    final certs = [_cert('ow', 'openWater')];
    for (final (size, booklet) in [
      (const Size(1280, 800), true),
      (const Size(390, 844), false),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await _pump(tester, diver: _diver(), certs: certs, size: size);
      final name = tester.getRect(find.text('Sam Reef'));
      final stamps = tester.getRect(find.byType(PassportStampSection));
      expect(stamps.left > name.right, booklet);
      if (!booklet) expect(stamps.top, greaterThan(name.bottom));
    }
  });

  for (final preset in ['submersion', 'minimalist', 'deep']) {
    for (final brightness in Brightness.values) {
      testWidgets('takes its colours from $preset ${brightness.name}', (
        tester,
      ) async {
        final theme = AppThemeRegistry.resolveTheme(
          AppThemeRegistry.findById(preset),
          brightness,
        );
        await _pump(tester, diver: _diver(), theme: theme);
        final cover = tester.widget<ColoredBox>(
          find.byKey(PassportCover.bandKey),
        );
        expect(cover.color, theme.colorScheme.primary);
        final paper = tester.widget<Material>(
          find.byKey(PassportSurface.paperKey),
        );
        expect(paper.color, theme.colorScheme.surfaceContainerLow);
      });
    }
  }

  testWidgets('the header holds only the logo, the title and the app name', (
    tester,
  ) async {
    await _pump(tester, diver: _diver());
    final band = find.byKey(PassportCover.bandKey);
    Finder inBand(Finder matching) =>
        find.descendant(of: band, matching: matching);
    expect(inBand(find.byType(Image)), findsOneWidget);
    expect(
      tester.widgetList<Text>(inBand(find.byType(Text))).map((t) => t.data),
      ['DIVER PASSPORT', 'SUBMERSION'],
    );
  });

  testWidgets('names the highest level on the data page', (tester) async {
    await _pump(
      tester,
      diver: _diver(),
      certs: [_cert('ow', 'openWater'), _cert('dm', 'diveMaster')],
    );
    expect(find.text('HIGHEST LEVEL'), findsOneWidget);
    expect(find.text('Divemaster'), findsNWidgets(2));
  });

  testWidgets('names the highest level of each agency, ranking neither', (
    tester,
  ) async {
    await _pump(
      tester,
      diver: _diver(),
      certs: [
        _cert('r', 'rescue').copyWith(issueDate: DateTime(2014)),
        _cert(
          'n1',
          'ffessmN1',
        ).copyWith(agency: 'ffessm', issueDate: DateTime(2010)),
      ],
    );
    final value = tester.widget<Text>(find.textContaining('PADI Rescue'));
    expect(value.data!.split('\n'), [
      startsWith('PADI Rescue'),
      startsWith('FFESSM '),
    ]);
    // The foot strip names a level only when there is one to name.
    expect(find.textContaining(RegExp('\n5DIVES<<3SITES')), findsOneWidget);
  });

  testWidgets('a phone shows four stamps until asked for all', (tester) async {
    await _pump(
      tester,
      diver: _diver(),
      certs: [
        for (var i = 0; i < 9; i++)
          _cert('c$i', 'openWater', name: 'Card $i', number: '$i'),
      ],
    );
    expect(find.textContaining('No. '), findsNWidgets(4));
    await tester.ensureVisible(find.text('Show all 9'));
    await tester.tap(find.text('Show all 9'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No. '), findsNWidgets(9));
  });

  testWidgets('the foot strip is decoration, not read aloud', (tester) async {
    await _pump(tester, diver: _diver(name: 'Zoë de Vries'));
    expect(find.textContaining('D<<ZOE<DE<VRIES'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.textContaining('D<<ZOE'),
        matching: find.byType(ExcludeSemantics),
      ),
      findsWidgets,
    );
  });

  testWidgets('counts dives from before Submersion and says so', (
    tester,
  ) async {
    await _pump(tester, diver: _diver(priorDives: 200, priorSeconds: 3600));
    expect(find.text('205'), findsOneWidget);
    expect(find.text('5 logged + 200 prior'), findsOneWidget);
    expect(find.text('3h 30m'), findsOneWidget);
  });

  for (final (date, ago) in [
    (DateTime.utc(2026, 12, 24, 9), 'Today'),
    (DateTime.utc(2026, 12, 23, 23, 30), '1 day ago'),
    (DateTime.utc(2026, 9, 20), '3 months ago'),
    (DateTime.utc(2019, 12, 1), '7 years ago'),
  ]) {
    testWidgets('the last dive shows its date and "$ago"', (tester) async {
      await withClock(Clock.fixed(DateTime(2026, 12, 24, 18)), () async {
        await _pump(tester, diver: _diver(), lastDive: date);
      });
      expect(find.text('LAST DIVE'), findsOneWidget);
      expect(find.textContaining('${date.year}'), findsOneWidget);
      expect(find.textContaining(' · $ago'), findsOneWidget);
    });
  }

  testWidgets('with no logged dive there is no last dive line', (tester) async {
    await _pump(tester, diver: _diver(priorDives: 200));
    expect(find.text('LAST DIVE'), findsNothing);
  });

  testWidgets('lists the contact details that are filled in', (tester) async {
    await _pump(
      tester,
      diver: _diver(email: 'sam@example.com', phone: ' ', social: '@samreef'),
    );
    expect(find.text('sam@example.com'), findsOneWidget);
    expect(find.text('@samreef'), findsOneWidget);
    expect(find.byIcon(Icons.phone_outlined), findsNothing);
    expect(find.text('Not set'), findsNothing);
    // Asked for body estimates only, so never shown to others here.
    expect(find.textContaining('1984'), findsNothing);
  });

  testWidgets('with no contact details it says so', (tester) async {
    await _pump(tester, diver: _diver());
    expect(find.text('Not set'), findsOneWidget);
  });

  testWidgets('a certification can be added from its list', (tester) async {
    await _pump(tester, diver: _diver(), certs: [_cert('ow', 'openWater')]);
    await tester.ensureVisible(find.byTooltip('Add Certification'));
    await tester.tap(find.byTooltip('Add Certification'));
    await tester.pumpAndSettle();
    expect(find.text('NEW-CERT'), findsOneWidget);
  });

  testWidgets('a view-only browser offers no adding or unlocking', (
    tester,
  ) async {
    ViewOnlyMode.instance.debugActive = true;
    addTearDown(applyGlobalTestDefaults);

    await _pump(tester, diver: _diver(), certs: [_cert('c1', 'openWater')]);
    expect(find.text('Sam Reef'), findsWidgets);
    expect(find.byIcon(Icons.add), findsNothing);
    expect(find.byIcon(Icons.lock_outline), findsNothing);

    // A fresh tree, or the first pump's providers are kept.
    await tester.pumpWidget(const SizedBox());
    await _pump(tester, diver: _diver());
    expect(find.text('No certifications added yet'), findsOneWidget);
    expect(find.byIcon(Icons.add), findsNothing);
  });

  group('edits in place, as every record page does', () {
    Future<_FakeSave> open(
      WidgetTester tester, {
      bool saveFails = false,
    }) async {
      final save = _FakeSave(fails: saveFails);
      await _pump(
        tester,
        diver: _diver(email: 'sam@example.com', phone: '123'),
        save: save,
      );
      return save;
    }

    Future<void> unlockAndOpen(
      WidgetTester tester, [
      String card = 'Diver',
    ]) async {
      await tester.tap(find.byIcon(Icons.lock_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit $card'));
      await tester.pumpAndSettle();
    }

    Finder field(String name) => find.byKey(ValueKey('passport-edit-$name'));

    testWidgets('locked, it has the lock and no pencil', (tester) async {
      await open(tester);
      expect(find.byIcon(Icons.lock_outline), findsOneWidget);
      expect(find.byType(RecordPencilIcon), findsNothing);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('one Save writes both cards and locks again', (tester) async {
      final save = await open(tester);
      await unlockAndOpen(tester);
      expect(find.byType(RecordEditBar), findsOneWidget);
      await tester.enterText(field('name'), 'Sam Wreck');
      await tester.enterText(field('priorDives'), '200');
      await tester.enterText(field('priorHours'), '1');
      await tester.enterText(field('priorMinutes'), '30');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('Edit Personal Info'));
      await tester.tap(find.byTooltip('Edit Personal Info'));
      await tester.pumpAndSettle();
      await tester.enterText(field('phone'), '');
      await tester.pumpAndSettle();
      expect(save.saved, isEmpty);

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final saved = save.saved.single;
      expect(saved.name, 'Sam Wreck');
      expect(saved.priorDiveCount, 200);
      expect(saved.priorDiveTimeSeconds, 5400);
      expect(saved.phone, isNull);
      expect(saved.email, 'sam@example.com');
      expect(save.cards.single, {'header', 'personalInfo'});
      // The header reads as saved, its totals included.
      expect(find.byIcon(Icons.lock_outline), findsOneWidget);
      expect(find.text('Sam Wreck'), findsOneWidget);
      expect(find.text('205'), findsOneWidget);
      expect(find.text('4h 0m'), findsOneWidget);
    });

    testWidgets('the photo is picked in the header', (tester) async {
      await open(tester);
      await unlockAndOpen(tester);
      await tester.tap(field('photo'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
    });

    for (final (card, name, text, error) in [
      ('Diver', 'name', ' ', 'Name is required'),
      ('Diver', 'priorDives', '-3', 'Enter a valid number'),
      ('Diver', 'priorMinutes', '75', 'Enter a valid number'),
      ('Personal Info', 'email', 'nonsense', 'Enter a valid email'),
    ]) {
      testWidgets('"$text" as $name is refused', (tester) async {
        final save = await open(tester);
        await unlockAndOpen(tester, card);
        await tester.enterText(field(name), text);
        await tester.pumpAndSettle();
        expect(find.text(error), findsOneWidget);
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(save.saved, isEmpty);
        expect(find.byType(RecordEditBar), findsOneWidget);
      });
    }

    testWidgets('Cancel with nothing changed locks again', (tester) async {
      final save = await open(tester);
      await unlockAndOpen(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.lock_outline), findsOneWidget);
      expect(save.saved, isEmpty);
    });

    testWidgets('a failed save keeps what was typed', (tester) async {
      await open(tester, saveFails: true);
      await unlockAndOpen(tester);
      await tester.enterText(field('name'), 'Sam Wreck');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.byType(RecordEditBar), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('Sam Wreck'), findsWidgets);
    });
  });

  testWidgets('tapping a card opens it', (tester) async {
    await _pump(tester, diver: _diver(), certs: [_cert('ow', 'openWater')]);
    await tester.tap(find.text('Open Water').last);
    await tester.pumpAndSettle();
    expect(find.text('CERT ow'), findsOneWidget);
  });

  testWidgets('with no cards it offers to add one', (tester) async {
    await _pump(tester, diver: _diver(), dives: 0, seconds: 0, sites: 0);
    expect(find.text('No certifications added yet'), findsOneWidget);
    await tester.tap(find.text('Add Certification'));
    await tester.pumpAndSettle();
    expect(find.text('NEW-CERT'), findsOneWidget);
  });

  testWidgets('with every card switched off it says so', (tester) async {
    await _pump(
      tester,
      diver: _diver(),
      certs: [_cert('ow', 'openWater').copyWith(showInPassport: false)],
    );
    expect(
      find.text('All your certifications are hidden from the passport'),
      findsOneWidget,
    );
    expect(find.byType(PassportStampSection), findsNothing);
  });

  testWidgets('no diver profile and a failed read each say so', (tester) async {
    await _pump(tester);
    expect(find.textContaining('Add a diver profile'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await _pump(tester, diver: _diver(), fails: true);
    expect(find.textContaining('Something went wrong'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (size, scale) in [
    (const Size(320, 640), 1.0),
    (const Size(320, 640), 2.0),
    (const Size(1280, 800), 1.0),
  ]) {
    testWidgets('fits an experienced diver at ${size.width}, text x$scale', (
      tester,
    ) async {
      await _pump(
        tester,
        size: size,
        textScale: scale,
        diver: _diver(
          name: 'Maximiliana Wolfeschlegelsteinhausenbergerdorff',
          priorDives: 12000,
          priorSeconds: 40000000,
          email: 'maximiliana.wolfeschlegelstein@a-very-long-domain.example',
          phone: '+31 6 1234 5678 ext. 90123',
          social: '@maximiliana_wolfeschlegelsteinhausenbergerdorff',
        ),
        dives: 15000,
        seconds: 50000000,
        sites: 2500,
        lastDive: DateTime.utc(2019, 12, 1),
        certs: [
          for (var i = 0; i < 30; i++)
            _cert(
              'c$i',
              i.isEven ? 'openWater' : 'nitrox',
              name: 'A rather long custom certification name number $i',
              number: 'INTL-2019-0000000000-$i',
              expires: DateTime(2011),
            ),
        ],
      );
      expect(tester.takeException(), isNull);
      expect(find.text('27000'), findsOneWidget);
    });
  }
}
