import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/media/domain/services/video_version_rules.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';

/// Which version of a server video plays and which is scanned (issue #6158).
void main() {
  VideoVersion play({
    bool hasOriginal = true,
    VideoVersion? chosen,
    PlayOriginals setting = PlayOriginals.never,
    NetworkKind? network,
  }) => versionToPlay(
    hasOriginal: hasOriginal,
    chosen: chosen,
    setting: setting,
    network: network,
  );

  const networks = <NetworkKind?>[null, ...NetworkKind.values];

  test('"Never" plays the smaller copy on every network', () {
    for (final network in networks) {
      expect(play(network: network), VideoVersion.smaller, reason: '$network');
    }
  });

  test('"On Wi-Fi" plays the original only on an unmetered network', () {
    for (final network in networks) {
      expect(
        play(setting: PlayOriginals.onWifi, network: network),
        network == NetworkKind.unmetered
            ? VideoVersion.original
            : VideoVersion.smaller,
        reason: '$network',
      );
    }
  });

  test('"Always" plays the original on every network', () {
    for (final network in networks) {
      expect(
        play(setting: PlayOriginals.always, network: network),
        VideoVersion.original,
        reason: '$network',
      );
    }
  });

  test('a choice made by hand beats every default', () {
    for (final setting in PlayOriginals.values) {
      for (final chosen in VideoVersion.values) {
        expect(
          play(
            chosen: chosen,
            setting: setting,
            network: NetworkKind.unmetered,
          ),
          chosen,
          reason: '$setting $chosen',
        );
      }
    }
  });

  test('without an original the smaller copy plays, whatever was asked', () {
    expect(
      play(
        hasOriginal: false,
        chosen: VideoVersion.original,
        setting: PlayOriginals.always,
        network: NetworkKind.unmetered,
      ),
      VideoVersion.smaller,
    );
  });

  test('only the default asks before reading an original, off Wi-Fi', () {
    for (final network in networks) {
      expect(
        asksBeforeScanningOriginal(byDefault: true, network: network),
        network != NetworkKind.unmetered,
        reason: '$network',
      );
      expect(
        asksBeforeScanningOriginal(byDefault: false, network: network),
        isFalse,
        reason: '$network by name',
      );
    }
  });

  group('a choice is offered', () {
    test('unless both lengths are known and equal', () {
      expect(
        const VideoVersionSizes(smaller: 10, original: 10).offersChoice,
        isFalse,
      );
      expect(
        const VideoVersionSizes(smaller: 10, original: 20).offersChoice,
        isTrue,
      );
    });

    test('without a size when a length is not known', () {
      expect(const VideoVersionSizes(original: 20).offersChoice, isTrue);
      expect(const VideoVersionSizes(smaller: 10).offersChoice, isTrue);
      expect(const VideoVersionSizes().offersChoice, isTrue);
    });

    test('never when the server refuses the original', () {
      expect(
        const VideoVersionSizes(
          smaller: 10,
          originalRefused: true,
        ).offersChoice,
        isFalse,
      );
    });
  });
}
