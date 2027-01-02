import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/transmitters/domain/entities/transmitter.dart';

/// Which entry stands for a serial when the registry holds it twice: the
/// diver's own 076287 beside the 76287 a download registered (issue #3367).
void main() {
  Transmitter entry(
    String id, {
    String serial = '76287',
    bool configured = false,
    bool placed = false,
    double? volumeL,
    int updated = 0,
  }) => Transmitter(
    id: id,
    transmitterSerial: serial,
    label: id,
    isConfigured: configured,
    onConfiguration: placed,
    volumeL: volumeL,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026, 1, 1, updated),
  );

  final placeholder = entry('placeholder', updated: 9);
  final saved = entry('saved', serial: '076287', configured: true, updated: 3);
  final setUp = entry(
    'setUp',
    serial: '076287',
    configured: true,
    volumeL: 10,
    updated: 2,
  );
  final placed = entry('placed', placed: true, updated: 1);

  for (final (name, entries, expected) in [
    ('a saved entry over a placeholder', [placeholder, saved], 'saved'),
    ('one with a cylinder over a saved one', [saved, setUp], 'setUp'),
    ('one on a configuration over all', [placeholder, setUp, placed], 'placed'),
    (
      'the latest of two alike',
      [entry('new', updated: 2), entry('old', updated: 1)],
      'new',
    ),
    ('the higher id of two saved at once', [entry('a'), entry('b')], 'b'),
    ('another serial is not it', [entry('x', serial: '99001')], null),
  ]) {
    test(name, () {
      expect(Transmitter.forSerial(entries, '76287')?.id, expected);
      expect(Transmitter.forSerial(entries.reversed, '76287')?.id, expected);
    });
  }
}
