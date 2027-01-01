import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' show AppDatabase;
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/signatures/data/services/signature_storage_service.dart';
import 'package:submersion/features/signatures/domain/entities/signature.dart';

import '../../../../helpers/test_database.dart';

/// A diver's signature on their own dive (issue #6303): stored as its own
/// type, read with the others, and never taken for a buddy's or an
/// instructor's.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late SignatureStorageService service;
  final png = Uint8List.fromList(const [1, 2, 3, 4]);

  setUp(() async {
    db = await setUpTestDatabase();
    service = SignatureStorageService();
    await db.customStatement(
      'INSERT INTO dives (id, dive_date_time, created_at, updated_at) '
      "VALUES ('d1', 0, 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO buddies (id, name, created_at, updated_at) '
      "VALUES ('b1', 'Ana', 0, 0)",
    );
  });
  tearDown(tearDownTestDatabase);

  Future<Signature> signSelf({DateTime? at}) => service.saveSelfSignature(
    diveId: 'd1',
    imageBytes: png,
    signerName: 'Marco',
    signedAt: at,
  );

  Future<void> signOthers() async {
    await service.saveBuddySignature(
      diveId: 'd1',
      imageBytes: png,
      buddyId: 'b1',
      buddyName: 'Ana',
      role: 'buddy',
    );
    await service.saveSignature(
      diveId: 'd1',
      imageBytes: png,
      signerName: 'Ines',
    );
  }

  test('a self-signature is stored as one', () async {
    final signedAt = DateTime.fromMillisecondsSinceEpoch(86400000);
    final saved = await signSelf(at: signedAt);

    expect(saved.isSelfSignature, isTrue);
    expect(saved.isBuddySignature, isFalse);
    expect(saved.isInstructorSignature, isFalse);

    // The buddy file type is on purpose: a version that knows no self type
    // reads an unknown one as a photo.
    final row = (await db.select(db.media).get()).single;
    expect(row.fileType, 'buddy_signature');
    expect(row.sourceType, 'signature');
    expect(row.signatureType, 'self');
    expect(row.signerId, isNull);
    expect(row.signerName, 'Marco');
    expect(row.filePath, '');
    expect(row.imageData, png);
    expect(row.takenAt, signedAt.millisecondsSinceEpoch);
  });

  test('every read that lists all signatures includes it', () async {
    await signSelf();
    await signOthers();
    const all = {
      SignatureType.self,
      SignatureType.buddy,
      SignatureType.instructor,
    };

    final single = await service.getAllSignaturesForDive('d1');
    expect(single.map((s) => s.type).toSet(), all);
    final batched = await service.getSignaturesForDives(['d1']);
    expect(batched['d1']!.map((s) => s.type).toSet(), all);
  });

  test('the buddy and instructor reads leave it out', () async {
    await signSelf();

    expect(await service.getBuddySignaturesForDive('d1'), isEmpty);
    expect(await service.getSignatureForDive('d1'), isNull);
    expect(await service.hasSignature('d1'), isFalse);
  });

  test('getSelfSignaturesForDive returns the newest first', () async {
    await signOthers();
    final older = await signSelf(at: DateTime(2026, 5, 1));
    final newer = await signSelf(at: DateTime(2026, 5, 2));

    final signatures = await service.getSelfSignaturesForDive('d1');
    expect(signatures.map((s) => s.id), [newer.id, older.id]);
    expect(signatures.first.signerName, 'Marco');
  });

  test('it is not listed as a dive photo', () async {
    await signSelf();

    final media = await MediaRepository().getMediaForDive('d1');
    expect(media.where((m) => !m.isSignature), isEmpty);
  });
}
