import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/import_wizard/data/adapters/owner_media_attacher.dart';
import 'package:submersion/features/import_wizard/domain/models/import_cancellation_token.dart';

void main() {
  group('attachResolvedOwnerMedia (#5944)', () {
    final media = <Map<String, dynamic>>[
      {'filename': 'dive.jpg', '_diveIndex': 0},
      {'filename': 'reef.jpg', '_siteRef': 'site-key', 'caption': 'Map'},
      {'filename': 'fins.pdf', '_equipmentRef': 'gear-key'},
      {'filename': 'gone.jpg', '_siteRef': 'not-imported'},
    ];
    final resolved = {
      0: '/p/dive.jpg',
      1: '/p/reef.jpg',
      2: '/p/fins.pdf',
      3: '/p/gone.jpg',
    };

    test('links site and gear entries to their stored owners only', () async {
      final calls = <OwnerMediaAttachment>[];
      final count = await attachResolvedOwnerMedia(
        media: media,
        resolvedPathByIndex: resolved,
        siteIdByUddfId: const {'site-key': 'site-1'},
        equipmentIdByUddfId: const {'gear-key': 'gear-1'},
        attach: (a) async => calls.add(a),
      );
      expect(count, 2);
      expect(calls[0].file.path, '/p/reef.jpg');
      expect(calls[0].siteId, 'site-1');
      expect(calls[0].equipmentId, isNull);
      expect(calls[0].caption, 'Map');
      expect(calls[1].file.path, '/p/fins.pdf');
      expect(calls[1].equipmentId, 'gear-1');
      expect(calls[1].siteId, isNull);
    });

    test('leaves out a deselected entry', () async {
      final calls = <OwnerMediaAttachment>[];
      await attachResolvedOwnerMedia(
        media: media,
        resolvedPathByIndex: resolved,
        siteIdByUddfId: const {'site-key': 'site-1'},
        equipmentIdByUddfId: const {'gear-key': 'gear-1'},
        selectedIndices: const {2},
        attach: (a) async => calls.add(a),
      );
      expect(calls.map((c) => c.file.path), ['/p/fins.pdf']);
    });

    test('counts a failed link out and carries on', () async {
      final count = await attachResolvedOwnerMedia(
        media: media,
        resolvedPathByIndex: resolved,
        siteIdByUddfId: const {'site-key': 'site-1'},
        equipmentIdByUddfId: const {'gear-key': 'gear-1'},
        attach: (a) async {
          if (a.siteId != null) throw StateError('locked');
        },
      );
      expect(count, 1);
    });

    test('stops once cancelled', () async {
      final token = ImportCancellationToken()..cancel();
      final count = await attachResolvedOwnerMedia(
        media: media,
        resolvedPathByIndex: resolved,
        siteIdByUddfId: const {'site-key': 'site-1'},
        equipmentIdByUddfId: const {'gear-key': 'gear-1'},
        attach: (a) async {},
        cancelToken: token,
      );
      expect(count, 0);
    });
  });
}
