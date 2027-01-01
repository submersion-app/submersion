import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/domain/overlay_export/layer_availability.dart';

/// Why an export layer is off for an item (issue #5143).
void main() {
  group('diveLayerReason', () {
    test('an item on no dive', () {
      expect(
        diveLayerReason(hasDive: false, positioned: false, hasProfile: false),
        LayerUnavailable.noDive,
      );
    });

    test('an item not matched to a moment of the dive', () {
      expect(
        diveLayerReason(hasDive: true, positioned: false, hasProfile: true),
        LayerUnavailable.notPositioned,
      );
    });

    test('a dive with no profile', () {
      expect(
        diveLayerReason(hasDive: true, positioned: true, hasProfile: false),
        LayerUnavailable.noProfile,
      );
    });

    test('available', () {
      expect(
        diveLayerReason(hasDive: true, positioned: true, hasProfile: true),
        isNull,
      );
    });
  });

  group('speciesLayerReason', () {
    test('nothing found on the item', () {
      expect(
        speciesLayerReason(analysed: false, hasNames: false),
        LayerUnavailable.notAnalysed,
      );
    });

    test('animals found but none named', () {
      expect(
        speciesLayerReason(analysed: true, hasNames: false),
        LayerUnavailable.noNames,
      );
    });

    test('available', () {
      expect(speciesLayerReason(analysed: true, hasNames: true), isNull);
    });
  });

  group('diverLayerReason', () {
    test('no named diver', () {
      expect(diverLayerReason(namedDivers: 0), LayerUnavailable.noNamedDivers);
    });

    test('available', () {
      expect(diverLayerReason(namedDivers: 2), isNull);
    });
  });

  group('combinedReason', () {
    test('a selection has a layer when any item has it', () {
      expect(combinedReason([LayerUnavailable.noDive, null]), isNull);
    });

    test('none having it gives the first reason', () {
      expect(
        combinedReason([LayerUnavailable.noProfile, LayerUnavailable.noDive]),
        LayerUnavailable.noProfile,
      );
    });
  });
}
