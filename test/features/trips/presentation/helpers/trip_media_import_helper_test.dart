import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_attach_target.dart';
import 'package:submersion/features/media/presentation/helpers/media_hold.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/trips/data/repositories/trip_media_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/helpers/trip_media_import_helper.dart';
import 'package:submersion/features/trips/presentation/providers/trip_media_providers.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// Add photos on a trip (issue #1746): the picks are held as rows on the
/// trip itself, deduplicated against what the trip already has.
class _Import implements MediaImportService {
  List<MediaItem>? linkedSeen;

  @override
  Future<List<PreparedMedia>> prepareForTrip({
    required List<AssetInfo> selectedAssets,
    required String tripId,
    List<MediaItem> linked = const [],
  }) async {
    linkedSeen = linked;
    final known = {for (final m in linked) m.platformAssetId};
    return [
      for (final a in selectedAssets)
        if (!known.contains(a.id))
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
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Records which profile the trip's media was read for.
class _Trips extends TripMediaRepository {
  String? readFor;

  @override
  Future<List<MediaItem>> getMediaForTrip(
    String tripId, {
    String? diverId,
  }) async {
    readFor = diverId;
    return const [];
  }
}

AssetInfo _asset(String id) => AssetInfo(
  id: id,
  type: AssetType.image,
  createDateTime: DateTime(2026, 4, 12, 19),
  width: 300,
  height: 200,
);

void main() {
  test('TripAttachTarget owns every file', () {
    expect(const TripAttachTarget('t1').ownsEveryFile, isTrue);
    expect(const TripAttachTarget('t1'), const TripAttachTarget('t1'));
  });

  testWidgets('holdSelectedAssets holds rows for the trip and skips photos '
      'already on it', (tester) async {
    final import = _Import();
    final held = <HeldMediaAdd>[];
    late bool result;
    final onTrip = MediaItem(
      id: 'stored',
      tripId: 't1',
      platformAssetId: 'old',
      mediaType: MediaType.photo,
      takenAt: DateTime.utc(2026, 4, 12),
      createdAt: DateTime.utc(2026, 4, 12),
      updatedAt: DateTime.utc(2026, 4, 12),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [mediaImportServiceProvider.overrideWithValue(import)],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () async =>
                  result = await TripMediaImportHelper.holdSelectedAssets(
                    ref: ref,
                    tripId: 't1',
                    selectedAssets: [_asset('old'), _asset('new')],
                    linked: [onTrip],
                    onHold: held.addAll,
                  ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    expect(result, isTrue);
    expect([for (final a in held) a.preview.id], ['row-new']);
    expect(held.single.preview.tripId, 't1');
    expect(held.single.preview.diveId, isNull);
    expect(import.linkedSeen, [onTrip]);
  });

  testWidgets('the trip media Add photos dedupes against is the active '
      "profile's, as the gallery shows it", (tester) async {
    final trips = _Trips();
    final session = EditSession<Trip>(
      Trip(
        id: 't1',
        name: 'Red Sea',
        startDate: DateTime(2030, 6, 1),
        endDate: DateTime(2030, 6, 8),
        createdAt: DateTime(2030),
        updatedAt: DateTime(2030),
      ),
    );
    addTearDown(session.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tripMediaRepositoryProvider.overrideWithValue(trips),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () =>
                  TripMediaImportHelper.tripMediaAndHeld(ref, session),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    expect(trips.readFor, 'me');
  });
}
