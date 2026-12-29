import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_batch_service.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_empty_parse.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/services/dive_computer_descriptor_index.dart';
import 'package:submersion/features/universal_import/data/services/raw_profile_sanity_check.dart';

/// Thrown when a log kept from a file import decodes to a profile that cannot
/// be the dive the file described, before anything is written.
class MismatchedLogException implements Exception {
  const MismatchedLogException();

  @override
  String toString() =>
      'The decoded log does not fit the depth and time recorded for this '
      'dive; the dive was left unchanged';
}

/// Decodes [source]'s raw log as the [vendor]'s [product], with the model
/// number that read it.
///
/// A download names its own computer, so its [model] is taken at its word. A
/// log kept from a MacDive logbook (issue #4165) was named from a display
/// name: libdivecomputer lists some names twice, for computers that lay out
/// their logs differently, and reads the wrong layout without complaint. Every
/// computer of the name is tried, the one on record first, and a result
/// counts only when it fits what MacDive recorded, as in an import on a
/// device that decodes the log at once.
///
/// Throws an [EmptyParseException] for a parse that holds no dive, and
/// otherwise what the first computer tried threw.
Future<({pigeon.ParsedDive dive, int model})> decodeSourceLog(
  DiveDataSourcesData source, {
  required String vendor,
  required String product,
  required int model,
  required RawDiveParseFn parseFn,
}) async {
  if (source.sourceFileFormat != ImportFormat.macdiveSqlite.name) {
    final dive = await parseFn(vendor, product, model, source.rawData!);
    if (isEmptyParse(dive)) throw const EmptyParseException();
    return (dive: dive, model: model);
  }

  final models = {
    model,
    for (final twin in DiveComputerDescriptorIndex.bundled.resolve(
      '$vendor $product',
    ))
      twin.model,
  };
  (Object, StackTrace)? firstFailure;
  for (final candidate in models) {
    try {
      final dive = await parseFn(vendor, product, candidate, source.rawData!);
      if (isEmptyParse(dive)) throw const EmptyParseException();
      if (!RawProfileSanityCheck.accepts(
        dive,
        recordedMaxDepthMeters: source.maxDepth,
        recordedDuration: switch (source.duration) {
          final seconds? => Duration(seconds: seconds),
          null => null,
        },
      )) {
        throw const MismatchedLogException();
      }
      return (dive: dive, model: candidate);
    } catch (e, stackTrace) {
      firstFailure ??= (e, stackTrace);
    }
  }
  final (error, stackTrace) = firstFailure!;
  Error.throwWithStackTrace(error, stackTrace);
}
