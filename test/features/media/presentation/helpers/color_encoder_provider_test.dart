import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/presentation/helpers/share_preparation.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/linux_ffmpeg_providers.dart';

/// When videos can be re-encoded (issues #3521, #3606).
void main() {
  // Watching for ffmpeg listens for the app coming back to the front.
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => addTearDown(resetLinuxFfmpegFound));

  ProviderContainer container({
    required bool linux,
    Future<bool> Function()? probe,
  }) {
    final c = ProviderContainer(
      overrides: [
        isLinuxPlatformProvider.overrideWithValue(linux),
        ffmpegProbeProvider.overrideWithValue(probe ?? () async => false),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('off Linux nothing is looked for', () {
    final c = container(
      linux: false,
      probe: () async => fail('looked for ffmpeg'),
    );
    expect(c.read(colorEncoderProvider), isNotNull);
  });

  test('on Linux there is one once ffmpeg can write videos', () {
    expect(container(linux: true).read(colorEncoderProvider), isNull);
    linuxFfmpegFound = true;
    expect(container(linux: true).read(colorEncoderProvider), isNull);
    linuxFfmpegEncodes = true;
    expect(container(linux: true).read(colorEncoderProvider), isNotNull);
  });

  test('an ffmpeg installed since is found when something watches', () async {
    final c = container(
      linux: true,
      probe: () async {
        // As a real look does, it answers later.
        await Future<void>.delayed(Duration.zero);
        return linuxFfmpegFound = linuxFfmpegEncodes = true;
      },
    );
    final seen = <bool>[];
    c.listen(
      colorEncoderProvider,
      (_, encoder) => seen.add(encoder != null),
      fireImmediately: true,
    );
    await c.read(linuxFfmpegCheckProvider.future);
    await c.pump();
    expect(seen.first, isFalse);
    expect(seen.last, isTrue);
  });
}
