import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dashboard/presentation/home_layout.dart';
import 'package:submersion/features/dashboard/presentation/providers/dashboard_providers.dart';
import 'package:submersion/features/dashboard/presentation/providers/gauge_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_quick_actions_and_lights.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_light_chip.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_lights_scroller.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_prefill.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// Backup age warns, last dive is quiet, insurance and no-fly are fine.
final _mixedGauges = DashboardGauges(
  hasGear: true,
  insurance: DiverInsurance(provider: 'DAN', expiryDate: DateTime(2099)),
  noFlyStatus: null,
  daysSinceLastDive: 3,
  lastBackupTime: DateTime.now().subtract(const Duration(days: 10)),
);

final _quietGauges = DashboardGauges(
  hasGear: true,
  insurance: DiverInsurance(provider: 'DAN', expiryDate: DateTime(2099)),
  noFlyStatus: null,
  daysSinceLastDive: 3,
  lastBackupTime: DateTime.now(),
);

Diver _diver(String name) => Diver(
  id: 'me',
  name: name,
  createdAt: DateTime(2020),
  updatedAt: DateTime(2020),
);

/// The switcher sheet's list, without a database behind it.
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
  Future<DeleteDiverResult> deleteDiver(String id) async =>
      const DeleteDiverResult(reassignedTripsCount: 0, reassignedSitesCount: 0);
  @override
  Future<void> setAsDefault(String id) async {}
}

/// The + menu and the lights as the hero band lays them out: the phone's
/// short form in a scrolling strip, every light from tablet width up.
class _LightsRow extends ConsumerWidget {
  const _LightsRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = homeWidthTierOf(context) == HomeWidthTier.phone;
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          const HomeQuickActionsMenu(onOcean: true),
          Expanded(
            child: phone
                ? HomeLightsScroller(
                    children: homePhoneLightChips(context, ref, onOcean: true),
                  )
                : homeWideLights(context, ref, onOcean: true),
          ),
        ],
      ),
    );
  }
}

/// The + button that opens the quick actions.
final _plus = find.byKey(HomeQuickActionsMenu.menuKey);

int _gaugeBuilds = 0;

/// Where the last tap navigated, and what it carried.
String? _opened;
Object? _openedExtra;

