import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/universal_import/data/services/dive_computer_descriptor_index.dart';
import 'package:submersion/features/universal_import/data/services/dive_computer_models.generated.dart';
import 'package:submersion/features/universal_import/data/services/shearwater_filename_parser.dart';

import '../../../../../tool/generate_dive_computer_models.dart';

/// The app's own copy of libdivecomputer's computer list, for a device that
/// cannot ask libdivecomputer (issue #4165).
void main() {
  // A Windows checkout can hold either file with CRLF line endings.
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  test('the committed list matches libdivecomputer', () {
    expect(
      read(kDiveComputerModelsPath),
      renderDiveComputerModels(readDiveComputerModels(read(kDescriptorPath))),
      reason: 'Run dart run tool/generate_dive_computer_models.dart',
    );
  });

  test('no entry of the table is missed', () {
    // Counted another way than the reader does, by the opening brace alone,
    // so an entry written in a new shape fails here rather than vanishing.
    final source = read(kDescriptorPath);
    final start = source.indexOf('g_descriptors[] = {');
    final table = source.substring(start, source.indexOf('\n};', start));
    final entries = table
        .split('\n')
        .skip(1)
        .where((line) => line.trimLeft().startsWith('{'));

    expect(entries, isNotEmpty);
    expect(kDiveComputerModels, hasLength(entries.length));
  });

  test('the reader refuses an entry it cannot read', () {
    const source = '''
static const dc_descriptor_t g_descriptors[] = {
	{"Shearwater", "Teric", DC_FAMILY_SHEARWATER_PETREL, TERIC, 0, NULL},
};
''';
    expect(() => readDiveComputerModels(source), throwsFormatException);
  });

  test('a computer is found by the name another app stored', () {
    expect(DiveComputerDescriptorIndex.bundled.resolve('Shearwater Teric'), [
      const DiveComputerModel(
        vendor: 'Shearwater',
        product: 'Teric',
        model: 8,
      ),
    ]);
  });

  test('a name libdivecomputer does not know finds nothing', () {
    expect(DiveComputerDescriptorIndex.bundled.resolve('No Computer'), isEmpty);
  });

  // The native lookup compares names letter by letter.
  for (final model in ShearwaterFilenameParser.knownModels) {
    test('the $model is spelled as libdivecomputer spells it', () {
      final (vendor, product) = ShearwaterFilenameParser.vendorProduct(model)!;
      expect(
        kDiveComputerModels.where((m) => m.$1 == vendor && m.$2 == product),
        isNotEmpty,
        reason: '$vendor $product is not a libdivecomputer name',
      );
    });
  }
}
