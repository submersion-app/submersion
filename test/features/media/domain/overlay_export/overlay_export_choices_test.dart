import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/domain/overlay_export/overlay_export_choices.dart';

/// What the Export with overlays sheet draws (issues #5143, #5887).
void main() {
  test('diver names default off', () {
    expect(const OverlayExportChoices().divers, isFalse);
  });

  test('diver names copy and count in equality', () {
    const off = OverlayExportChoices();
    final on = off.copyWith(divers: true);
    expect(on.divers, isTrue);
    expect(on, isNot(off));
    expect(on.copyWith(size: OverlaySize.large).divers, isTrue);
  });
}
