import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/species_id/domain/entities/original_scan_state.dart';
import 'package:submersion/features/species_id/domain/services/analyse_choices.dart';

/// What the labels menu offers to analyse (issue #6158).
void main() {
  AnalyseChoices choices({
    bool offersChoice = true,
    bool originalByDefault = false,
    bool actionEnabled = true,
    bool busy = false,
    bool scanningOriginal = false,
    OriginalScanState? original,
    int? originalBytes = 3000,
    bool originalHere = false,
  }) => analyseChoices(
    offersChoice: offersChoice,
    originalByDefault: originalByDefault,
    actionEnabled: actionEnabled,
    busy: busy,
    scanningOriginal: scanningOriginal,
    original: original,
    originalBytes: originalBytes,
    originalHere: originalHere,
  );

  test('with the smaller copy as default, the original is the second item, '
      'with its size', () {
    final c = choices();
    expect(c.first, (
      version: VideoVersion.smaller,
      named: false,
      enabled: true,
      bytes: null,
    ));
    expect(c.second, (
      version: VideoVersion.original,
      named: true,
      enabled: true,
      bytes: 3000,
    ));
    expect(c.stop, isFalse);
  });

  test('with the original as default, Analyse has its size and the smaller '
      'copy is second', () {
    final c = choices(originalByDefault: true);
    expect(c.first, (
      version: VideoVersion.original,
      named: false,
      enabled: true,
      bytes: 3000,
    ));
    expect(c.second, (
      version: VideoVersion.smaller,
      named: true,
      enabled: true,
      bytes: null,
    ));
  });

  test('without a choice there is one item, whatever the default', () {
    final c = choices(offersChoice: false, originalByDefault: true);
    expect(c.first.version, VideoVersion.smaller);
    expect(c.first.bytes, isNull);
    expect(c.second, isNull);
  });

  test('an original already here costs nothing, so it shows no size', () {
    expect(choices(originalHere: true).second!.bytes, isNull);
    expect(
      choices(originalByDefault: true, originalHere: true).first.bytes,
      isNull,
    );
  });

  test('a scan of the smaller copy leaves only the original to pick', () {
    final c = choices(busy: true);
    expect(c.first.enabled, isFalse);
    expect(c.second!.enabled, isTrue);
    final byDefault = choices(busy: true, originalByDefault: true);
    expect(byDefault.first.enabled, isTrue);
    expect(byDefault.second!.enabled, isFalse);
  });

  test('a scan of the original leaves nothing to pick', () {
    final c = choices(busy: true, scanningOriginal: true);
    expect(c.first.enabled, isFalse);
    expect(c.second!.enabled, isFalse);
  });

  test('an original on its way can be stopped, and nothing else asked '
      'for', () {
    for (final state in const [
      OriginalScanQueued(),
      OriginalScanDownloading(0.5),
    ]) {
      final c = choices(original: state);
      expect(c.stop, isTrue);
      expect(c.first.enabled, isFalse);
      expect(c.second!.enabled, isFalse);
    }
  });

  test('after a failure both can be asked for', () {
    final c = choices(original: const OriginalScanFailed());
    expect(c.stop, isFalse);
    expect(c.first.enabled, isTrue);
    expect(c.second!.enabled, isTrue);
  });

  test('with no model nothing can', () {
    final c = choices(actionEnabled: false);
    expect(c.first.enabled, isFalse);
    expect(c.second!.enabled, isFalse);
  });
}
