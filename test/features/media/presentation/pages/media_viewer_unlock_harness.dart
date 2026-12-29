import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media/presentation/editing/photo_viewer_unlink.dart';
import 'package:submersion/features/media/presentation/pages/media_viewer_page.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/widgets/media_viewer_toolbar.dart';
import 'package:submersion/features/media_store/data/media_deletion_coordinator.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

import '../../data/repositories/species_photo_fixtures.dart';

/// A resolver that finds nothing, so a page draws its placeholder at once.
class _Unavailable implements MediaSourceResolver {
  _Unavailable(this.sourceType);
  @override
  final MediaSourceType sourceType;
  @override
  bool canResolveOnThisDevice(MediaItem item) => true;
  @override
  Future<MediaSourceData> resolve(MediaItem item) async =>
      const UnavailableData(kind: UnavailableKind.notFound);
  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) => resolve(item);
  @override
  Future<VerifyResult> verify(MediaItem item) async => VerifyResult.available;
}

/// Deletes the rows as the real deletion coordinator ends up doing, without
/// its queue database, and counts the drains (issue #5126).
class RowDeletingCoordinator implements MediaDeletionCoordinator {
  final List<String> deleted = [];
  int drains = 0;

  @override
  Future<void> deleteMultipleMedia(
    List<String> ids, {
    bool holdRemoteDelete = false,
    bool deferDrain = false,
  }) async {
    deleted.addAll(ids);
    await MediaRepository().deleteMultipleMedia(ids);
  }

  @override
  Future<void> drainHeldDeletes() async => drains++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A dive whose profile lets a photo be placed in time.
final harnessDive = Dive(
  id: 'd1',
  dateTime: DateTime.utc(2024, 1, 10, 9),
  profile: const [
    DiveProfilePoint(timestamp: 0, depth: 0.0),
    DiveProfilePoint(timestamp: 100, depth: 10.0),
    DiveProfilePoint(timestamp: 200, depth: 20.0),
    DiveProfilePoint(timestamp: 300, depth: 10.0),
  ],
);

/// Seeds the test database with a diver, a site, dive `d1`, photos `p1` to
/// `p3` on it and `lib` with no dive, a species and two buddies.
///
/// The dive's photos are taken half a minute apart: its list is sorted by
/// that time alone, so photos sharing one would come in no certain order.
Future<void> seedViewerData() async {
  await insertTestDiver('me');
  await insertTestSite('s1', 'Blue Hole');
  await insertTestDive(
    id: 'd1',
    at: DateTime(2024, 1, 10, 9),
    siteId: 's1',
    diverId: 'me',
  );
  await insertTestSpecies(id: 'sp_turtle', name: 'Turtle');
  await insertTestBuddy(id: 'b1', name: 'Ann', diverId: 'me');
  await insertTestBuddy(id: 'b2', name: 'Bo', diverId: 'me');
  for (final (id, seconds) in [('p1', 90), ('p2', 120), ('p3', 150)]) {
    await insertTestMedia(
      id: id,
      diveId: 'd1',
      takenAt: DateTime(2024, 1, 10, 9, 0, seconds),
    );
  }
  await insertTestMedia(id: 'lib', takenAt: DateTime(2024, 1, 10, 9, 2));
}

/// Stored media rows, read as the viewer's callers read them.
Future<List<MediaItem>> storedMedia(List<String> ids) async {
  final repository = MediaRepository();
  return [for (final id in ids) (await repository.getMediaById(id))!];
}

/// How many change log events the database holds: every table the viewer
/// writes is tracked, so a count that does not move means nothing was
/// written.
Future<int> eventCount(AppDatabase db) async {
  final row = await db
      .customSelect('SELECT COUNT(*) AS n FROM change_log_events')
      .getSingle();
  return row.read<int>('n');
}

/// Runs [call] on the test database from the test body, and waits for it
/// without deadlocking.
///
/// Use it in place of `tester.runAsync(call)` for any database call made
/// once the app is pumped. Drift runs one call at a time, and work the test
/// body started (a Save tap, a provider re-read a pump began) runs in the
/// fake zone, moving only when a pump flushes it. A call awaited inside
/// `runAsync` behind such work waits forever, because nothing pumps while
/// `runAsync` waits (attachment_details_page_test hung after its Save).
/// So the call starts in the real zone, and real time alternates with pumps
/// until it is done. When nothing is ahead of it, the first wait is enough
/// and nothing is pumped.
Future<T> databaseCall<T>(
  WidgetTester tester,
  Future<T> Function() call, {
  int maxRounds = 500,
}) async {
  var done = false;
  late T value;
  Object? error;
  StackTrace? stack;
  await tester.runAsync(() async {
    unawaited(
      call().then(
        (result) {
          value = result;
          done = true;
        },
        onError: (Object e, StackTrace s) {
          error = e;
          stack = s;
          done = true;
        },
      ),
    );
  });
  for (var round = 0; !done; round++) {
    if (round == maxRounds) {
      throw StateError('A database call did not finish in $maxRounds rounds');
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    if (!done) await tester.pump(const Duration(milliseconds: 10));
  }
  if (error != null) Error.throwWithStackTrace(error!, stack!);
  return value;
}

/// [testWidgets] for a test that pumps a viewer on the test database: once
/// [body] is done it closes the page and then the database, while pumps still
/// move the fake zone.
///
/// A page can have database work under way when [body] ends: the media
/// repository tells it of a Save 300 ms later, which is as long as ten rounds
/// of [settleViewer] take. `tearDown` runs after the last pump, so closing the
/// database there waited for that work forever, and the test timed out after
/// its last line had passed (issue #6279).
void testViewer(
  String description,
  WidgetTesterCallback body, {
  Timeout? timeout,
}) => testWidgets(
  description,
  (tester) => runThenCloseViewer(tester, body),
  timeout: timeout,
);

/// What [testViewer] runs. A [body] that fails is cleaned up after as well,
/// or the hang would hide its error, and that error is the one reported.
Future<void> runThenCloseViewer(
  WidgetTester tester,
  WidgetTesterCallback body,
) async {
  try {
    await body(tester);
  } catch (_) {
    try {
      await _closeViewer(tester);
    } catch (_) {
      // Follows from the failure being reported.
    }
    rethrow;
  }
  await _closeViewer(tester);
}

Future<void> _closeViewer(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  final db = DatabaseService.instance.database;
  // Closing does not wait for a transaction, which then fails. An empty one
  // gets its turn after the work under way; a few, for work that led to more.
  for (var turn = 0; turn < 3; turn++) {
    await databaseCall(tester, () => db.transaction(() async {}));
    await tester.pump();
  }
  await databaseCall(tester, db.close);
}

/// Lets real async work (database reads, provider ticks) land between
/// frames, without settling animations that never end.
Future<void> settleViewer(WidgetTester tester, {int rounds = 6}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// [settleViewer] until [condition] holds, for a change the page hears of
/// only once a debounce has run (the media repository's is 300 ms).
///
/// That timer runs on the real clock or the fake one, depending on whether
/// the page subscribed inside `runAsync` or during a pump, so each round
/// moves both. A fixed number of rounds guesses how long that takes: ten
/// are 300 ms of real time, the debounce exactly, and a test waiting that
/// long failed in CI now and then (issue #6079).
///
/// Fails the test if [condition] is still false after [maxRounds].
Future<void> settleViewerUntil(
  WidgetTester tester,
  bool Function() condition, {
  required String reason,
  int maxRounds = 200,
}) async {
  for (var round = 0; round < maxRounds && !condition(); round++) {
    await settleViewer(tester, rounds: 1);
  }
  if (!condition()) {
    fail('settleViewerUntil: not met within $maxRounds rounds ($reason)');
  }
}

/// Pumps [home] in an app with the test database's repositories, a
/// resolver that finds nothing, and [harnessDive] for `d1`.
Future<void> pumpViewerApp(
  WidgetTester tester,
  Widget home, {
  Size size = const Size(1280, 800),
  bool browser = false,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await tester.runAsync(SharedPreferences.getInstance);
  await tester.runAsync(() async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs!),
          mediaSourceResolverRegistryProvider.overrideWithValue(
            MediaSourceResolverRegistry({
              for (final type in MediaSourceType.values)
                type: _Unavailable(type),
            }),
          ),
          diveProvider('d1').overrideWith((ref) async => harnessDive),
          if (browser)
            deviceCapabilitiesProvider.overrideWithValue(
              DeviceCapabilities.web,
            ),
          ...overrides,
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: home,
        ),
      ),
    );
  });
  await settleViewer(tester);
}

