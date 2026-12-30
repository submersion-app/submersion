import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/features/problem_report/data/debug_log/log_sealer.dart';
import 'package:submersion/features/problem_report/data/debug_log/maintainer_log_keys.dart';

import '../../support/open_sealed_log.dart';

void main() {
  const reportId = '1a2b3c4d-5e6f-4a7b-8c9d-0e1f2a3b4c5d';
  const text = 'Könnte [site 1] nicht lesen, 水\n';

  // Sealed by the relay's own code, whose tests open it too.
  test('the test opener reads the format the maintainers read', () async {
    final fixture =
        jsonDecode(
              File(
                p.join(
                  'test',
                  'fixtures',
                  'problem_report',
                  'sealed_log_v1.json',
                ),
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    final key = fixture['key'] as Map<String, dynamic>;
    final private = base64Decode(key['privateKey'] as String);
    expect(
      await openSealedLog(
        base64Decode(fixture['sealed'] as String),
        reportId: fixture['reportId'] as String,
        key: (
          public: key['publicKey'] as String,
          // The raw key ends the PKCS #8 form.
          private: private.sublist(private.length - 32),
        ),
      ),
      fixture['text'],
    );
  });

  test('every maintainer can open the log, and nobody else', () async {
    final ann = await newTestLogKey();
    final bob = await newTestLogKey();
    final sealed = await sealLog(
      text: text,
      reportId: reportId,
      publicKeys: [ann.public, bob.public],
    );
    for (final key in [ann, bob]) {
      expect(await openSealedLog(sealed, reportId: reportId, key: key), text);
    }
    await expectLater(
      openSealedLog(sealed, reportId: reportId, key: await newTestLogKey()),
      throwsStateError,
    );
    expect(utf8.decode(sealed, allowMalformed: true), isNot(contains('site')));
  });

  test('a log cannot be passed off as that of another report', () async {
    final key = await newTestLogKey();
    final sealed = await sealLog(
      text: text,
      reportId: reportId,
      publicKeys: [key.public],
    );
    await expectLater(
      openSealedLog(sealed, reportId: 'other', key: key),
      throwsA(anything),
    );
  });

  test('no two sealed logs are the same', () async {
    final key = await newTestLogKey();
    Future<String> seal() async => base64Encode(
      await sealLog(text: text, reportId: reportId, publicKeys: [key.public]),
    );
    expect(await seal(), isNot(await seal()));
  });

  test('a large log is sealed off the UI thread', () async {
    final key = await newTestLogKey();
    final large = text * 20000;
    final sealed = await sealLog(
      text: large,
      reportId: reportId,
      publicKeys: [key.public],
    );
    expect(await openSealedLog(sealed, reportId: reportId, key: key), large);
  });

  test('the keys in the app are X25519 public keys', () {
    for (final key in maintainerLogKeys) {
      expect(base64Decode(key), hasLength(32));
    }
  });
}
