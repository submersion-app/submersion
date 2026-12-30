import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

import 'package:submersion/core/platform/zlib/platform_zlib.dart';
import 'package:submersion/core/utils/off_isolate.dart';

const _magic = 'SLG1';
const _info = 'submersion-report-log-v1';

/// Seals [text] so that only the holders of [publicKeys] can read it, which
/// the relay is not. Version 1 is described in the relay's
/// `scripts/sealed_log.ts`, which opens it:
///
///     "SLG1" | one-time public key (32) | recipients (1)
///     | for each: key ID (8) | nonce (12) | sealed content key (48)
///     | nonce (12) | AES-256-GCM of the gzipped text, with its tag
///
/// [reportId] is authenticated throughout, so that nobody can pass the log off
/// as another report's.
Future<Uint8List> sealLog({
  required String text,
  required String reportId,
  required List<String> publicKeys,
}) =>
    runOffIsolate(() => _seal(text, reportId, publicKeys), bytes: text.length);

Future<Uint8List> _seal(
  String text,
  String reportId,
  List<String> publicKeys,
) async {
  const x25519 = DartX25519();
  const sha256 = DartSha256();
  final aes = DartAesGcm.with256bits();
  final report = utf8.encode(reportId);

  Future<List<int>> encrypt(List<int> data, SecretKey key) async {
    final box = await aes.encrypt(data, secretKey: key, aad: report);
    return [...box.nonce, ...box.cipherText, ...box.mac.bytes];
  }

  final oneTime = await x25519.newKeyPair();
  final oneTimePublic = (await oneTime.extractPublicKey()).bytes;
  final contentKey = await aes.newSecretKey();
  final out = BytesBuilder(copy: false)
    ..add(utf8.encode(_magic))
    ..add(oneTimePublic)
    ..addByte(publicKeys.length);
  for (final encoded in publicKeys) {
    final recipient = base64Decode(encoded);
    final wrappingKey =
        await const DartHkdf(
          hmac: DartHmac(sha256),
          outputLength: 32,
        ).deriveKey(
          secretKey: await x25519.sharedSecretKey(
            keyPair: oneTime,
            remotePublicKey: SimplePublicKey(
              recipient,
              type: KeyPairType.x25519,
            ),
          ),
          nonce: [...oneTimePublic, ...recipient],
          info: utf8.encode(_info),
        );
    out
      ..add((await sha256.hash(recipient)).bytes.sublist(0, 8))
      ..add(await encrypt(await contentKey.extractBytes(), wrappingKey));
  }
  out.add(await encrypt(PlatformZlib.gzip(utf8.encode(text)), contentKey));
  return out.takeBytes();
}
