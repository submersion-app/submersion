import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/signatures/data/services/signature_storage_service.dart';
import 'package:submersion/features/signatures/presentation/providers/signature_providers.dart';

import '../../../../helpers/test_database.dart';

/// The three reads behind a dive's Signatures card follow the database: a
/// signature a sync brings or takes away reaches them with no one telling
/// them (issue #6303).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const diveId = 'd1';
  final png = Uint8List.fromList(const [1, 2, 3, 4]);
  late SignatureStorageService service;
  late ProviderContainer container;

  setUp(() async {
    final db = await setUpTestDatabase();
    service = SignatureStorageService();
    container = ProviderContainer();
    await db.customStatement(
      'INSERT INTO dives (id, dive_date_time, created_at, updated_at) '
      "VALUES ('$diveId', 0, 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO buddies (id, name, created_at, updated_at) '
      "VALUES ('b1', 'Ana', 0, 0)",
    );
  });
  tearDown(() async {
    container.dispose();
    await tearDownTestDatabase();
  });

  Future<void> signAll() async {
    await service.saveSelfSignature(
      diveId: diveId,
      imageBytes: png,
      signerName: 'Marco',
    );
    await service.saveBuddySignature(
      diveId: diveId,
      imageBytes: png,
      buddyId: 'b1',
      buddyName: 'Ana',
      role: 'buddy',
    );
    await service.saveSignature(
      diveId: diveId,
      imageBytes: png,
      signerName: 'Ines',
    );
  }

  /// The signers the three providers have, once each has answered.
  Future<List<String>> signers() async => [
    for (final s in await container.read(
      selfSignaturesForDiveProvider(diveId).future,
    ))
      s.signerName,
    for (final s in await container.read(
      buddySignaturesForDiveProvider(diveId).future,
    ))
      s.signerName,
    ?(await container.read(
      signatureForDiveProvider(diveId).future,
    ))?.signerName,
  ];

  /// Watches the three as an open dive page does; the result stops it.
  void Function() watchAll() {
    final subscriptions = [
      container.listen(selfSignaturesForDiveProvider(diveId), (_, _) {}),
      container.listen(buddySignaturesForDiveProvider(diveId), (_, _) {}),
      container.listen(signatureForDiveProvider(diveId), (_, _) {}),
    ];
    return () {
      for (final subscription in subscriptions) {
        subscription.close();
      }
    };
  }

  /// Waits until the providers have [expected]: they read again a moment
  /// after the last write, so that a sync's many writes cost one read.
  Future<void> expectSigners(List<String> expected) async {
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    var seen = await signers();
    while (seen.toString() != expected.toString() &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      seen = await signers();
    }
    expect(seen, expected);
  }

  test('on an open dive, as they come and as they go', () async {
    watchAll();
    expect(await signers(), isEmpty);

    await signAll();
    await expectSigners(['Marco', 'Ana', 'Ines']);

    for (final signature in await service.getAllSignaturesForDive(diveId)) {
      await service.deleteSignature(signature.id);
    }
    await expectSigners([]);
  });

  test('on a dive closed meanwhile, once it is opened again', () async {
    final close = watchAll();
    expect(await signers(), isEmpty);
    close();

    await signAll();
    await Future<void>.delayed(const Duration(milliseconds: 500));

    watchAll();
    await expectSigners(['Marco', 'Ana', 'Ines']);
  });
}
