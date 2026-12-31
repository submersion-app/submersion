import 'dart:typed_data';

import 'package:submersion/features/universal_import/data/services/dive_computer_descriptor_index.dart';

/// A dive computer's raw log that the importing device could not decode,
/// having no libdivecomputer (a browser, issue #4165).
///
/// Parsers put it on the dive's map under [mapKey]. The importer keeps it in
/// the source columns a dive computer download fills, so Re-parse dives can
/// decode it on a device that has the decoder.
class UndecodedDiveLog {
  const UndecodedDiveLog({required this.computer, required this.bytes});

  /// Payload map key that carries a dive's log.
  static const mapKey = 'undecodedLog';

  /// The computer that wrote [bytes], named as libdivecomputer names it.
  final DiveComputerModel computer;

  /// The log in the form libdivecomputer reads, already unpacked from
  /// whatever the source app stored it in.
  final Uint8List bytes;

  /// The log a dive's map holds under [mapKey], or null.
  static UndecodedDiveLog? from(Object? value) =>
      value is UndecodedDiveLog ? value : null;
}
