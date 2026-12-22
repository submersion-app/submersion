import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/data/services/linked_gallery_assets.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/trips/data/repositories/trip_media_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/dive_candidate.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/providers/trip_media_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/features/media/presentation/helpers/media_hold.dart';
import 'package:submersion/features/trips/presentation/editing/trip_dives_sitting.dart';
import 'package:submersion/features/trips/presentation/editing/trip_photos_sitting.dart';
import 'package:submersion/features/trips/presentation/helpers/trip_scan_in_sitting.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';

/// Photo picker that always denies permission.
class _DeniedPicker implements PhotoPickerService {
  @override
  Future<PhotoPermissionStatus> currentPermission() => checkPermission();

  @override
  Future<PhotoPermissionStatus> requestPermission() async =>
      PhotoPermissionStatus.denied;

  @override
  Future<PhotoPermissionStatus> checkPermission() async =>
      PhotoPermissionStatus.denied;

  @override
  Future<List<AssetInfo>> getAssetsInDateRange(DateTime s, DateTime e) async =>
      [];

  @override
  Future<Uint8List?> getThumbnail(String id, {int size = 200}) async => null;

  @override
  Future<Uint8List?> getFileBytes(String id) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Photo picker with access granted over a fixed library.
class _GrantedPicker implements PhotoPickerService {
  @override
  Future<PhotoPermissionStatus> currentPermission() => checkPermission();

  _GrantedPicker(this.library);

  final List<AssetInfo> library;

  @override
  Future<PhotoPermissionStatus> requestPermission() async =>
      PhotoPermissionStatus.authorized;

  @override
  Future<PhotoPermissionStatus> checkPermission() async =>
      PhotoPermissionStatus.authorized;

  @override
  Future<List<AssetInfo>> getAssetsInDateRange(DateTime s, DateTime e) async =>
      library;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Trip repository whose candidate lookup returns nothing.
class _FixedTripMediaRepository extends TripMediaRepository {
  final List<MediaItem> items;
  _FixedTripMediaRepository(this.items);

  @override
  Future<List<MediaItem>> getMediaForTrip(
    String tripId, {
    String? diverId,
  }) async => items;

  @override
  Future<Set<String>> undatedMediaIds(List<String> mediaIds) async => {};
}

class _NoCandidatesRepo extends TripRepository {
  @override
  Future<List<DiveCandidate>> findCandidateDivesForTrip({
    required String tripId,
    required DateTime startDate,
    required DateTime endDate,
    required String diverId,
  }) async => [];
}

/// Trip repository whose candidate lookup fails the way a locked database
/// does.
class _FailingCandidatesRepo extends TripRepository {
  @override
  Future<List<DiveCandidate>> findCandidateDivesForTrip({
    required String tripId,
    required DateTime startDate,
    required DateTime endDate,
    required String diverId,
  }) async => throw StateError('database is locked');
}

/// Trip repository that records the diverId it was queried with, so tests
/// can assert which diver's dives get searched.
class _RecordingCandidatesRepo extends TripRepository {
  String? lastDiverId;

  @override
  Future<List<DiveCandidate>> findCandidateDivesForTrip({
    required String tripId,
    required DateTime startDate,
    required DateTime endDate,
    required String diverId,
  }) async {
    lastDiverId = diverId;
    return [];
  }
}

/// Mock CurrentDiverIdNotifier pinned to a fixed active diver.
class _FixedDiverIdNotifier extends StateNotifier<String?>
    implements CurrentDiverIdNotifier {
  _FixedDiverIdNotifier(super.diverId);

  @override
  Future<void> setCurrentDiver(String id) async => state = id;

  @override
  Future<void> clearCurrentDiver() async => state = null;
}

/// An import service that prepares one row per asset and writes nothing.
class _PreparingImport implements MediaImportService {
  @override
  Future<List<PreparedMedia>> prepareForDive({
    required List<AssetInfo> selectedAssets,
    required Dive dive,
  }) async => [
    for (final a in selectedAssets)
      (
        item: MediaItem(
          id: 'row-${a.id}',
          diveId: dive.id,
          platformAssetId: a.id,
          mediaType: MediaType.photo,
          takenAt: a.createDateTime,
          createdAt: a.createDateTime,
          updatedAt: a.createDateTime,
        ),
        enrichment: null,
      ),
  ];

