import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/presentation/helpers/media_scrubber_knots.dart';
import 'package:submersion/features/media/presentation/widgets/justified_media_grid.dart';

/// The Library's scrubber maps each photo to the scroll offset that shows
/// its row, and a group's first photo to its header (issue #5449).
void main() {
  JustifiedMediaTable table(List<JustifiedSection> sections) =>
      JustifiedMediaTable.build(
        sections: sections,
        paneWidth: 800,
        targetHeight: 100,
        gap: 4,
        inset: 4,
      );

  const big = 1e9;

  test('one section: each photo maps to its row\'s top', () {
    final ratios = [for (var i = 0; i < 41; i++) i.isEven ? 1.5 : 0.75];
    final t = table([
      JustifiedSection(headerExtents: const [], ratios: ratios),
    ]);
    final mapping = mediaScrubberMapping(t, const [41], topPadding: 4);

    for (var i = 0; i < 41; i++) {
      final top = t.rectOf(t.cellOf(0, i)).top + 4;
      final shown = mapping.scrollForSlot(i, maxScrollExtent: big);
      // A row's later photos sit between its top and the next row's.
      expect(shown, greaterThanOrEqualTo(top - 1e-9));
      final next = t.rectOf(t.cellOf(0, i)).bottom + 4 + 4;
      expect(shown, lessThan(next));
      // A row's first photo is exactly at its top.
      if (i == 0 ||
          t.rectOf(t.cellOf(0, i - 1)).top != t.rectOf(t.cellOf(0, i)).top) {
        expect(shown, top);
        expect(mapping.slotForScroll(top, maxScrollExtent: big), i);
      }
    }
  });

  test('a group\'s first photo maps to its first header', () {
    final t = table([
      const JustifiedSection(headerExtents: [30], ratios: [1.5, 1.5]),
      const JustifiedSection(headerExtents: [30, 20], ratios: [1.5, 1.5, 1.5]),
      const JustifiedSection(headerExtents: [30], ratios: [1.5]),
    ]);
    final mapping = mediaScrubberMapping(t, const [2, 3, 1], topPadding: 0);

    expect(mapping.scrollForSlot(0, maxScrollExtent: big), 0);
    expect(
      mapping.scrollForSlot(2, maxScrollExtent: big),
      t.rectOf(t.firstCellOf(1)).top,
    );
    expect(
      t.rectOf(t.firstCellOf(1)).top,
      lessThan(t.rectOf(t.cellOf(1, 0)).top),
    );
    expect(
      mapping.scrollForSlot(5, maxScrollExtent: big),
      t.rectOf(t.firstCellOf(2)).top,
    );
    expect(mapping.lastSlot, 5);
  });

  test('a section the table has not laid out yet maps only what it has', () {
    final t = table([
      const JustifiedSection(headerExtents: [], ratios: [1.5, 1.5, 1.5]),
    ]);
    // The view reports 5 loaded photos before the table is rebuilt.
    final mapping = mediaScrubberMapping(t, const [5], topPadding: 0);
    expect(mapping.lastSlot, 4);
    expect(
      mapping.scrollForSlot(2, maxScrollExtent: big),
      greaterThanOrEqualTo(0),
    );
  });

  test('no photos maps everything to the top', () {
    final t = table(const []);
    final mapping = mediaScrubberMapping(t, const [], topPadding: 8);
    expect(mapping.scrollForSlot(0, maxScrollExtent: big), 8);
    expect(mapping.lastSlot, 0);
  });
}
