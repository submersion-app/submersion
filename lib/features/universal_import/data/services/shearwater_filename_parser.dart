import 'package:flutter/foundation.dart' show visibleForTesting;

/// Parsed result from a Shearwater Cloud log_data filename.
class ShearwaterFilenameInfo {
  final String? model;
  final String? serial;
  final int? diveNumber;

  const ShearwaterFilenameInfo({this.model, this.serial, this.diveNumber});
}

/// Parses Shearwater Cloud log_data filenames to extract model, serial, and dive number.
///
/// Filename format: "ModelName[HexSerial]#DiveNum YYYY-M-D H-M-S.swlogzp"
class ShearwaterFilenameParser {
  static final _pattern = RegExp(r'^(.+?)\[([A-Fa-f0-9]+)\]#(\d+)\s');

  /// Shearwater Cloud's name to libdivecomputer's vendor and product, which
  /// its lookup compares letter by letter.
  static const _knownModels = {
    'Teric': ('Shearwater', 'Teric'),
    'Perdix': ('Shearwater', 'Perdix'),
    'Perdix 2': ('Shearwater', 'Perdix 2'),
    'Perdix 3': ('Shearwater', 'Perdix 3'),
    'Perdix AI': ('Shearwater', 'Perdix AI'),
    'Peregrine': ('Shearwater', 'Peregrine'),
    'Petrel': ('Shearwater', 'Petrel'),
    'Petrel 2': ('Shearwater', 'Petrel 2'),
    'Petrel 3': ('Shearwater', 'Petrel 3'),
    'Tern': ('Shearwater', 'Tern'),
    'NERD': ('Shearwater', 'Nerd'),
    'NERD 2': ('Shearwater', 'Nerd 2'),
  };

  /// The computer names [vendorProduct] recognises, as Shearwater Cloud
  /// writes them.
  @visibleForTesting
  static Iterable<String> get knownModels => _knownModels.keys;

  static ShearwaterFilenameInfo parse(String filename) {
    final match = _pattern.firstMatch(filename);
    if (match == null) {
      return const ShearwaterFilenameInfo();
    }
    return ShearwaterFilenameInfo(
      model: match.group(1),
      serial: match.group(2),
      diveNumber: int.tryParse(match.group(3) ?? ''),
    );
  }

  static (String, String)? vendorProduct(String model) {
    return _knownModels[model];
  }
}
