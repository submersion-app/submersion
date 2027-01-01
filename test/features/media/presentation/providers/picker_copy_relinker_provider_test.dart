import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/data/services/picker_copy_relinker.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';

import '../../../../helpers/fake_photo_picker_service.dart';

/// The app's one [PickerCopyRelinker] (issue #5400), wired to the photo
/// picker service's permission.
void main() {
  test('asks the photo picker service for access before searching', () async {
    final container = ProviderContainer(
      overrides: [
        photoPickerServiceProvider.overrideWithValue(
          FakePhotoPickerService(permission: PhotoPermissionStatus.denied),
        ),
      ],
    );
    addTearDown(container.dispose);

    final relinker = container.read(pickerCopyRelinkerProvider);
    final data = await relinker.relink(
      MediaItem(
        id: 'v1',
        mediaType: MediaType.video,
        sourceType: MediaSourceType.localFile,
        localPath: '/data/user/0/app.submersion/cache/file_picker/1/VID_1.mp4',
        originalFilename: 'VID_1.mp4',
        takenAt: DateTime.utc(2026, 12, 3),
        createdAt: DateTime.utc(2026, 12, 3),
        updatedAt: DateTime.utc(2026, 12, 3),
      ),
    );

    // No access: inconclusive, and the library was never asked.
    expect((data! as UnavailableData).kind, UnavailableKind.accessDenied);
    // One for the app, so its misses last the session.
    expect(container.read(pickerCopyRelinkerProvider), same(relinker));
  });
}
