import 'dart:async';

import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_diver_avatar.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_quick_actions_and_lights.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dashboard/presentation/widgets/hero_header.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

class _StubDiverListNotifier extends StateNotifier<AsyncValue<List<Diver>>>
    implements DiverListNotifier {
  _StubDiverListNotifier(List<Diver> divers) : super(AsyncValue.data(divers));

  @override
  Future<void> refresh() async {}
  @override
  Future<Diver> addDiver(Diver diver) async => diver;
  @override
  Future<void> updateDiver(Diver diver) async {}
  @override
  Future<DeleteDiverResult> deleteDiver(String id) async {
    return const DeleteDiverResult(
      reassignedTripsCount: 0,
      reassignedSitesCount: 0,
    );
  }

  @override
  Future<void> setAsDefault(String id) async {}
}

final _eric = Diver(
  id: '1',
  name: 'Eric Griffin',
  createdAt: DateTime(2026, 1, 1),
  updatedAt: DateTime(2026, 1, 1),
);

final _sam = Diver(
  id: '2',
  name: 'Sam Lee',
  createdAt: DateTime(2026, 1, 1),
  updatedAt: DateTime(2026, 1, 1),
);

void main() {
  Future<void> pumpHeader(
    WidgetTester tester, {
    required Future<Diver?> Function() diver,
    List<Diver>? divers,
    Future<Diver?> Function(String? id)? diverForId,
    double width = 500,
  }) async {
    // Two profiles by default: that is the case the avatar exists for.
    final allDivers = divers ?? [_eric, _sam];
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final overrides = await getBaseOverrides();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          divesProvider.overrideWith((ref) async => <Dive>[]),
          diveStatisticsProvider.overrideWith(
            (ref) async => DiveStatistics(
              totalDives: 0,
              totalTimeSeconds: 0,
              maxDepth: 0,
              avgMaxDepth: 0,
              totalSites: 0,
            ),
          ),
          currentDiverProvider.overrideWith(
            (ref) => diverForId == null
                ? diver()
                : diverForId(ref.watch(currentDiverIdProvider)),
          ),
          diverCountProvider.overrideWith((ref) async => allDivers.length),
          diverListNotifierProvider.overrideWith(
            (ref) => _StubDiverListNotifier(allDivers),
          ),
        ].cast(),
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: SingleChildScrollView(child: HeroHeader())),
        ),
      ),
    );
    // The ocean background animates forever, so pumpAndSettle never returns.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// The + menu, the first control after the avatar's slot.
  Finder plus() => find.byKey(HomeQuickActionsMenu.menuKey);

  group('HeroHeader diver avatar', () {
    testWidgets('shows the active diver initials as a Switch Diver button', (
      tester,
    ) async {
      await pumpHeader(tester, diver: () async => _eric);

      expect(find.text('EG'), findsOneWidget);
      expect(find.byTooltip('Switch Diver'), findsOneWidget);
    });

    testWidgets('tapping the avatar opens the diver switcher sheet', (
      tester,
    ) async {
      await pumpHeader(tester, diver: () async => _eric);

      await tester.tap(find.byTooltip('Switch Diver'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('Switch Diver'), findsOneWidget);
      expect(find.text('Eric Griffin'), findsOneWidget);
    });

    // Shown with any number of profiles, as Home's diver pill is (#4985):
    // one tap behaviour, and the sheet's Add new diver row is the way to a
    // second profile.
    testWidgets('shows the avatar with only one profile', (tester) async {
      await pumpHeader(tester, diver: () async => _eric, divers: [_eric]);

      expect(find.text('EG'), findsOneWidget);
      expect(find.byTooltip('Switch Diver'), findsOneWidget);
    });

    testWidgets('avatar collapses when no diver', (tester) async {
      await pumpHeader(tester, diver: () async => null, divers: const []);

      expect(find.byTooltip('Switch Diver'), findsNothing);
      // No avatar and no placeholder: the + menu keeps the 10 pt inset.
      final headerLeft = tester.getTopLeft(find.byType(HeroHeader)).dx;
      expect(tester.getTopLeft(plus()).dx - headerLeft, 10);
    });

    testWidgets('shows the avatar with its swap badge for two profiles', (
      tester,
    ) async {
      await pumpHeader(tester, diver: () async => _eric);

      expect(find.text('EG'), findsOneWidget);
      expect(find.byIcon(Icons.swap_horiz), findsOneWidget);
      // The avatar sits at the other end now, so the + menu keeps the
      // 10 pt inset whatever the diver count.
      final headerLeft = tester.getTopLeft(find.byType(HeroHeader)).dx;
      expect(tester.getTopLeft(plus()).dx - headerLeft, 10);
    });

    testWidgets('keeps the current avatar while the next diver loads', (
      tester,
    ) async {
      final samLoads = Completer<Diver?>();
      await pumpHeader(
        tester,
        diver: () async => _eric,
        divers: [_eric, _sam],
        diverForId: (id) => id == '2' ? samLoads.future : Future.value(_eric),
      );
      expect(find.text('EG'), findsOneWidget);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(HeroHeader)),
      );
      await container
          .read(currentDiverIdProvider.notifier)
          .setCurrentDiver('2');
      await tester.pump();
      await tester.pump();

      // Reload in flight: the old avatar stays, the slot never goes blank.
      expect(find.text('EG'), findsOneWidget);
      expect(find.byTooltip('Switch Diver'), findsOneWidget);

      samLoads.complete(_sam);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('SL'), findsOneWidget);
      expect(find.text('EG'), findsNothing);
    });

    testWidgets('the + menu does not shift when the diver finishes loading', (
      tester,
    ) async {
      final completer = Completer<Diver?>();
      await pumpHeader(tester, diver: () => completer.future);
      final loadingLeft = tester.getTopLeft(plus()).dx;

      completer.complete(_eric);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('EG'), findsOneWidget);
      expect(tester.getTopLeft(plus()).dx, loadingLeft);
    });
  });

  group('the switcher sits just left of the logo', () {
    Finder switcher() => find.byTooltip('Switch Diver');
    Finder logo() => find.byTooltip('About Submersion');

    testWidgets('on a phone: the avatar alone, before the logo', (
      tester,
    ) async {
      await pumpHeader(tester, diver: () async => _eric);
      final avatar = tester.getRect(switcher());
      final mark = tester.getRect(logo());
      expect(avatar.right, lessThanOrEqualTo(mark.left));
      expect(mark.left - avatar.right, lessThan(24));
      expect(avatar.left, greaterThan(tester.getRect(plus()).right));
      expect(find.text(_eric.name), findsNothing);
    });

    testWidgets('on a desktop: the full name, before the logo', (
      tester,
    ) async {
      await pumpHeader(tester, diver: () async => _eric, width: 1280);
      expect(find.text(_eric.name), findsOneWidget);
      final pill = tester.getRect(switcher());
      final mark = tester.getRect(logo());
      expect(pill.right, lessThanOrEqualTo(mark.left));
      expect(mark.left - pill.right, lessThan(24));
      expect(pill.left, greaterThan(tester.getRect(plus()).right));
    });

    testWidgets('a long name ellipsizes rather than crowding the row', (
      tester,
    ) async {
      final long = Diver(
        id: '9',
        name: 'Maximiliana-Alexandrina Wolfeschlegelstein-Featherstonehaugh',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      await pumpHeader(
        tester,
        diver: () async => long,
        divers: [long],
        width: 800,
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.text(long.name)).width,
        lessThanOrEqualTo(HeroDiverAvatar.maxNameWidth),
      );
    });
  });
}
