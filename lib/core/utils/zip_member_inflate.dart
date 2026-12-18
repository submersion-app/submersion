import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'package:submersion/core/platform/zlib/platform_zlib.dart';

/// A ZIP member would expand past what its reader allows.
///
/// A [FormatException], so a caller that treats any malformed archive alike
/// needs no case of its own; one that reports an oversized archive apart can
/// catch this type.
class OutputLimitExceeded extends FormatException {
  const OutputLimitExceeded(super.message);
}

/// The bytes of ZIP member [file], refusing to hold more than [maxBytes]
/// whatever size the archive declares for it.
///
/// Deflate members inflate through [PlatformZlib.inflateBounded], which
/// stops at the first chunk past the cap. archive's own `decompress` cannot
/// be bounded this way: on native platforms its zlib decoder keeps every
/// inflated chunk until the member ends before writing any of them out, so
/// a sink that counts what it is given sees the whole member at once
/// (issue #5759).
///
/// Only stored and deflated members of an unencrypted ZIP are read: anything
/// else throws [FormatException], as does a member whose deflate data is
/// corrupt. Throws [OutputLimitExceeded] carrying [message] at the cap.
Uint8List inflateZipMember(
  ArchiveFile file, {
  required int maxBytes,
  String message = 'ZIP member expands past its limit',
}) {
  final zip = file.rawContent;
  if (zip is! ZipFile) {
    throw const FormatException('not a member of a listed ZIP');
  }
  if (zip.flags & 0x1 != 0) {
    throw const FormatException('encrypted ZIP member');
  }
  final raw = zip.getStream(decompress: false);
  switch (zip.compressionMethod) {
    case CompressionType.none:
      if (raw.length > maxBytes) throw OutputLimitExceeded(message);
      return raw.toUint8List();
    case CompressionType.deflate:
      try {
        return PlatformZlib.inflateBounded(
          raw.toUint8List(),
          maxBytes: maxBytes,
          framing: ZlibFraming.raw,
        );
      } on ZlibBoundExceeded {
        throw OutputLimitExceeded(message);
      } on ZlibFormatException catch (e) {
        throw FormatException('corrupt ZIP member: ${e.message}');
      }
    case CompressionType.bzip2:
      throw FormatException(
        'unsupported ZIP compression: ${zip.compressionMethod.name}',
      );
  }
}
