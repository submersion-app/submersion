import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';

/// Whether the ways into the lake map are shown: the lake rows of the site
/// catalogue open a map, and the dive sites map outlines the lakes.
void main() {
  ProviderContainer containerWith({bool offered = true, bool canDraw = true}) {
    final container = ProviderContainer(
      overrides: <Override>[
        lakeMapOfferedProvider.overrideWithValue(offered),
        lakeRendererAvailableProvider.overrideWithValue(canDraw),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('a build that has the lake map, on a device that can draw it, '
      'offers it', () {
    expect(containerWith().read(lakeMapUsableProvider), isTrue);
  });

  test('a build that leaves the lake map out does not', () {
    expect(containerWith(offered: false).read(lakeMapUsableProvider), isFalse);
  });

  test('nor does a device that cannot draw it', () {
    expect(containerWith(canDraw: false).read(lakeMapUsableProvider), isFalse);
  });

  test('a lake view that found it cannot be drawn closes the ways in for '
      'the rest of the session, and whoever watches is told', () {
    final container = containerWith();
    final seen = <bool>[];
    container.listen(
      lakeMapUsableProvider,
      (_, usable) => seen.add(usable),
      fireImmediately: true,
    );

    container.read(lakeRendererUnsupportedProvider.notifier).state = true;

    expect(container.read(lakeMapUsableProvider), isFalse);
    expect(seen, [true, false]);
  });
}