/// Pumps the viewer on [ids], opened at [initial].
Future<void> pumpViewer(
  WidgetTester tester, {
  List<String> ids = const ['p1', 'p2', 'p3'],
  String initial = 'p2',
  bool showGoToDive = false,
  Size size = const Size(1280, 800),
  bool browser = false,
  ViewerUnlinkScope? unlinkScope,
  List<Override> overrides = const [],
}) async {
  final items = await tester.runAsync(() => storedMedia(ids));
  await pumpViewerApp(
    tester,
    MediaViewerPage(
      mediaList: items!,
      initialMediaId: initial,
      showGoToDive: showGoToDive,
      unlinkScope: unlinkScope,
    ),
    size: size,
    browser: browser,
    overrides: overrides,
  );
}

/// The viewer's editing controller, read through its scope.
RecordEditController<PhotoRecord> photoController(WidgetTester tester) =>
    RecordEditScope.maybeOf<PhotoRecord>(
      tester.element(find.byType(MediaViewerToolbar)),
    )!;

Future<void> tapUnlock(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('viewer_unlock')));
  await settleViewer(tester);
}

/// A home page whose "open" button pushes [page], so a test can see [page]
/// close itself and what it says on the page below.
Widget pushedFrom(Widget page) => Builder(
  builder: (context) => Scaffold(
    body: Center(
      child: TextButton(
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => page)),
        child: const Text('open'),
      ),
    ),
  ),
);

/// Opens the page [pushedFrom] holds.
Future<void> openPushed(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await settleViewer(tester);
}
