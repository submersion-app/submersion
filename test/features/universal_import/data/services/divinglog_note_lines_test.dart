import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_note_lines.dart';

/// Issue #6332: which generated note lines say nothing, and that nothing
/// else ever leaves the notes.
void main() {
  String clean(String notes, {bool suitLinked = false}) =>
      DivingLogNoteLines.clean(
        notes,
        suitLinked: suitLinked,
        recorded: (nitrox: true, helium: true),
      );
  bool plain(String gas, {bool nitrox = true, bool helium = true}) =>
      DivingLogNoteLines.isPlainGasName(
        gas,
        recorded: (nitrox: nitrox, helium: helium),
      );

  const altitude = 'Altitude / surface pressure: 0m ... 850m';
  const gas = 'Gas / computer settings: Air';
  const suit = 'Suit: 5 mm';

  group('isPlainGasName', () {
    for (final name in ['Air', 'nitrox', ' Luft ', 'EANx', 'Trimix']) {
      test('"$name" is one', () {
        expect(plain(name), isTrue);
      });
    }
    for (final name in ['Nitrox 32', 'EAN32', 'Tx 18/45', 'GF 30/70', '']) {
      test('"$name" is not', () {
        expect(plain(name), isFalse);
      });
    }

    test('a gas other than air only counts when a cylinder has that gas', () {
      expect(plain('Nitrox', nitrox: false), isFalse);
      expect(plain('Nitrox', helium: false), isTrue);
      expect(plain('Trimix', helium: false), isFalse);
      expect(plain('Heliox', helium: false), isFalse);
      expect(plain('Trimix', nitrox: false), isTrue);
      expect(plain('Luft', nitrox: false, helium: false), isTrue);
    });
  });

  group('isLowestAltitudeRange', () {
    for (final range in ['0m ... 850m', '0 - 300 m', '0ft ... 2700ft']) {
      test('"$range" is it', () {
        expect(DivingLogNoteLines.isLowestAltitudeRange(range), isTrue);
      });
    }
    for (final range in [
      '850m ... 1700m',
      '0m',
      '10m ... 850m',
      '1700 m',
      '0 - 3000 m',
      '0m ... 1000.5m',
      '0ft ... 3300,5ft',
      '0 - 0 m',
    ]) {
      test('"$range" is not', () {
        expect(DivingLogNoteLines.isLowestAltitudeRange(range), isFalse);
      });
    }
  });

  group('withSuitLine', () {
    for (final (name, notes, expected) in [
      ('no notes', '', suit),
      ('a comment', 'Nice.\n\nWarm.', 'Nice.\n\nWarm.\n\n$suit'),
      ('generated lines only', gas, '$suit\n\n$gas'),
      ('both', 'Nice.\n\n$altitude\n$gas', 'Nice.\n\n$suit\n\n$altitude\n$gas'),
    ]) {
      test('puts it where the import does: $name', () {
        final written = DivingLogNoteLines.withSuitLine(notes, suit);
        expect(written, expected);
      });
    }
  });

  group('clean', () {
    test('leaves the diver\'s comment alone and drops the block after it', () {
      expect(clean('Great reef.\n\n$altitude\n$gas'), 'Great reef.');
    });

    test('keeps the other generated lines of the block', () {
      expect(
        clean('Great reef.\n\nCurrent: odd\n$altitude\n$gas\nSystem: X'),
        'Great reef.\n\nCurrent: odd\nSystem: X',
      );
    });

    test('notes of needless lines only end up empty', () {
      expect(clean('$altitude\n$gas'), '');
      expect(clean('$suit\n\n$altitude\n$gas', suitLinked: true), '');
    });

    test('takes lines only from the block that ends the notes', () {
      // The import writes one block, after everything else. The same line
      // further up may be the diver's own.
      expect(
        clean('Before\n\n$gas\n\nAfter\n\n$altitude'),
        'Before\n\n$gas\n\nAfter',
      );
      for (final notes in [
        'Before\n\n$gas\n\nAfter',
        'My settings:\n$gas',
        'Copied:\n\n```\n$gas\n```',
        'Copied:\n\n```\n\n$gas\n\n```',
      ]) {
        expect(clean(notes), notes);
      }
    });

    test('keeps all when a paragraph before the block looks like one', () {
      // Taking the block would leave the diver's paragraph in its place, for
      // a second run to take.
      for (final notes in [
        'Nice.\n\n$gas\n\n$altitude',
        'Nice.\n\n$gas\n\n$suit\n\n$altitude',
      ]) {
        expect(clean(notes, suitLinked: true), notes);
      }
    });

    test('keeps a higher range and a gas name with a mix', () {
      const notes =
          'Altitude / surface pressure: 850m ... 1700m\n'
          'Gas / computer settings: Nitrox 32';
      expect(clean(notes), notes);
    });

    test('keeps the suit line when no suit is linked', () {
      expect(clean('Fine.\n\n$suit\n\n$gas'), 'Fine.\n\n$suit');
      expect(clean('Fine.\n\n$suit\n\n$gas', suitLinked: true), 'Fine.');
    });

    test('keeps a suit line without a needless line after it', () {
      // New imports write no needless line, so only one of those shows that
      // an earlier import wrote the suit line too.
      for (final notes in [
        'Suit: leaks at the left wrist',
        'Nice.\n\nSuit: too warm\n\nVisibility: poor',
        'Nice.\n\nSuit: too warm\n\nGas / computer settings: Nitrox 32',
      ]) {
        expect(clean(notes, suitLinked: true), notes);
      }
    });

    test('a second run never takes the diver\'s suit paragraph', () {
      final once = clean(
        'Suit: too warm\n\nCurrent: strong\n\n$suit\n\n$gas',
        suitLinked: true,
      );
      expect(once, 'Suit: too warm\n\nCurrent: strong');
      expect(clean(once, suitLinked: true), once);
    });

    test('keeps a suit line written inside the diver\'s own text', () {
      const notes = 'Suit: too warm\nCamera: fine';
      expect(clean(notes, suitLinked: true), notes);
    });

    test('never takes a second suit paragraph, also when run again', () {
      final once = clean(
        'Suit: new one!\n\nNice.\n\n$suit\n\n$gas',
        suitLinked: true,
      );
      expect(once, 'Suit: new one!\n\nNice.');
      expect(clean(once, suitLinked: true), once);
      // Which of the two the import wrote cannot be told.
      const both = 'Suit: too warm\n\n$suit';
      expect(clean(both, suitLinked: true), both);
    });

    test('keeps a suit paragraph with the diver\'s text after it', () {
      const notes = '$suit\n\nAdded later.';
      expect(clean(notes, suitLinked: true), notes);
    });

    test('of two suit paragraphs only the last can be the import\'s', () {
      expect(
        clean('Suit: new one!\n\nNice.\n\n$suit\n\n$gas', suitLinked: true),
        'Suit: new one!\n\nNice.',
      );
    });

    test('keeps text that only mentions the wording', () {
      const notes =
          'My Gas / computer settings: Air\n'
          'Gas / computer settings: Air, then oxygen\n'
          'gas / computer settings: Air';
      expect(clean(notes), notes);
    });

    test('reads Windows line ends', () {
      expect(
        clean('Great reef.\r\n\r\n$altitude\r\n$gas').trimRight(),
        'Great reef.',
      );
    });

    test('returns notes without such lines unchanged, blank lines and '
        'all', () {
      const notes = '\n\nOne\n\n\n\nTwo  \n';
      expect(clean(notes, suitLinked: true), notes);
    });

    test('running it twice changes nothing more', () {
      final once = clean('A\n\n$suit\n\n$altitude\n$gas', suitLinked: true);
      expect(once, 'A');
      expect(clean(once, suitLinked: true), once);
    });
  });
}
