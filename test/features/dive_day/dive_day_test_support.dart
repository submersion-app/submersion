import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:submersion/core/services/screen_awake.dart';
import 'package:submersion/features/dive_day/presentation/debrief/debrief_store.dart';
import 'package:submersion/features/dive_day/presentation/pages/dive_day_page.dart';
import 'package:submersion/features/dive_day/presentation/providers/dive_day_providers.dart';
import 'package:submersion/features/dive_day/presentation/widgets/dive_day_tap_guard.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_draft_repository.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_draft_providers.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/gps_log/data/repositories/gps_track_repository.dart';
import 'package:submersion/features/gps_log/data/services/dive_mark_service.dart';
import 'package:submersion/features/gps_log/data/services/gps_track_recorder.dart';
import 'package:submersion/features/gps_log/presentation/providers/gps_log_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../helpers/mock_providers.dart';

/// Dive times are the dive's wall clock flagged UTC, as stored.
DateTime wall(int hour, [int minute = 0, int second = 0, int day = 22]) =>
    DateTime.utc(2026, 12, day, hour, minute, second);

Dive dayDive(
  String id, {
  required DateTime entry,
  DateTime? exit,
  bool isDraft = true,
  GeoPoint? entryLocation,
  int? rating,
  String notes = '',
  String? tripId,
}) => Dive(
  id: id,
  diverId: 'a',
  dateTime: entry,
  entryTime: entry,
  exitTime: exit,
  isDraft: isDraft,
  entryLocation: entryLocation,
  rating: rating,
  notes: notes,
  tripId: tripId,
);

/// The marks, acting on the one open draft the test holds in [open].
class FakeDayMarks implements DiveMarkService {
  FakeDayMarks(this.open, {required this.now});

  final ValueNotifier<Dive?> open;
  final DateTime Function() now;
  final calls = <String>[];

  /// Makes every mark fail, as a full disk would.
  bool fail = false;

  /// Holds a mark open until completed, to tap again while it runs.
  Completer<void>? gate;

  /// The dive the last Surfaced closed.
  Dive? lastSurfacedDive;

  @override
  Future<T> inTurn<T>(Future<T> Function() mark) => mark();

  @override
  Future<Dive> enteredWater({required String diverId, DateTime? at}) async {
    calls.add('entered:$diverId');
    await gate?.future;
    if (fail) throw StateError('write failed');
    final dive = dayDive('marked', entry: at ?? now());
    open.value = dive;
    return dive;
  }

  @override
  Future<Dive?> surfaced({DateTime? at}) async {
    calls.add('surfaced');
    await gate?.future;
    if (fail) throw StateError('write failed');
    final dive = open.value;
    if (dive == null) return null;
    open.value = null;
    return lastSurfacedDive = dive.copyWith(exitTime: at ?? now());
  }
}

/// Serves the debrief the dives the test knows of, and keeps what it saves.
class FakeDayDebriefStore implements DebriefStore {
  FakeDayDebriefStore(this._lookup);

  final Dive? Function(String diveId) _lookup;
  final saved = <String, Dive>{};

  @override
  Future<Dive?> read(String diveId) async => saved[diveId] ?? _lookup(diveId);

  @override
  Future<bool> save(
    String diveId,
    Dive Function(Dive stored) apply,
    String cardId,
  ) async {
    final before = (await read(diveId))!;
    final after = apply(before);
    if (identical(after, before)) return false;
    saved[diveId] = after;
    return true;
  }
}

class FakeDayDrafts extends Fake implements DiveDraftRepository {
  FakeDayDrafts(this.open);

  final ValueNotifier<Dive?> open;

  @override
  Future<Dive?> openDraftFor(String? diverId) async => open.value;
}

/// Records start() and stop(), and reports the state they lead to.
class SpyDayRecorder extends GpsTrackRecorder {
  SpyDayRecorder({required bool recording})
    : _current = recording ? _recording : const GpsRecorderState(),
      super(repository: GpsTrackRepository());

  static const _recording = GpsRecorderState(
    status: GpsRecorderStatus.recording,
    trackId: 't1',
    pointCount: 214,
  );

  final log = <String>[];
  final _updates = StreamController<GpsRecorderState>.broadcast();
  GpsRecorderState _current;

  /// What [lastRealFix] returns.
  ({GeoPoint position, DateTime at})? fix;

  /// Makes start() fail, as a track that cannot be written would.
  bool failStart = false;

  /// Makes stop() fail, as a track that cannot be finalized would.
  bool failStop = false;

  @override
  GpsRecorderState get state => _current;

  @override
  Stream<GpsRecorderState> get states => _updates.stream;

  @override
  ({GeoPoint position, DateTime at})? get lastRealFix => fix;

  void _set(GpsRecorderState next) {
    _current = next;
    _updates.add(next);
  }

  @override
  Future<void> start({
    required String notificationTitle,
    required String notificationText,
  }) async {
    if (failStart) throw StateError('no track');
    log.add('start');
    _set(_recording);
  }

  @override
  Future<void> stop() async {
    // The provider stops the recorder as it is disposed; that is not a
    // stop the test asked about.
    if (_updates.isClosed) return;
    if (failStop) throw StateError('track not finalized');
    log.add('stop');
    _set(const GpsRecorderState());
  }

  Future<void> close() => _updates.close();
}

