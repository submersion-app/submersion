import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'package:submersion/features/lake_map/domain/entities/lake_outline.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

/// Up to this size an outlines file is read where it is asked for: that takes
/// a few milliseconds, less than a background isolate is worth.
const int kLakeOutlinesInlineMaxBytes = 256 * 1024;

/// The lake outlines in [bytes], the file the manifest names as [asset]; null
/// when they do not match its size and checksum.
///
/// A larger file is checked and parsed on a background isolate: the pack's
/// has 13.7 MB (December 2026), a quarter of a second on a fast desktop, in
/// which the app would draw no frame.
///
/// Throws [LakeOutlineException] or [FormatException] for a file that matches
/// but is no outlines file.
Future<List<LakeOutline>?> readLakeOutlines(
  List<int> bytes,
  LakePackAsset asset,
) async {
  if (bytes.length != asset.size) return null;
  final file = (bytes: bytes, checksum: asset.sha256);
  return bytes.length <= kLakeOutlinesInlineMaxBytes
      ? _read(file)
      : compute(_read, file);
}

List<LakeOutline>? _read(({List<int> bytes, String checksum}) file) =>
    sha256.convert(file.bytes).toString() == file.checksum
    ? LakeOutline.parseCollection(utf8.decode(file.bytes))
    : null;
