import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:submersion/core/constants/dive_search.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_library_filter.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_picker_row.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/data/repositories/gear_photo_repository.dart';
import 'package:submersion/features/equipment/presentation/providers/gear_photo_providers.dart';
import 'package:submersion/features/media/data/repositories/cover_photo_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/media_unlink_service.dart';
import 'package:submersion/features/media/presentation/pages/media_library_view.dart';
import 'package:submersion/features/media/presentation/pages/media_viewer_page.dart';
import 'package:submersion/features/media/presentation/providers/cover_photo_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_library_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_bytes_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart'
    show ResolutionStatus;
import 'package:submersion/features/media/presentation/widgets/media_library_grid.dart';
import 'package:submersion/features/media_store/data/media_deletion_coordinator.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/settings/data/repositories/app_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// writeShareTempFile calls getTemporaryDirectory(), a platform channel with
/// no implementation under flutter_test.
class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.tempPath);
  final String tempPath;

  @override
  Future<String?> getTemporaryPath() async => tempPath;
}

/// Records what reached the platform so the share can be asserted without a
/// real share sheet.
class _FakeSharePlatform extends SharePlatform {
  final List<ShareParams> calls = [];

  @override
  Future<ShareResult> share(ShareParams params) async {
    calls.add(params);
    return const ShareResult('ok', ShareResultStatus.success);
  }
}

