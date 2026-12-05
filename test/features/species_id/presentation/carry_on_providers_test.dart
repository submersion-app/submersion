import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/video_color_track_provider.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/species_id/data/services/unfinished_scan_sweep.dart';
import 'package:submersion/features/species_id/presentation/providers/carry_on_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

import '../../../helpers/temp_dir.dart';
import '../../media/presentation/support/media_widget_harness.dart';

/// A dive repository that counts its dive reads, or fails them.
class _Dives extends Fake implements DiveRepository {
  _Dives({this.fail = false});

  final bool fail;
  var reads = 0;

  @override
  Future<Dive?> getDiveById(String id) async {
    reads++;
    if (fail) throw StateError('no logbook');
    return Dive(
      id: id,
      dateTime: DateTime.utc(2026, 12, 1),
      entryLocation: const GeoPoint(20.5, -86.9),
    );
  }
}

/// The app's wiring for scans carried on in the background (issue #5334).
void main() {
  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('carry_on'));
  tearDown(() => deleteTempDir(dir));

  /// A [Ref] of [container], held while the test runs.
  Ref refOf(ProviderContainer container) {
    final probe = Provider<Ref>((ref) => ref);
    container.listen(probe, (_, _) {});
    return container.read(probe);
  }

  ProviderContainer make({
    DiveRepository? dives,
    List<Override> overrides = const [],
  }) {
    final container = ProviderContainer(
      overrides: [
        mediaStoreRuntimeProvider.overrideWith((ref) async => null),
        diveRepositoryProvider.overrideWithValue(dives ?? _Dives()),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  MediaItem video({String? localPath, String? diveId}) => testMediaItem(
    id: 'v1',
    diveId: diveId,
    mediaType: MediaType.video,
  ).copyWith(localPath: localPath);

  group('onDeviceVideoPathOf', () {
    test('finds a local file that is here', () async {
      final file = File(p.join(dir.path, 'v1.mp4'))..writeAsStringSync('x');
      final ref = refOf(make());
      expect(
        await onDeviceVideoPathOf(ref, video(localPath: file.path)),
        file.path,
      );
    });

    test('finds nothing for a file that is gone and no cached copy', () async {
      final ref = refOf(make());
      expect(
        await onDeviceVideoPathOf(
          ref,
          video(localPath: p.join(dir.path, 'gone.mp4')),
        ),
        isNull,
      );
    });
  });

  test('storedVideoFileOf reads the copy here through the file access, '
      'with its bookmark', () async {
    final file = File(p.join(dir.path, 'v1.mp4'))..writeAsStringSync('x');
    final accessed = <(String?, String?)>[];
    final ref = refOf(
      make(
        overrides: [
          videoFileAccessProvider.overrideWithValue(<T>({
            path,
            bookmarkRef,
            required read,
          }) {
            accessed.add((path, bookmarkRef));
            return read(path!);
          }),
        ],
      ),
    );
    final item = video(localPath: file.path).copyWith(bookmarkRef: 'bm1');
    final reader = await storedVideoFileOf(ref, item);
    expect(await reader!((path) async => path), file.path);
    expect(accessed, [(file.path, 'bm1')]);
  });

  test('storedVideoFileOf reads a bookmark-only video through its '
      'bookmark', () async {
    final accessed = <(String?, String?)>[];
    final ref = refOf(
      make(
        overrides: [
          videoBookmarksApplyProvider.overrideWithValue(true),
          videoFileAccessProvider.overrideWithValue(<T>({
            path,
            bookmarkRef,
            required read,
          }) {
            accessed.add((path, bookmarkRef));
            return read('/resolved/v1.mp4');
          }),
        ],
      ),
    );
    final item = video().copyWith(localPath: null, bookmarkRef: 'bm1');
    final reader = await storedVideoFileOf(ref, item);
    expect(await reader!((path) async => path), '/resolved/v1.mp4');
    expect(accessed, [(null, 'bm1')]);
  });

  test('storedVideoFileOf falls back to the bookmark when the path does not '
      'open', () async {
    final accessed = <(String?, String?)>[];
    final ref = refOf(
      make(
        overrides: [
          videoBookmarksApplyProvider.overrideWithValue(true),
          videoFileAccessProvider.overrideWithValue(<T>({
            path,
            bookmarkRef,
            required read,
          }) {
            accessed.add((path, bookmarkRef));
            return read('/resolved/v1.mp4');
          }),
        ],
      ),
    );
    final item = video(
      localPath: p.join(dir.path, 'moved.mp4'),
    ).copyWith(bookmarkRef: 'bm1');
    final reader = await storedVideoFileOf(ref, item);
    expect(await reader!((path) async => path), '/resolved/v1.mp4');
    expect(accessed.single.$2, 'bm1');
  });

  test('each logbook opened later sweeps its own unfinished scans', () async {
    final changes = StreamController<int>.broadcast(sync: true);
    addTearDown(changes.close);
    var sweeps = 0;
    final subscription = sweepOnEachLogbook(changes.stream, () async {
      sweeps++;
    });
    addTearDown(subscription.cancel);
    changes
      ..add(1)
      ..add(2);
    await Future<void>.delayed(Duration.zero);
    expect(sweeps, 2);
  });

  group('carryOnLocationOf', () {
    test('a video with its own position is placed there', () async {
      final ref = refOf(make());
      final item = video().copyWith(latitude: 10.0, longitude: 20.0);
      expect(await carryOnLocationOf(ref, item), const GeoPoint(10, 20));
    });

    test('reads each dive once per sweep', () async {
      final dives = _Dives();
      final ref = refOf(make(dives: dives));
      final shared = <String, Future<Dive?>>{};
      final first = await carryOnLocationOf(
        ref,
        video(diveId: 'd1'),
        dives: shared,
      );
      final second = await carryOnLocationOf(
        ref,
        video(diveId: 'd1'),
        dives: shared,
      );
      expect(first, const GeoPoint(20.5, -86.9));
      expect(second, first);
      expect(dives.reads, 1);
    });

    test('a dive that cannot be read counts as no place', () async {
      final ref = refOf(make(dives: _Dives(fail: true)));
      expect(await carryOnLocationOf(ref, video(diveId: 'd1')), isNull);
    });
  });

  group('at launch', () {
    setUp(() {
      marineLifeIdEnabled = true;
      SharedPreferences.setMockInitialValues({});
    });
    tearDown(resetMarineLifeIdEnabled);

    Future<ProviderContainer> launch() async {
      final prefs = await SharedPreferences.getInstance();
      return make(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          installedSpeciesPackProvider.overrideWith((ref) async => null),
        ],
      );
    }

    test('the cutoff is written whether or not scans can carry on', () async {
      final container = await launch();
      await initCarryOnCutoffAtLaunch(container);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt(carryOnCutoffKey), isNotNull);
    });

    test('with no pack installed nothing is carried on', () async {
      final container = await launch();
      expect(await container.read(unfinishedScanResumerProvider)(), 0);
      await resumeUnfinishedScansAtLaunch(container);
    });
  });

  testWidgets('appInForeground follows the app lifecycle', (tester) async {
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(appInForeground(), isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(appInForeground(), isFalse);
  });
}
