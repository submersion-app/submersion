import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/export/overlay_sources.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';

/// What an export can draw for an item, read as the viewer reads it
/// (issue #5143).
void main() {
  final stored = MediaEnrichment(
    id: 'e1',
    mediaId: 'm1',
    diveId: 'd1',
    elapsedSeconds: 120,
    matchConfidence: MatchConfidence.values.first,
    createdAt: DateTime.utc(2026),
  );

  // Issue #5272: a photo on two dives draws the dive it is shown on, the
  // one its enrichment is for.
  group('overlayDiveOf', () {
    MediaItem onTwo({String? enrichedOn}) => MediaItem(
      id: 'm1',
      owners: const MediaOwners([
        MediaOwnerRef(MediaOwnerKind.dive, 'first'),
        MediaOwnerRef(MediaOwnerKind.dive, 'shown'),
      ]),
      mediaType: MediaType.photo,
      takenAt: DateTime.utc(2026),
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      enrichment: enrichedOn == null
          ? null
          : MediaEnrichment(
              id: 'e1',
              mediaId: 'm1',
              diveId: enrichedOn,
              elapsedSeconds: 60,
              matchConfidence: MatchConfidence.exact,
              createdAt: DateTime.utc(2026),
            ),
    );

    test('the dive its enrichment is for', () {
      expect(overlayDiveOf(onTwo(enrichedOn: 'shown')), 'shown');
    });

    test('with no enrichment, its first dive', () {
      expect(overlayDiveOf(onTwo()), 'first');
    });
  });

  group('resolveEnrichment', () {
    test('the item\'s own enrichment is used as it is', () async {
      var asked = 0;
      final result = await resolveEnrichment(
        own: stored,
        diveId: 'd1',
        stored: () async {
          asked++;
          return null;
        },
        enrich: () async => asked++,
      );
      expect(result, stored);
      expect(asked, 0);
    });

    test('a library row without one reads the stored enrichment', () async {
      final result = await resolveEnrichment(
        own: null,
        diveId: 'd1',
        stored: () async => stored,
        enrich: () async => fail('nothing to work out'),
      );
      expect(result, stored);
    });

    test(
      'none stored: works it out for the dive, as the viewer does',
      () async {
        var enriched = false;
        final result = await resolveEnrichment(
          own: null,
          diveId: 'd1',
          stored: () async => enriched ? stored : null,
          enrich: () async => enriched = true,
        );
        expect(enriched, isTrue);
        expect(result, stored);
      },
    );

    test('a dive is worked out once for all its items', () async {
      var runs = 0;
      final enriched = <String>{};
      for (var i = 0; i < 3; i++) {
        await resolveEnrichment(
          own: null,
          diveId: 'd1',
          stored: () async => null,
          enrich: () async => runs++,
          enrichedDives: enriched,
        );
      }
      expect(runs, 1);
    });

    test('an item on no dive has none, and nothing is worked out', () async {
      final result = await resolveEnrichment(
        own: null,
        diveId: null,
        stored: () async => null,
        enrich: () async => fail('no dive'),
      );
      expect(result, isNull);
    });
  });

  group('speciesWereLookedFor', () {
    test('animals found means it was analysed', () {
      expect(speciesWereLookedFor(found: 2, hasRun: false), isTrue);
    });

    test('a finished run with nothing found was analysed too', () {
      expect(speciesWereLookedFor(found: 0, hasRun: true), isTrue);
    });

    test('no run and nothing found was never analysed', () {
      expect(speciesWereLookedFor(found: 0, hasRun: false), isFalse);
    });
  });
}