class _UnavailableResolver implements MediaSourceResolver {
  @override
  MediaSourceType get sourceType => MediaSourceType.localFile;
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

class _SeededLibraryNotifier extends StateNotifier<MediaLibraryState>
    implements MediaLibraryNotifier {
  _SeededLibraryNotifier(super.state);

  @override
  Future<void> loadFirstPage() async {}

  @override
  Future<void> loadMore() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSettingsRepo extends AppSettingsRepository {
  @override
  Future<String?> getRawSetting(String key) async => null;

  @override
  Future<void> setRawSetting(String key, String value) async {}
}

class _RecordingDeletionCoordinator implements MediaDeletionCoordinator {
  final List<String> deleted = [];

  @override
  Future<void> deleteMultipleMedia(
    List<String> ids, {
    bool holdRemoteDelete = false,
    bool deferDrain = false,
  }) async {
    deleted.addAll(ids);
  }

  @override
  Future<void> drainHeldDeletes() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingMediaRepo implements MediaRepository {
  final List<String> unlinkedFromDive = [];
  final List<String> unlinkedFromSite = [];
  (List<String>, String)? reassigned;

  /// Ids the probe should report as carrying details saved only in
  /// Submersion (a caption, favorite, tags, species, people or gear).
  final Set<String> withUserMetadata = {};

  // No partition stubs: the library unlink clears every link a row has, so
  // it never asks which side still wants it. A call to one of the partitions
  // would mean the carve-out leaked back into this surface, and noSuchMethod
  // makes that a loud failure rather than a quiet empty list.

  /// When set, the caption and favourite probe throws.
  Object? probeError;

  @override
  Future<Set<String>> idsWithUserMetadata(List<String> mediaIds) async {
    final error = probeError;
    if (error != null) throw error;
    return mediaIds.where(withUserMetadata.contains).toSet();
  }

  @override
  Future<void> unlinkFromDive(
    List<String> mediaIds,
    String diveId, {
    bool notify = true,
  }) async {
    unlinkedFromDive.addAll(mediaIds);
  }

  @override
  Future<void> unlinkFromSite(List<String> mediaIds, String siteId) async {
    unlinkedFromSite.addAll(mediaIds);
  }

  @override
  Future<void> reassignMediaToDive(
    List<String> mediaIds,
    String newDiveId,
  ) async {
    reassigned = (mediaIds, newDiveId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Clears no covers: this file runs without a database.
class _NoCovers implements GearPhotoRepository {
  @override
  Future<void> clearCoversNaming(Iterable<String> mediaIds) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Clears no site, dive or trip covers: this file runs without a database.
class _NoRecordCovers implements CoverPhotoRepository {
  @override
  Future<void> clearCoversNaming(Iterable<String> mediaIds) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Records the library's labelled Unlink instead of running it.
class _RecordingUnlinkService extends MediaUnlinkService {
  _RecordingUnlinkService(MediaRepository repository)
    : super(repository: repository, deleteMedia: (_) async {});

  final List<String> unlinked = [];

  /// When set, the unlink throws instead of recording.
  Object? error;

  @override
  Future<void> unlinkFromLibrary(List<String> mediaIds) async {
    final failure = error;
    if (failure != null) throw failure;
    unlinked.addAll(mediaIds);
  }
}

class _FakeDiveRepo implements DiveRepository {
  @override
  Future<List<DivePickerRow>> getDivePickerRows({
    String? diverId,
    String query = '',
    DiveSummaryCursor? cursor,
    int limit = kDivePickerPageSize,
    bool loggedOnly = false,
  }) async => [
    DivePickerRow(
      id: 'dive-2',
      diveNumber: 2,
      dateTime: DateTime.utc(2026, 6, 12),
      sortTimestamp: DateTime.utc(2026, 6, 12).millisecondsSinceEpoch,
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FixedDiverIdNotifier extends StateNotifier<String?>
    implements CurrentDiverIdNotifier {
  _FixedDiverIdNotifier() : super('d1');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MediaLibraryEntry entry(String id, {String? diveId, String? siteId}) =>
    MediaLibraryEntry(
      item: MediaItem(
        id: id,
        diveId: diveId,
        siteId: siteId,
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.localFile,
        filePath: '/tmp/$id',
        localPath: '/tmp/$id',
        takenAt: DateTime(2026, 6, 1),
        createdAt: DateTime(2026, 6, 1),
        updatedAt: DateTime(2026, 6, 1),
      ),
    );

void main() {
  group('selection UI', () {
    late _RecordingDeletionCoordinator coordinator;
    late _RecordingMediaRepo mediaRepo;

    Widget host(
      List<MediaLibraryEntry> entries, {
      MediaUnlinkService Function(MediaRepository repo)? unlinkService,
    }) {
      coordinator = _RecordingDeletionCoordinator();
      mediaRepo = _RecordingMediaRepo();
      return ProviderScope(
        overrides: [
          gearPhotoRepositoryProvider.overrideWithValue(_NoCovers()),
          coverPhotoRepositoryProvider.overrideWithValue(_NoRecordCovers()),
          if (unlinkService != null)
            mediaUnlinkServiceProvider.overrideWithValue(
              unlinkService(mediaRepo),
            ),
          mediaLibraryNotifierProvider.overrideWith(
            (ref) =>
                _SeededLibraryNotifier(MediaLibraryState(entries: entries)),
          ),
          appSettingsRepositoryProvider.overrideWithValue(_FakeSettingsRepo()),
          mediaDeletionCoordinatorProvider.overrideWithValue(coordinator),
          mediaRepositoryProvider.overrideWithValue(mediaRepo),
          diveRepositoryProvider.overrideWithValue(_FakeDiveRepo()),
          currentDiverIdProvider.overrideWith((ref) => _FixedDiverIdNotifier()),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
          mediaSourceResolverRegistryProvider.overrideWithValue(
            MediaSourceResolverRegistry({
              MediaSourceType.localFile: _UnavailableResolver(),
            }),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: MediaLibraryView()),
        ),
      );
    }

    /// Enters selection mode through the Select control, then checks the
    /// tiles at [indices]. There is no gesture entry to fall back on: the
    /// control is the whole affordance.
    Future<void> selectTiles(WidgetTester tester, List<int> indices) async {
      await tester.tap(find.byKey(const ValueKey('enter_selection')));
      await tester.pumpAndSettle();
      for (final index in indices) {
        await tester.tap(find.byType(MediaLibraryTile).at(index));
        await tester.pumpAndSettle();
      }
    }

    /// Opens the shared bar's overflow, where the destructive action sits.
    Future<void> openOverflow(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('selection_overflow')));
      await tester.pumpAndSettle();
    }

    /// Taps Unlink, which always opens the confirmation.
    Future<void> tapUnlink(WidgetTester tester) async {
      await openOverflow(tester);
      await tester.tap(find.byKey(const ValueKey('selection_menu_unlink')));
      await tester.pumpAndSettle();
    }

    /// The bar's button and the dialog's confirm both read "Unlink", so
    /// confirming has to be scoped to the dialog.
    Future<void> confirmUnlink(WidgetTester tester) async {
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextButton, 'Unlink'),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the bar offers one destructive action, named Unlink', (
      tester,
    ) async {
      await tester.pumpWidget(
        host([entry('a', diveId: 'd1'), entry('b', siteId: 's1')]),
      );
      await tester.pumpAndSettle();

      await selectTiles(tester, [0, 1]);

      expect(find.text('2 selected'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('selection_action_share')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('selection_action_move_to_dive')),
        findsOneWidget,
      );
      // Destructive actions are never one tap away in the shared bar, so the
      // library's only one is reached by open-then-choose.
      expect(
        find.byKey(const ValueKey('selection_action_unlink')),
        findsNothing,
      );

      await openOverflow(tester);
      expect(find.text('Unlink'), findsOneWidget);
      // The per-link pair and the separate Delete are gone, and a site-linked
      // item in the selection no longer grows a second unlink entry.
      expect(find.byIcon(Icons.link_off), findsOneWidget);
      expect(find.byIcon(Icons.location_off), findsNothing);
      expect(
        find.byKey(const ValueKey('selection_delete')),
        findsNothing,
        reason: 'Delete would claim the source files go too, and they do not',
      );
      expect(find.text('Unlink from site'), findsNothing);
    });

    // Unlinking in the library clears every link a row has: a dive or a site
    // can spare a row the other one still wants, but the library is every
    // side at once, so the row, the cloud proxies and the thumbnails all go.
    // Only the ORIGINAL source file is spared, and nothing on this path
    // reads or writes its path.
    testWidgets('confirming unlink sends the whole selection to the deletion '
        'chain and clears', (tester) async {
      await tester.pumpWidget(
        host([
          entry('a', diveId: 'd1'),
          entry('b', siteId: 's1'),
          entry('c', diveId: 'd1', siteId: 's1'),
        ]),
      );
      await tester.pumpAndSettle();

      await selectTiles(tester, [0, 1, 2]);
      expect(find.text('3 selected'), findsOneWidget);

      await tapUnlink(tester);
      expect(find.text('Unlink 3 items?'), findsOneWidget);
      expect(
        coordinator.deleted,
        isEmpty,
        reason: 'nothing may go before the dialog is answered',
      );

      await confirmUnlink(tester);

      // Every id, including the dual-linked one: no side is spared here.
      expect(coordinator.deleted.toSet(), {'a', 'b', 'c'});
      expect(
        mediaRepo.unlinkedFromDive,
        isEmpty,
        reason: 'the library detaches nothing; it removes',
      );
      expect(mediaRepo.unlinkedFromSite, isEmpty);
      expect(
        find.byKey(const ValueKey('selection_exit')),
        findsNothing,
        reason: 'a completed bulk action leaves selection mode',
      );
    });

    // One labelled entry in History (issue #4527, media library plan 1).
    testWidgets('confirming unlink goes through the library\'s labelled '
        'unlink', (tester) async {
      late _RecordingUnlinkService service;
      await tester.pumpWidget(
        host([
          entry('a', diveId: 'd1'),
          entry('b', siteId: 's1'),
        ], unlinkService: (repo) => service = _RecordingUnlinkService(repo)),
      );
      await tester.pumpAndSettle();

      await selectTiles(tester, [0, 1]);
      await tapUnlink(tester);
      await confirmUnlink(tester);

      expect(service.unlinked.toSet(), {'a', 'b'});
      expect(coordinator.deleted, isEmpty);
    });

    testWidgets('an unlink that fails says so and keeps the selection', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          [entry('a', diveId: 'd1')],
          unlinkService: (repo) =>
              _RecordingUnlinkService(repo)..error = StateError('disk full'),
        ),
      );
      await tester.pumpAndSettle();

      await selectTiles(tester, [0]);
      await tapUnlink(tester);
      await confirmUnlink(tester);

      expect(find.text('Could not unlink the items'), findsOneWidget);
      expect(find.text('1 selected'), findsOneWidget);
    });

    testWidgets('a caption check that fails says so', (tester) async {
      await tester.pumpWidget(host([entry('a', diveId: 'd1')]));
      mediaRepo.probeError = StateError('database locked');
      await tester.pumpAndSettle();

      await selectTiles(tester, [0]);
      await tapUnlink(tester);

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Could not unlink the items'), findsOneWidget);
      expect(coordinator.deleted, isEmpty);
      expect(find.text('1 selected'), findsOneWidget);
    });

    testWidgets('cancelling deletes nothing and keeps the selection', (
      tester,
    ) async {
      await tester.pumpWidget(
        host([entry('a', diveId: 'd1'), entry('b', diveId: 'd1')]),
      );
      await tester.pumpAndSettle();

      await selectTiles(tester, [0]);
      await tapUnlink(tester);

      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(coordinator.deleted, isEmpty);
      // Cancelling the dialog is not cancelling the selection.
      expect(find.text('1 selected'), findsOneWidget);
    });

    testWidgets('the confirmation names the details an unlink loses', (
      tester,
    ) async {
      await tester.pumpWidget(
        host([entry('a', diveId: 'd1'), entry('b', diveId: 'd1')]),
      );
      // After host(), which mints the fakes this group asserts against.
      mediaRepo.withUserMetadata.add('a');
      await tester.pumpAndSettle();

      await selectTiles(tester, [0, 1]);

      await tapUnlink(tester);

      // Everything else an unlink discards is derived and rebuilds from the
      // source file on a re-link. A caption, the favorite flag and the
      // diver's tags, species, people and gear live only in Submersion, so
      // the dialog counts them.
      expect(
        find.textContaining(
          '1 of these has details saved only in Submersion (a caption, '
          'favorite, tags, species, people or gear)',
        ),
        findsOneWidget,
      );

      await confirmUnlink(tester);
      expect(coordinator.deleted.toSet(), {'a', 'b'});
    });

    testWidgets('the confirmation stays quiet when nothing typed is at risk', (
      tester,
    ) async {
      await tester.pumpWidget(host([entry('a', diveId: 'd1')]));
      await tester.pumpAndSettle();

      await selectTiles(tester, [0]);
      await tapUnlink(tester);

      expect(find.text('Unlink 1 item?'), findsOneWidget);
      expect(find.textContaining('saved only in Submersion'), findsNothing);
    });

    testWidgets('Move to dive opens the picker and reassigns', (tester) async {
      await tester.pumpWidget(host([entry('a')]));
      await tester.pumpAndSettle();

      await selectTiles(tester, [0]);

      await tester.tap(
        find.byKey(const ValueKey('selection_action_move_to_dive')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('#2'));
      await tester.pumpAndSettle();
      // Picking the dive asks first (issue #4527, media library plan 1).
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('move_to_dive_confirm')),
          matching: find.widgetWithText(TextButton, 'Move'),
        ),
      );
      await tester.pumpAndSettle();

      expect(mediaRepo.reassigned?.$1, ['a']);
      expect(mediaRepo.reassigned?.$2, 'dive-2');
    });

    testWidgets('tap in selection mode toggles instead of opening viewer', (
      tester,
    ) async {
      await tester.pumpWidget(
        host([entry('a', diveId: 'd1'), entry('b', diveId: 'd1')]),
      );
      await tester.pumpAndSettle();

      await selectTiles(tester, [0]);
      expect(find.text('1 selected'), findsOneWidget);

      // Unchecking the last item leaves the mode standing: the user asked for
      // it with the Select control, so only they can end it. The old id-set
      // could not tell a deliberate entry from an incidental one and dropped
      // the bar here.
      await tester.tap(find.byType(MediaLibraryTile).first);
      await tester.pumpAndSettle();
      expect(find.text('0 selected'), findsOneWidget);
      expect(find.byType(MediaViewerPage), findsNothing);
    });

    // The dive media section swaps its whole header for the bar. The library
    // keeps filter and sort reachable -- narrowing the list and then hitting
    // Select All is a real flow -- but the control that opens a mode already
    // open is dead weight.
    testWidgets('the Select control hides while the bar is up', (tester) async {
      await tester.pumpWidget(host([entry('a'), entry('b')]));
      await tester.pumpAndSettle();

      await selectTiles(tester, [0]);

      expect(find.byKey(const ValueKey('enter_selection')), findsNothing);
      expect(find.byIcon(Icons.filter_list), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('selection_exit')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('enter_selection')), findsOneWidget);
    });

    // The old entry gesture is gone everywhere, and nothing replaced it: a
    // hold now resolves as a plain tap, which opens the viewer rather than
    // starting a selection nobody asked for.
    testWidgets('a long press does not enter selection mode', (tester) async {
      await tester.pumpWidget(host([entry('a'), entry('b')]));
      await tester.pumpAndSettle();

      await tester.longPress(find.byType(MediaLibraryTile).first);
      await tester.pump();

      expect(find.byKey(const ValueKey('selection_exit')), findsNothing);
    });

    testWidgets('the close button leaves selection mode', (tester) async {
      await tester.pumpWidget(
        host([entry('a', diveId: 'd1'), entry('b', diveId: 'd1')]),
      );
      await tester.pumpAndSettle();

      await selectTiles(tester, [0]);
      expect(find.text('1 selected'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('selection_exit')));
      await tester.pumpAndSettle();

      expect(find.text('1 selected'), findsNothing);
      expect(
        find.byKey(const ValueKey('selection_exit')),
        findsNothing,
        reason: 'a completed bulk action leaves selection mode',
      );
    });
  });

  group('the library Share leaves selection mode', () {
    // #1262: Share was the one bulk action in the app that finished and left
    // the diver stranded in multi-select, inline beside two siblings that both
    // exited. The bar now decides from the action's outcome, so this is the
    // regression guard for the whole rule on a real surface.
    final platform = _FakeSharePlatform();
    late Directory tempDir;
    late PathProviderPlatform originalPathProvider;

    // The harness pins a forwarder that looks the platform up on every share
    // (test/helpers/late_bound_share_platform.dart), so the fake comes out
    // again when this group is done.
    late SharePlatform originalSharePlatform;

    setUpAll(() {
      originalSharePlatform = SharePlatform.instance;
      SharePlatform.instance = platform;
    });
    tearDownAll(() => SharePlatform.instance = originalSharePlatform);

    setUp(() async {
      platform.calls.clear();
      tempDir = await Directory.systemTemp.createTemp('library-share-test');
      // PathProviderPlatform is read per call, so a fake left installed points
      // later tests in this isolate at a temp directory that tearDown has
      // already deleted. Put the real one back.
      originalPathProvider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    });

    tearDown(() async {
      PathProviderPlatform.instance = originalPathProvider;
      await tempDir.delete(recursive: true);
    });

    Widget host(List<MediaLibraryEntry> entries) => ProviderScope(
      overrides: [
        mediaLibraryNotifierProvider.overrideWith(
          (ref) => _SeededLibraryNotifier(MediaLibraryState(entries: entries)),
        ),
        appSettingsRepositoryProvider.overrideWithValue(_FakeSettingsRepo()),
        mediaDeletionCoordinatorProvider.overrideWithValue(
          _RecordingDeletionCoordinator(),
        ),
        mediaRepositoryProvider.overrideWithValue(_RecordingMediaRepo()),
        diveRepositoryProvider.overrideWithValue(_FakeDiveRepo()),
        currentDiverIdProvider.overrideWith((ref) => _FixedDiverIdNotifier()),
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
        mediaSourceResolverRegistryProvider.overrideWithValue(
          MediaSourceResolverRegistry({
            MediaSourceType.localFile: _UnavailableResolver(),
          }),
        ),
        // The grid's thumbnails stay unresolvable; only the share's
        // full-resolution read has to succeed.
        exportBytesProvider.overrideWith(
          (ref, MediaItem arg) async => ResolvedAssetResult(
            bytes: Uint8List.fromList([1, 2, 3, 4]),
            status: ResolutionStatus.resolved,
          ),
        ),
      ],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: MediaLibraryView()),
      ),
    );

    testWidgets('a completed share ends the mode', (tester) async {
      await tester.pumpWidget(
        host([entry('a', diveId: 'd1'), entry('b', diveId: 'd1')]),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('enter_selection')));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(MediaLibraryTile).at(0));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);

      // Writing the share temp file is real I/O, which deadlocks under the
      // test zone's fake async unless it runs through runAsync. Wait for the
      // platform call rather than a fixed span: how long the resolve and the
      // write take belongs to the filesystem, so any constant is a race a
      // slow runner eventually loses. The deadline only bounds a share that
      // never arrives, and the assertions below are what fail when it does
      // not.
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('selection_action_share')));
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        while (platform.calls.isEmpty && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        // The call is recorded on entry to the fake's share(); one more turn
        // lets the bar's handler resume and report its outcome.
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pump();

      expect(platform.calls, hasLength(1));
      expect(
        find.byKey(const ValueKey('selection_exit')),
        findsNothing,
        reason: 'a completed share must return the diver to the normal list',
      );
    });

    testWidgets('a share that resolves nothing keeps the selection', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mediaLibraryNotifierProvider.overrideWith(
              (ref) => _SeededLibraryNotifier(
                MediaLibraryState(entries: [entry('a', diveId: 'd1')]),
              ),
            ),
            appSettingsRepositoryProvider.overrideWithValue(
              _FakeSettingsRepo(),
            ),
            mediaDeletionCoordinatorProvider.overrideWithValue(
              _RecordingDeletionCoordinator(),
            ),
            mediaRepositoryProvider.overrideWithValue(_RecordingMediaRepo()),
            diveRepositoryProvider.overrideWithValue(_FakeDiveRepo()),
            currentDiverIdProvider.overrideWith(
              (ref) => _FixedDiverIdNotifier(),
            ),
            validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
            mediaSourceResolverRegistryProvider.overrideWithValue(
              MediaSourceResolverRegistry({
                MediaSourceType.localFile: _UnavailableResolver(),
              }),
            ),
            exportBytesProvider.overrideWith(
              (ref, MediaItem arg) async => const ResolvedAssetResult(
                status: ResolutionStatus.unavailable,
              ),
            ),
          ],
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: MediaLibraryView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('enter_selection')));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(MediaLibraryTile).at(0));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('selection_action_share')));
      await tester.pumpAndSettle();

      expect(platform.calls, isEmpty);
      expect(
        find.text('1 selected'),
        findsOneWidget,
        reason: 'a share that shared nothing must keep the selection',
      );
    });
  });
}