  @override
  Future<List<PreparedMedia>> prepareForTrip({
    required List<AssetInfo> selectedAssets,
    required String tripId,
    List<MediaItem> linked = const [],
  }) async => [
    for (final a in selectedAssets)
      (
        item: MediaItem(
          id: 'row-${a.id}',
          tripId: tripId,
          platformAssetId: a.id,
          mediaType: MediaType.photo,
          takenAt: a.createDateTime,
          createdAt: a.createDateTime,
          updatedAt: a.createDateTime,
        ),
        enrichment: null,
      ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A trip's sitting that can hold photos, with writers that write nothing.
EditSession<Trip> _tripSitting({String? diverId}) {
  final session = EditSession<Trip>(_trip(diverId: diverId));
  holdSittingMedia(
    session,
    SittingMediaWriters(
      writeRows: (_) async => const [],
      insertNetwork: (_) async => const [],
      unlink: (_) async {},
      replace: (_, _, _) async {},
      drainDeletes: () async {},
      enqueueUpload: (_) {},
    ),
    cardId: 'photos',
  );
  return session;
}

/// Trip repository offering [candidates] for any dates.
class _CandidatesRepo extends TripRepository {
  _CandidatesRepo(this.candidates);

  final List<DiveCandidate> candidates;

  @override
  Future<List<DiveCandidate>> findCandidateDivesForTrip({
    required String tripId,
    required DateTime startDate,
    required DateTime endDate,
    required String diverId,
  }) async => candidates;
}

Trip _trip({String? diverId}) => Trip(
  id: 'trip-1',
  diverId: diverId,
  name: 'Bonaire',
  startDate: DateTime(2026, 3, 25),
  endDate: DateTime(2026, 3, 30),
  createdAt: DateTime(2026, 1, 1),
  updatedAt: DateTime(2026, 1, 1),
);

/// Pumps a button that invokes [onPressed] with a live context + ref.
Future<void> pumpActionButton(
  WidgetTester tester,
  List<Override> extra,
  void Function(BuildContext, WidgetRef) onPressed,
) async {
  final overrides = await getBaseOverrides();
  // Let `extra` overrides win when they target a provider the base list
  // already overrides (e.g. currentDiverIdProvider); Riverpod disallows
  // overriding the same provider twice in one ProviderScope.
  final extraOrigins = extra.map((o) => o.origin).toSet();
  final deduped = overrides.where((o) => !extraOrigins.contains(o.origin));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [...deduped, ...extra].cast(),
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Consumer(
          builder: (context, ref, _) => Scaffold(
            body: ElevatedButton(
              onPressed: () => onPressed(context, ref),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('Scan for dives explains when there is no active diver', (
    tester,
  ) async {
    final session = _tripSitting(diverId: 'BAB');
    addTearDown(session.dispose);
    // The trip has an owner; what is missing is the *active* diver, so the
    // guard and its message must both be about the active diver. The base
    // overrides pin currentDiverIdProvider to null.
    await pumpActionButton(
      tester,
      const [],
      (context, ref) => scanForTripDivesInSitting(context, ref, session),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    // No scan runs, but the user gets feedback instead of a silent no-op.
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(
      find.text('Select an active diver to scan for dives'),
      findsOneWidget,
    );
  });

  testWidgets('Scan for dives shows a no-matches snackbar', (tester) async {
    final session = _tripSitting(diverId: 'd1');
    addTearDown(session.dispose);
    await pumpActionButton(tester, [
      tripRepositoryProvider.overrideWithValue(_NoCandidatesRepo()),
      currentDiverIdProvider.overrideWith((ref) => _FixedDiverIdNotifier('d1')),
    ], (context, ref) => scanForTripDivesInSitting(context, ref, session));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('No matching dives found'), findsOneWidget);
  });

  testWidgets('a failed Scan for dives says so without the exception', (
    tester,
  ) async {
    final session = _tripSitting(diverId: 'd1');
    addTearDown(session.dispose);
    await pumpActionButton(tester, [
      tripRepositoryProvider.overrideWithValue(_FailingCandidatesRepo()),
      currentDiverIdProvider.overrideWith((ref) => _FixedDiverIdNotifier('d1')),
    ], (context, ref) => scanForTripDivesInSitting(context, ref, session));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text("Couldn't scan for dives. Try again."), findsOneWidget);
    expect(find.textContaining('database is locked'), findsNothing);
  });

  testWidgets('Scan for dives searches the active diver, not the trip owner '
      '(shared trip)', (tester) async {
    // Trip is owned by BAB but shared with, and being viewed by, MAB.
    final session = _tripSitting(diverId: 'BAB');
    addTearDown(session.dispose);
    final repo = _RecordingCandidatesRepo();
    await pumpActionButton(tester, [
      tripRepositoryProvider.overrideWithValue(repo),
      currentDiverIdProvider.overrideWith(
        (ref) => _FixedDiverIdNotifier('MAB'),
      ),
    ], (context, ref) => scanForTripDivesInSitting(context, ref, session));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(repo.lastDiverId, 'MAB');
  });

  testWidgets('a failed Scan photos says so without the exception', (
    tester,
  ) async {
    final session = _tripSitting();
    addTearDown(session.dispose);
    await pumpActionButton(tester, [
      divesForTripProvider(
        'trip-1',
      ).overrideWith((ref) async => throw StateError('database is locked')),
    ], (context, ref) => scanTripPhotosInSitting(context, ref, session));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text("Couldn't scan for photos. Try again."), findsOneWidget);
    expect(find.textContaining('database is locked'), findsNothing);
  });

  testWidgets('Scan photos counts a photo linked on another device as '
      'already linked, not new (#885)', (tester) async {
    final session = _tripSitting();
    addTearDown(session.dispose);
    final dive = Dive(id: 'd1', dateTime: DateTime(2026, 3, 26, 10));
    // Linked on the iPhone, so the synced row carries the iPhone's id; this
    // device's library knows the same photo as 'mac-1'.
    final row = MediaItem(
      id: 'm1',
      diveId: 'd1',
      platformAssetId: 'iphone-1',
      mediaType: MediaType.photo,
      takenAt: DateTime.utc(2026, 3, 26, 10, 10),
      createdAt: DateTime.utc(2026, 3, 26),
      updatedAt: DateTime.utc(2026, 3, 26),
    );
    final photo = AssetInfo(
      id: 'mac-1',
      type: AssetType.image,
      createDateTime: DateTime(2026, 3, 26, 10, 10),
      width: 4032,
      height: 3024,
    );
    await pumpActionButton(tester, [
      divesForTripProvider('trip-1').overrideWith((ref) async => [dive]),
      tripMediaRepositoryProvider.overrideWithValue(
        _FixedTripMediaRepository([row]),
      ),
      validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
      photoPickerServiceProvider.overrideWithValue(_GrantedPicker([photo])),
      linkedGalleryAssetsProvider.overrideWithValue(
        LinkedGalleryAssets(
          resolve: (item) async => item.id == 'm1'
              ? const ResolutionResult(
                  localAssetId: 'mac-1',
                  status: ResolutionStatus.resolved,
                )
              : const ResolutionResult(status: ResolutionStatus.unavailable),
        ),
      ),
    ], (context, ref) => scanTripPhotosInSitting(context, ref, session));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    expect(find.text('All photos already linked'), findsOneWidget);
    expect(find.textContaining('new photos'), findsNothing);
  });

  group('in a trip page sitting (issue #4527)', () {
    final dive = Dive(id: 'd1', dateTime: DateTime(2026, 3, 26, 10));

    testWidgets('Scan photos on a trip with no dives offers its photos for '
        'the trip itself, unticked (issue #1746)', (tester) async {
      final session = _tripSitting();
      addTearDown(session.dispose);
      final photo = AssetInfo(
        id: 'p1',
        type: AssetType.image,
        createDateTime: DateTime(2026, 3, 26, 19),
        width: 4032,
        height: 3024,
      );
      await pumpActionButton(tester, [
        divesForTripProvider('trip-1').overrideWith((ref) async => <Dive>[]),
        tripMediaRepositoryProvider.overrideWithValue(
          _FixedTripMediaRepository(const []),
        ),
        validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
        photoPickerServiceProvider.overrideWithValue(_GrantedPicker([photo])),
        mediaImportServiceProvider.overrideWithValue(_PreparingImport()),
      ], (context, ref) => scanTripPhotosInSitting(context, ref, session));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();

      expect(find.text('Add dives first to link photos'), findsNothing);
      await tester.tap(find.text('Not during a dive'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilledButton).last);
      await tester.pumpAndSettle();

      final held = heldTripPhotos(session).single;
      expect(held.tripId, 'trip-1');
      expect(held.diveId, isNull);
    });

    testWidgets('Scan photos scans the dives the sitting holds, and holds '
        'the photos chosen', (tester) async {
      final session = _tripSitting();
      addTearDown(session.dispose);
      holdScannedDives(
        session,
        _CandidatesRepo(const []),
        [DiveCandidate(dive: dive)],
        ['d1'],
      );
      final photo = AssetInfo(
        id: 'p1',
        type: AssetType.image,
        createDateTime: DateTime(2026, 3, 26, 10, 10),
        width: 4032,
        height: 3024,
      );
      await pumpActionButton(tester, [
        divesForTripProvider('trip-1').overrideWith((ref) async => <Dive>[]),
        tripMediaRepositoryProvider.overrideWithValue(
          _FixedTripMediaRepository(const []),
        ),
        validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
        photoPickerServiceProvider.overrideWithValue(_GrantedPicker([photo])),
        mediaImportServiceProvider.overrideWithValue(_PreparingImport()),
      ], (context, ref) => scanTripPhotosInSitting(context, ref, session));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilledButton).last);
      await tester.pumpAndSettle();

      expect([for (final m in heldTripPhotos(session)) m.id], ['row-p1']);
      expect(session.changedCardIds, contains('photos'));
    });

    testWidgets('a second Scan photos counts the photos the sitting holds '
        'as linked, not new', (tester) async {
      final session = _tripSitting();
      addTearDown(session.dispose);
      final photo = AssetInfo(
        id: 'p1',
        type: AssetType.image,
        createDateTime: DateTime(2026, 3, 26, 10, 10),
        width: 4032,
        height: 3024,
      );
      addMediaToSitting(session, [
        HeldMediaRow((
          item: MediaItem(
            id: 'row-p1',
            diveId: 'd1',
            platformAssetId: 'p1',
            mediaType: MediaType.photo,
            takenAt: DateTime.utc(2026, 3, 26, 10, 10),
            createdAt: DateTime.utc(2026, 3, 26),
            updatedAt: DateTime.utc(2026, 3, 26),
          ),
          enrichment: null,
        )),
      ]);
      await pumpActionButton(tester, [
        divesForTripProvider('trip-1').overrideWith((ref) async => [dive]),
        tripMediaRepositoryProvider.overrideWithValue(
          _FixedTripMediaRepository(const []),
        ),
        validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
        photoPickerServiceProvider.overrideWithValue(_GrantedPicker([photo])),
        linkedGalleryAssetsProvider.overrideWithValue(
          LinkedGalleryAssets(
            resolve: (item) async => ResolutionResult(
              localAssetId: item.platformAssetId,
              status: ResolutionStatus.resolved,
            ),
          ),
        ),
      ], (context, ref) => scanTripPhotosInSitting(context, ref, session));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();

      expect(find.text('All photos already linked'), findsOneWidget);
    });

    testWidgets('Scan photos reports denied photo access and holds nothing', (
      tester,
    ) async {
      final session = _tripSitting();
      addTearDown(session.dispose);
      await pumpActionButton(tester, [
        divesForTripProvider('trip-1').overrideWith((ref) async => [dive]),
        tripMediaRepositoryProvider.overrideWithValue(
          _FixedTripMediaRepository(const []),
        ),
        validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
        photoPickerServiceProvider.overrideWithValue(_DeniedPicker()),
      ], (context, ref) => scanTripPhotosInSitting(context, ref, session));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();

      expect(heldTripPhotos(session), isEmpty);
    });

    testWidgets('Lightroom asks to add dives first when the trip has none', (
      tester,
    ) async {
      final session = _tripSitting();
      addTearDown(session.dispose);
      await pumpActionButton(
        tester,
        [divesForTripProvider('trip-1').overrideWith((ref) async => <Dive>[])],
        (context, ref) => scanLightroomForTripInSitting(context, ref, session),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();

      expect(find.text('Add dives first to link photos'), findsOneWidget);
    });

    testWidgets('Scan for dives holds the dives chosen, and offers none the '
        'sitting holds', (tester) async {
      final session = _tripSitting();
      addTearDown(session.dispose);
      await pumpActionButton(tester, [
        tripRepositoryProvider.overrideWithValue(
          _CandidatesRepo([DiveCandidate(dive: dive)]),
        ),
        currentDiverIdProvider.overrideWith(
          (ref) => _FixedDiverIdNotifier('d1'),
        ),
      ], (context, ref) => scanForTripDivesInSitting(context, ref, session));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilledButton).last);
      await tester.pumpAndSettle();

      expect([for (final d in scannedDivesOf(session).dives) d.id], ['d1']);

      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(find.text('No matching dives found'), findsOneWidget);
    });
  });
}