class FakeDayGeolocator extends GeolocatorPlatform
    with MockPlatformInterfaceMixin {
  FakeDayGeolocator({
    this.serviceOn = true,
    this.permission = LocationPermission.whileInUse,
    this.position,
  });

  final bool serviceOn;
  final LocationPermission permission;

  /// What a one-shot fix returns; null fails it.
  final Position? position;

  @override
  Future<bool> isLocationServiceEnabled() async => serviceOn;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async => permission;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    final fix = position;
    if (fix == null) throw const LocationServiceDisabledException();
    return fix;
  }
}

/// What a pumped Dive day page is made of, for the test to drive and read.
class DiveDayHarness {
  DiveDayHarness({
    required this.open,
    required this.marks,
    required this.recorder,
    required this.dives,
    required this.divesHold,
    required this.clock,
    required this.container,
    required this.router,
    required this.debriefStore,
  });

  final ValueNotifier<Dive?> open;
  final FakeDayMarks marks;
  final SpyDayRecorder recorder;

  /// The day's dives; set it and call [refreshDives].
  final ValueNotifier<List<Dive>> dives;

  /// Set to a completer to hold the next read of the day's dives open until
  /// it completes, as a slow query would.
  final ValueNotifier<Completer<void>?> divesHold;
  final StreamController<DateTime> clock;
  final ProviderContainer container;
  final GoRouter router;
  final FakeDayDebriefStore debriefStore;

  void refreshDives() => container.invalidate(diveDayDivesProvider);
}

/// Pumps the Dive day page at `/`, with `/dives/:id`, `/dive-computers` and
/// `/sites/new` as stand-ins that say where they are.
///
/// [extraOverrides] come last, so they win. The view, the text scale and
/// the geolocator are put back when the test ends.
Future<DiveDayHarness> pumpDiveDay(
  WidgetTester tester, {
  bool recording = false,
  Dive? open,
  List<Dive> dives = const [],
  DateTime? now,
  String? diverId = 'a',
  Size size = const Size(390, 844),
  double textScale = 1,
  GeolocatorPlatform? geolocator,
  List<dynamic> extraOverrides = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  // The page holds the screen on in some steps: keep that off the real
  // plugin unless the test has put its own seam in.
  if (ScreenAwake.debugToggle == null) {
    ScreenAwake.debugToggle = ({required bool enable}) async {};
    addTearDown(ScreenAwake.debugReset);
  }
  final previousGeolocator = GeolocatorPlatform.instance;
  addTearDown(() => GeolocatorPlatform.instance = previousGeolocator);
  GeolocatorPlatform.instance = geolocator ?? FakeDayGeolocator();

  final time = now ?? wall(14, 30);
  final openDraft = ValueNotifier<Dive?>(open);
  final dayDives = ValueNotifier<List<Dive>>(dives);
  final divesHold = ValueNotifier<Completer<void>?>(null);
  final clock = StreamController<DateTime>.broadcast();
  final marks = FakeDayMarks(openDraft, now: () => time);
  final recorder = SpyDayRecorder(recording: recording);
  final debriefStore = FakeDayDebriefStore((id) {
    final surfaced = marks.lastSurfacedDive;
    if (surfaced?.id == id) return surfaced;
    return dayDives.value.where((d) => d.id == id).firstOrNull;
  });
  addTearDown(() async {
    await clock.close();
    await recorder.close();
  });

  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const DiveDayPage()),
      GoRoute(
        path: '/dives/:id',
        builder: (_, state) =>
            Scaffold(body: Text('dive page ${state.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/dive-computers',
        builder: (_, _) => const Scaffold(body: Text('dive computers page')),
      ),
      GoRoute(
        path: '/sites/new',
        builder: (_, state) =>
            Scaffold(body: Text('new site page ${state.extra}')),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...await getBaseOverrides(),
        diveMarkServiceProvider.overrideWithValue(marks),
        markingDraftProvider.overrideWith((ref) async => openDraft.value),
        diveDraftRepositoryProvider.overrideWithValue(FakeDayDrafts(openDraft)),
        gpsTrackRecorderProvider.overrideWithValue(recorder),
        diveDayDivesProvider.overrideWith((ref) async {
          await divesHold.value?.future;
          return dayDives.value;
        }),
        diveDayClockProvider.overrideWith((ref) async* {
          yield time;
          yield* clock.stream;
        }),
        debriefStoreProvider.overrideWithValue(debriefStore),
        debriefRulesCaptureProvider.overrideWithValue(
          (context, ref, diveId) async => () async {},
        ),
        ...extraOverrides,
      ].cast(),
      child: MaterialApp.router(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(DiveDayPage)),
  );
  if (diverId != null) {
    await container
        .read(currentDiverIdProvider.notifier)
        .setCurrentDiver(diverId);
  }
  await settleStep(tester);
  return DiveDayHarness(
    open: openDraft,
    marks: marks,
    recorder: recorder,
    dives: dayDives,
    divesHold: divesHold,
    clock: clock,
    container: container,
    router: router,
    debriefStore: debriefStore,
  );
}

/// Settles the page and waits out the tap guard that follows a change of
/// step (see `DiveDayTapGuard`), as a deliberate next tap does. Call it
/// after a tap that moves the page on, before tapping what appeared.
Future<void> settleStep(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(kDiveDayTapGuard);
  await tester.pumpAndSettle();
}
