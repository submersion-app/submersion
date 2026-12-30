import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/linked_gallery_assets.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_metadata.dart';
import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/features/media/presentation/helpers/dive_gallery_scan_in_sitting.dart';
import 'package:submersion/features/media/presentation/helpers/media_hold.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/test_app.dart';

final _dive = Dive(
  id: 'd1',
  dateTime: DateTime.utc(2026, 7, 1, 10),
  entryTime: DateTime.utc(2026, 7, 1, 10),
  exitTime: DateTime.utc(2026, 7, 1, 10, 50),
);

class _Dives extends Fake implements DiveRepository {
  @override
  Future<List<Dive>> getDivesInRange(
    DateTime start,
    DateTime end, {
    String? diverId,
  }) async => [_dive];
}

final _onServer = MediaItem(
  id: 'onServer',
  diveId: 'd1',
  mediaType: MediaType.photo,
  sourceType: MediaSourceType.serviceConnector,
  remoteAssetId: 'im1',
  originalFilename: 'IMG_1.HEIC',
  takenAt: DateTime.utc(2026, 7, 1, 10, 30),
  createdAt: DateTime.utc(2026, 7, 1),
  updatedAt: DateTime.utc(2026, 7, 1),
);

/// A dive with [stored] on it.
class _Media extends Fake implements MediaRepository {
  _Media(this.stored);

  final List<MediaItem> stored;

  @override
  Future<List<MediaItem>> getGalleryLinksForDive(String diveId) async => stored;
}

/// The phone still holds the same photo.
class _Gallery extends Fake implements PhotoPickerService {
  @override
  bool get supportsGalleryBrowsing => true;

  @override
  Future<PhotoPermissionStatus> requestPermission() async =>
      PhotoPermissionStatus.authorized;

  @override
  Future<PhotoPermissionStatus> checkPermission() async =>
      PhotoPermissionStatus.authorized;

  @override
  Future<MediaSourceMetadata?> getAssetMetadata(String assetId) async => null;

  @override
  Future<String?> getFilePath(String assetId) async => null;

  @override
  Future<List<AssetInfo>> getAssetsInDateRange(
    DateTime start,
    DateTime end,
  ) async => [
    AssetInfo(
      id: 'g1',
      type: AssetType.image,
      createDateTime: DateTime(2026, 7, 1, 10, 30),
      width: 4000,
      height: 3000,
      filename: 'IMG_1.HEIC',
    ),
  ];
}

class _Import extends Fake implements MediaImportService {}

/// The Media card's gallery scan beside a photo Immich holds (issue #6293).
void main() {
  /// Scans the gallery once [edit] has changed a dive that has [stored] on it.
  Future<void> scan(
    WidgetTester tester, {
    List<MediaItem>? stored,
    void Function(EditSession<Dive> session)? edit,
  }) async {
    final session = EditSession<Dive>(_dive);
    addTearDown(session.dispose);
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
      cardId: DiveDetailSectionId.media.name,
    );
    edit?.call(session);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          diveRepositoryProvider.overrideWithValue(_Dives()),
          mediaRepositoryProvider.overrideWithValue(
            _Media(stored ?? [_onServer]),
          ),
          photoPickerServiceProvider.overrideWithValue(_Gallery()),
          mediaImportServiceProvider.overrideWithValue(_Import()),
          linkedGalleryAssetsProvider.overrideWithValue(
            const LinkedGalleryAssets(),
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () => scanGalleryInSitting(context, ref, session),
            child: const Text('scan'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('scan'));
    await tester.pumpAndSettle();
  }

  testWidgets('does not offer its copy on the phone', (tester) async {
    await scan(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('offers it once the edit has removed the photo', (tester) async {
    await scan(
      tester,
      edit: (session) => unlinkMediaInSitting(session, {'onServer'}),
    );
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  // Not on the dive in the database until Save.
  testWidgets('nor when an Immich scan added it in this edit', (tester) async {
    await scan(
      tester,
      stored: const [],
      edit: (session) => addMediaToSitting(session, [
        HeldMediaRow((item: _onServer, enrichment: null)),
      ]),
    );
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets("nor when this edit moved it here from the trip's photos", (
    tester,
  ) async {
    await scan(
      tester,
      stored: const [],
      edit: (session) => moveMediaToDiveInSitting(session, {_onServer: 'd1'}),
    );
    expect(find.byType(AlertDialog), findsNothing);
  });
}
