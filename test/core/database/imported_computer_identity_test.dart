import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/imported_computer_identity.dart';

void main() {
  group('matchImportedComputer serial tier (#3106)', () {
    test('a hex file serial adopts the decimal BLE row', () {
      final match = matchImportedComputer(
        model: 'Perdix 2',
        serialNumber: 'A1B2C3D4',
        diverId: 'd1',
        candidates: const [
          ImportedComputerCandidate(
            id: 'ble',
            diverId: 'd1',
            manufacturer: 'Shearwater',
            model: 'Perdix 2',
            serialNumber: '2712847316',
          ),
        ],
      );
      expect(match?.id, 'ble');
    });

    test('the decimal equivalence does not apply outside Shearwater', () {
      final match = matchImportedComputer(
        model: 'D5',
        manufacturer: 'Suunto',
        serialNumber: '00BC614E',
        candidates: const [
          ImportedComputerCandidate(
            id: 'x',
            model: 'D5',
            serialNumber: '12345678',
          ),
        ],
      );
      expect(match, isNull);
    });
  });

  group('matchImportedComputer serial written into the model (#5943)', () {
    // DiveMate imports before #5943 stored "Model SERIAL" as the model with
    // no serial. A later import splits the two, and must land on that row
    // rather than register the device a second time.
    test('adopts a serial-less row whose model ends in this serial', () {
      final match = matchImportedComputer(
        model: 'Shearwater Perdix AI',
        serialNumber: '1A2B3C4D',
        diverId: 'd1',
        candidates: const [
          ImportedComputerCandidate(
            id: 'legacy',
            diverId: 'd1',
            model: 'Shearwater  Perdix AI 1a2b3c4d',
          ),
        ],
      );
      expect(match?.id, 'legacy');
    });

    test('adopts it when the row stores the brand on its own', () {
      final match = matchImportedComputer(
        model: 'Perdix AI',
        manufacturer: 'Shearwater',
        serialNumber: '1A2B3C4D',
        candidates: const [
          ImportedComputerCandidate(
            id: 'legacy',
            manufacturer: 'Shearwater',
            model: 'Perdix AI 1A2B3C4D',
          ),
        ],
      );
      expect(match?.id, 'legacy');
    });

    test('prefers a row that carries the serial itself', () {
      final match = matchImportedComputer(
        model: 'Shearwater Perdix AI',
        serialNumber: '1A2B3C4D',
        candidates: const [
          ImportedComputerCandidate(
            id: 'legacy',
            model: 'Shearwater Perdix AI 1A2B3C4D',
          ),
          ImportedComputerCandidate(
            id: 'serial',
            model: 'Shearwater Perdix AI',
            serialNumber: '1A2B3C4D',
          ),
        ],
      );
      expect(match?.id, 'serial');
    });

    test('leaves a row whose model ends in a number that is no serial', () {
      // Only DiveMate's split, six or more hex digits with a digit, ever
      // wrote a serial into a model, so a short trailing number is part of
      // the model and names another device.
      final match = matchImportedComputer(
        model: 'Suunto Zoop',
        serialNumber: '2020',
        candidates: const [
          ImportedComputerCandidate(id: 'zoop2020', model: 'Suunto Zoop 2020'),
        ],
      );
      expect(match, isNull);
    });

    test('recognises a trailing serial by its shape', () {
      expect(isTrailingComputerSerial('1A2B3C4D'), isTrue);
      expect(isTrailingComputerSerial('1234567890'), isTrue);
      expect(isTrailingComputerSerial('2020'), isFalse);
      expect(isTrailingComputerSerial('Perdix2'), isFalse);
      expect(isTrailingComputerSerial('ABCDEF'), isFalse);
    });

    test('leaves a serial-less row with another serial alone', () {
      final match = matchImportedComputer(
        model: 'Shearwater Perdix AI',
        serialNumber: '1A2B3C4D',
        candidates: const [
          ImportedComputerCandidate(
            id: 'other',
            model: 'Shearwater Perdix AI 99887766',
          ),
          ImportedComputerCandidate(id: 'bare', model: 'Shearwater Perdix AI'),
        ],
      );
      expect(match, isNull);
    });
  });
}