Future<void> _pump(
  WidgetTester tester, {
  required double width,
  Future<Diver?> Function()? diver,
  String name = 'Eric',
  Future<DashboardGauges> Function()? gauges,
  Locale locale = const Locale('en'),
  double textScale = 1,
  Set<String> hiddenChips = const {},
}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  _gaugeBuilds = 0;
  final overrides = await getBaseOverrides(
    settingsNotifier: MockSettingsNotifier(
      AppSettings(hiddenHomeChips: hiddenChips),
    ),
  );
  _opened = null;
  _openedExtra = null;
  // Every other path records itself, so a test can see where a tap went.
  Widget recorded(GoRouterState s) {
    _opened = s.uri.toString();
    _openedExtra = s.extra;
    return const Scaffold(body: SizedBox());
  }

  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: _LightsRow()),
      ),
      GoRoute(path: '/:a', builder: (_, s) => recorded(s)),
      GoRoute(path: '/:a/:b', builder: (_, s) => recorded(s)),
      GoRoute(path: '/:a/:b/:c', builder: (_, s) => recorded(s)),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...overrides,
        dashboardGaugesProvider.overrideWith((ref) {
          _gaugeBuilds++;
          return (gauges ?? () async => _mixedGauges)();
        }),
        dashboardDiverProvider.overrideWith(
          (ref) => (diver ?? () async => _diver(name))(),
        ),
        diverListNotifierProvider.overrideWith(
          (ref) => _StubDiverListNotifier([_diver(name)]),
        ),
      ].cast(),
      child: MaterialApp.router(
        locale: locale,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  // The actions live in the + menu: the row itself holds no buttons for
  // them, and no separate More menu.
  testWidgets('desktop shows the lights and no action buttons', (tester) async {
    await _pump(tester, width: 1280);
    expect(find.text('Log Dive'), findsNothing);
    expect(find.text('Plan Dive'), findsNothing);
    expect(find.byTooltip('More'), findsNothing);
    expect(find.byTooltip('Log Dive'), findsNothing);
    expect(find.text('Insurance OK'), findsOneWidget);
    // The phone's short form is not used from tablet width up.
    expect(find.textContaining('all clear'), findsNothing);
  });

  testWidgets('every control in the header has an action', (tester) async {
    await _pump(tester, width: 1280);
    final wells = tester.widgetList<InkWell>(
      find.descendant(
        of: find.byType(_LightsRow),
        matching: find.byType(InkWell),
      ),
    );
    expect(wells, isNotEmpty);
    for (final w in wells) {
      expect(w.onTap, isNotNull);
    }
  });

  testWidgets('phone: a warning is named and the rest are counted', (
    tester,
  ) async {
    await _pump(tester, width: 390);
    expect(find.textContaining('Backup'), findsOneWidget);
    expect(find.text('3 all clear'), findsOneWidget);
    expect(find.text('Insurance OK'), findsNothing);
  });

  testWidgets('phone: nothing amber or red shows one All clear pill', (
    tester,
  ) async {
    await _pump(tester, width: 390, gauges: () async => _quietGauges);
    expect(find.text('All clear'), findsOneWidget);
  });

  // The sheet's pills are drawn full size but, like the header's, each is
  // tappable across at least 44 points of height.
  testWidgets('phone: every light in the sheet is at least 44 high', (
    tester,
  ) async {
    await _pump(tester, width: 390);
    await tester.tap(find.text('3 all clear'));
    await tester.pumpAndSettle();
    final pills = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(HomeLightChip),
    );
    expect(pills, findsWidgets);
    for (final e in pills.evaluate()) {
      expect(
        tester.getSize(find.byWidget(e.widget)).height,
        greaterThanOrEqualTo(44),
      );
    }
  });

  testWidgets('phone: the count pill opens every light', (tester) async {
    await _pump(tester, width: 390);
    await tester.tap(find.text('3 all clear'));
    await tester.pumpAndSettle();
    expect(find.text('Insurance OK'), findsOneWidget);
  });

  for (final width in [390.0, 1280.0]) {
    testWidgets('+ opens every quick action at $width wide', (tester) async {
      await _pump(tester, width: width);
      expect(find.byTooltip('Quick actions'), findsOneWidget);
      await tester.tap(_plus);
      await tester.pumpAndSettle();
      expect(find.text('Log Dive'), findsOneWidget);
      expect(find.text('Plan Dive'), findsOneWidget);
      expect(find.text('Emergency card'), findsOneWidget);
    });
  }

  testWidgets('Log dive in the + menu offers the ways to add a dive', (
    tester,
  ) async {
    await _pump(tester, width: 1280);
    await tester.tap(_plus);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log Dive'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  for (final (action, route) in [
    ('Plan Dive', '/planning/dive-planner'),
    ('Emergency card', '/settings/diver-profile/emergency-card'),
  ]) {
    testWidgets('$action in the + menu opens $route', (tester) async {
      await _pump(tester, width: 1280);
      await tester.tap(_plus);
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      expect(_opened, route);
    });
  }

  testWidgets('Swap with a buddy in the + menu opens the swap', (tester) async {
    await _pump(tester, width: 1280);
    await tester.tap(_plus);
    await tester.pumpAndSettle();
    // The test device has the radios, so the swap is offered.
    expect(find.text('Swap with a buddy'), findsOneWidget);
    await tester.tap(find.text('Swap with a buddy'));
    await tester.pumpAndSettle();
    expect(_opened, '/buddies/swap');
  });

  for (final (choice, planned) in [
    ('Log Dive Manually', false),
    ('Plan a dive', true),
  ]) {
    testWidgets('the Log Dive sheet\'s $choice opens a new dive', (
      tester,
    ) async {
      await _pump(tester, width: 1280);
      await tester.tap(_plus);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log Dive'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
      expect(_opened, '/dives/new');
      expect(
        _openedExtra is DivePrefill && (_openedExtra! as DivePrefill).isPlanned,
        planned,
      );
    });
  }

  testWidgets('+ reads as a button with its own name', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, width: 1280);
    for (final tip in ['Quick actions']) {
      final data = tester.getSemantics(find.byTooltip(tip)).getSemanticsData();
      expect(data.hasAction(SemanticsAction.tap), isTrue, reason: tip);
    }
    handle.dispose();
  });

  testWidgets('gauges error shows a retry that refetches', (tester) async {
    await _pump(
      tester,
      width: 1280,
      gauges: () async => throw StateError('boom'),
    );
    final before = _gaugeBuilds;
    await tester.tap(find.text('Status unavailable - tap to retry'));
    await tester.pump();
    await tester.pump();
    expect(_gaugeBuilds, greaterThan(before));
  });

  testWidgets('phone: every button is at least 44 by 44', (tester) async {
    await _pump(tester, width: 390);
    for (final finder in [find.byTooltip('Quick actions')]) {
      final size = tester.getSize(finder);
      expect(size.width, greaterThanOrEqualTo(44), reason: '$finder');
      expect(size.height, greaterThanOrEqualTo(44), reason: '$finder');
    }
  });

  // Desktop platforms default to compact visual density, which shrinks a
  // button's minimum size; the header's buttons keep 44 points there too.
  testWidgets(
    'desktop: + is at least 44 by 44',
    (tester) async {
      await _pump(tester, width: 1280);
      for (final finder in [_plus]) {
        final size = tester.getSize(finder);
        expect(size.width, greaterThanOrEqualTo(44), reason: '$finder');
        expect(size.height, greaterThanOrEqualTo(44), reason: '$finder');
      }
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );

  testWidgets('a light can be tapped just above its pill', (tester) async {
    await _pump(
      tester,
      width: 1280,
      gauges: () async => throw StateError('boom'),
    );
    final before = _gaugeBuilds;
    final label = tester.getRect(
      find.text('Status unavailable - tap to retry'),
    );
    // Above the drawn pill, but inside the 44-point tap target.
    await tester.tapAt(Offset(label.center.dx, label.top - 8));
    await tester.pump();
    await tester.pump();
    expect(_gaugeBuilds, greaterThan(before));
  });

  testWidgets('every light is at least 44 high to tap', (tester) async {
    for (final width in [1280.0, 390.0]) {
      await _pump(tester, width: width);
      final chips = find.byType(HomeLightChip);
      expect(chips, findsWidgets, reason: '$width');
      for (final element in chips.evaluate()) {
        expect(
          element.size!.height,
          greaterThanOrEqualTo(44),
          reason: '$width',
        );
      }
    }
  });

  testWidgets('a mouse can drag the lights along when they overflow', (
    tester,
  ) async {
    await _pump(tester, width: 820, textScale: 2);
    final scrollable = find.descendant(
      of: find.byType(_LightsRow),
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.maxScrollExtent, greaterThan(0));
    await tester.dragFrom(
      tester.getCenter(scrollable),
      const Offset(-200, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
  });

  testWidgets('overflowing lights fade at the end, not clip', (tester) async {
    await _pump(tester, width: 820, textScale: 2);
    final scroller = find.descendant(
      of: find.byType(_LightsRow),
      matching: find.byType(HomeLightsScroller),
    );
    final state = tester.state<HomeLightsScrollerState>(scroller);
    expect(state.fadesStart, isFalse);
    expect(state.fadesEnd, isTrue);
  });

  testWidgets('phone: overflowing lights in the strip fade too', (
    tester,
  ) async {
    await _pump(
      tester,
      width: 360,
      textScale: 2,
      gauges: () async => DashboardGauges(
        hasGear: true,
        insurance: DiverInsurance(provider: 'DAN', expiryDate: DateTime(2000)),
        noFlyStatus: null,
        daysSinceLastDive: 400,
        lastBackupTime: DateTime.now().subtract(const Duration(days: 90)),
      ),
    );
    final scroller = find.descendant(
      of: find.byType(_LightsRow),
      matching: find.byType(HomeLightsScroller),
    );
    expect(tester.state<HomeLightsScrollerState>(scroller).fadesEnd, isTrue);
  });

  testWidgets('German at text scale 2 fits the row at 800 wide', (
    tester,
  ) async {
    await _pump(tester, width: 800, locale: const Locale('de'), textScale: 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone: the sheet lists warnings before quiet lights', (
    tester,
  ) async {
    await _pump(tester, width: 390);
    await tester.tap(find.text('3 all clear'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    final backup = tester.getTopLeft(
      find.descendant(of: sheet, matching: find.textContaining('Backup')),
    );
    final insurance = tester.getTopLeft(
      find.descendant(of: sheet, matching: find.text('Insurance OK')),
    );
    expect(
      backup.dy < insurance.dy ||
          (backup.dy == insurance.dy && backup.dx < insurance.dx),
      isTrue,
    );
  });
}
