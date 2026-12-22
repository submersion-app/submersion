import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/overlay_export/overlay_export_choices.dart';
import 'package:submersion/features/media/presentation/export/overlay_timeline_builder.dart';
import 'package:submersion/features/media/presentation/export/photo_overlay_export.dart';
import 'package:submersion/features/media/presentation/providers/color_correction_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/widgets/perdix_overlay/perdix_face_resolver.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

MediaItem _photo(String id) => MediaItem(
  id: id,
  diveId: 'd1',
  mediaType: MediaType.photo,
  sourceType: MediaSourceType.platformGallery,
  originalFilename: '$id.jpg',
  takenAt: DateTime.utc(2026),
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

/// A photo exported with its overlay drawn in (issue #5143).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
  const width = 640, height = 360;
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('photo_overlay_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          pathChannel,
          (call) async =>
              call.method == 'getTemporaryDirectory' ? temp.path : null,
        );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, null);
    await temp.delete(recursive: true);
  });

  /// A flat mid-grey photo.
  final grey = img.encodeJpg(
    img.Image(width: width, height: height)
      ..clear(img.ColorRgb8(128, 128, 128)),
    quality: 95,
  );

  Future<XFile?> export(WidgetTester tester, ResolvedAssetResult photo) async {
    late WidgetRef widgetRef;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          diverAutoColorCorrectionProvider.overrideWithValue(false),
          resolvedFullResolutionProvider.overrideWith(
            (ref, item) async => photo,
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            widgetRef = ref;
            return const SizedBox();
          },
        ),
      ),
    );
    return tester.runAsync<XFile?>(
      () => exportPhotoWithOverlays(
        widgetRef,
        _photo('p1'),
        const OverlayExportChoices(profile: false, species: false),
        sources: OverlaySources(
          faceAt: (s) => PerdixFaceData(diveTimeSeconds: s, depthMeters: 18),
          units: const AppSettings(),
        ),
        locale: const Locale('en'),
        theme: ThemeData(),
      ),
    );
  }

  testWidgets('the copy carries the face drawn in, under its own name', (
    tester,
  ) async {
    final file = await export(
      tester,
      ResolvedAssetResult(
        bytes: Uint8List.fromList(grey),
        status: ResolutionStatus.resolved,
      ),
    );

    expect(file, isNotNull);
    expect(file!.name, 'p1-overlay.jpg');
    expect(p.isWithin(temp.path, file.path), isTrue);
    final bytes = (await tester.runAsync(() => File(file.path).readAsBytes()))!;
    final out = img.decodeJpg(bytes)!;
    expect((out.width, out.height), (width, height));
    // The face's dark panel replaces some of the grey.
    var changed = 0;
    for (var y = 0; y < height; y += 4) {
      for (var x = 0; x < width; x += 4) {
        if ((out.getPixel(x, y).r - 128).abs() > 40) changed++;
      }
    }
    expect(changed, greaterThan(100));
  });

  testWidgets('a photo that cannot be read exports nothing', (tester) async {
    final file = await export(
      tester,
      const ResolvedAssetResult(status: ResolutionStatus.unavailable),
    );

    expect(file, isNull);
  });

  test('the copy is named after the original', () {
    expect(
      overlayExportName(_photo('IMG_0042'), '.mp4'),
      'IMG_0042-overlay.mp4',
    );
  });
}
