import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:submersion/core/platform/zlib/platform_zlib.dart';

/// A key pair in raw base64, made for one test.
typedef TestLogKey = ({String public, List<int> private});

Future<TestLogKey> newTestLogKey() async {
  final pair = await const DartX25519().newKeyPair();
  return (
    public: base64Encode((await pair.extractPublicKey()).bytes),
    private: await pair.extractPrivateKeyBytes(),
  );
}

/// Opens a log the way the maintainers' script does. Throws when [reportId] or
/// [key] is not the one it was sealed for.
Future<String> openSealedLog(
  Uint8List sealed, {
  required String reportId,
  required TestLogKey key,
}) async {
  var at = 0;
  List<int> take(int length) => sealed.sublist(at, at += length);
  final aes = DartAesGcm.with256bits();
  Future<List<int>> decrypt(List<int> box, SecretKey secret) => aes.decrypt(
    SecretBox.fromConcatenation(box, nonceLength: 12, macLength: 16),
    secretKey: secret,
    aad: utf8.encode(reportId),
  );

  if (utf8.decode(take(4)) != 'SLG1') throw const FormatException('magic');
  final oneTime = take(32);
  final recipient = base64Decode(key.public);
  final id = (await const DartSha256().hash(recipient)).bytes.sublist(0, 8);
  final entries = [for (var i = take(1).single; i > 0; i--) take(68)];
  final entry = entries.singleWhere(
    (entry) => base64Encode(entry.sublist(0, 8)) == base64Encode(id),
  );
  const x25519 = DartX25519();
  final wrapping =
      await const DartHkdf(
        hmac: DartHmac(DartSha256()),
        outputLength: 32,
      ).deriveKey(
        secretKey: await x25519.sharedSecretKey(
          keyPair: await x25519.newKeyPairFromSeed(key.private),
          remotePublicKey: SimplePublicKey(oneTime, type: KeyPairType.x25519),
        ),
        nonce: [...oneTime, ...recipient],
        info: utf8.encode('submersion-report-log-v1'),
      );
  final contentKey = SecretKey(await decrypt(entry.sublist(8), wrapping));
  final packed = await decrypt(sealed.sublist(at), contentKey);
  return utf8.decode(PlatformZlib.gunzip(Uint8List.fromList(packed)));
}
