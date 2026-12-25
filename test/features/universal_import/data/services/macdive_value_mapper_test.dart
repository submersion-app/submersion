import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';

import 'package:submersion/features/universal_import/data/services/macdive_value_mapper.dart';

void main() {
  group('MacDiveValueMapper.waterType', () {
    test('maps saltwater strings', () {
      expect(MacDiveValueMapper.waterType('saltwater'), isNotNull);
      expect(MacDiveValueMapper.waterType('Salt'), isNotNull);
      expect(MacDiveValueMapper.waterType('sea'), isNotNull);
      expect(MacDiveValueMapper.waterType('Ocean'), isNotNull);
    });

    test('maps freshwater strings', () {
      expect(MacDiveValueMapper.waterType('freshwater'), isNotNull);
      expect(MacDiveValueMapper.waterType('Fresh'), isNotNull);
      expect(MacDiveValueMapper.waterType('lake'), isNotNull);
      expect(MacDiveValueMapper.waterType('river'), isNotNull);
    });

    test('maps brackish strings', () {
      expect(MacDiveValueMapper.waterType('brackish'), isNotNull);
      expect(MacDiveValueMapper.waterType('Brackish'), isNotNull);
    });

    test('returns null for unknown or empty', () {
      expect(MacDiveValueMapper.waterType('swamp'), isNull);
      expect(MacDiveValueMapper.waterType(null), isNull);
      expect(MacDiveValueMapper.waterType(''), isNull);
      expect(MacDiveValueMapper.waterType('   '), isNull);
    });
  });

  group('MacDiveValueMapper.entryType', () {
    test('maps boat and related entries', () {
      expect(MacDiveValueMapper.entryType('boat'), isNotNull);
      expect(MacDiveValueMapper.entryType('Boat'), isNotNull);
      expect(MacDiveValueMapper.entryType('liveaboard'), isNotNull);
    });

    test('maps shore and related entries', () {
      expect(MacDiveValueMapper.entryType('shore'), isNotNull);
      expect(MacDiveValueMapper.entryType('beach'), isNotNull);
      expect(MacDiveValueMapper.entryType('Shore'), isNotNull);
    });

    test('maps back roll entries', () {
      expect(MacDiveValueMapper.entryType('back roll'), isNotNull);
      expect(MacDiveValueMapper.entryType('backroll'), isNotNull);
      expect(MacDiveValueMapper.entryType('Back Roll'), isNotNull);
    });

    test('maps front and forward roll entries to the front roll', () {
      for (final raw in [
        'front roll',
        'frontroll',
        'Front Roll',
        'forward roll',
        'Forward Roll',
      ]) {
        expect(
          MacDiveValueMapper.entryType(raw),
          EntryMethod.frontRoll,
          reason: raw,
        );
      }
    });

    test('maps giant stride entries', () {
      expect(MacDiveValueMapper.entryType('giant stride'), isNotNull);
      expect(MacDiveValueMapper.entryType('giantstride'), isNotNull);
      expect(MacDiveValueMapper.entryType('Giant Stride'), isNotNull);
    });

    test('returns null for unknown or empty', () {
      expect(MacDiveValueMapper.entryType(null), isNull);
      expect(MacDiveValueMapper.entryType(''), isNull);
      expect(MacDiveValueMapper.entryType('   '), isNull);
      expect(MacDiveValueMapper.entryType('cave'), isNull);
    });
  });

  group('MacDiveValueMapper.rating', () {
    test('rounds fractional ratings', () {
      expect(MacDiveValueMapper.rating(3.2), 3);
      expect(MacDiveValueMapper.rating(4.7), 5);
      expect(MacDiveValueMapper.rating(2.5), 3);
    });

    test('clamps out-of-range', () {
      expect(MacDiveValueMapper.rating(-1.0), 0);
      expect(MacDiveValueMapper.rating(7.5), 5);
      expect(MacDiveValueMapper.rating(0.0), 0);
      expect(MacDiveValueMapper.rating(5.0), 5);
    });

    test('null passes through', () {
      expect(MacDiveValueMapper.rating(null), isNull);
    });
  });

  group('MacDiveValueMapper.normalizeDiveType', () {
    test('trims whitespace', () {
      expect(
        MacDiveValueMapper.normalizeDiveType('  Recreational  '),
        'Recreational',
      );
      expect(MacDiveValueMapper.normalizeDiveType('\tNight\n'), 'Night');
    });

    test('passes through arbitrary strings', () {
      expect(MacDiveValueMapper.normalizeDiveType('Night'), 'Night');
      expect(MacDiveValueMapper.normalizeDiveType('Cave'), 'Cave');
      expect(
        MacDiveValueMapper.normalizeDiveType('custom-dive-type'),
        'custom-dive-type',
      );
    });
  });

  group('MacDiveValueMapper.equipmentType', () {
    // MacDive's type field is free text, so real libraries carry values that
    // match no enum name. Before this mapping nearly everything imported as
    // `other` (#912).
    const cases = <String, EquipmentType>{
      'Regulator': EquipmentType.regulator,
      'Reg - Longhose': EquipmentType.regulator,
      'Long hose': EquipmentType.hose,
      'LP inflator hose': EquipmentType.hose,
      'reg': EquipmentType.regulator,
      'Octopus': EquipmentType.regulator,
      'Second Stage': EquipmentType.secondStage,
      'First stage': EquipmentType.firstStage,
      'BCD': EquipmentType.bcd,
      'BCD - Wing': EquipmentType.bcd,
      'bc': EquipmentType.bcd,
      'Wing': EquipmentType.wing,
      'Harness': EquipmentType.harness,
      'Backplate and harness': EquipmentType.backplate,
      'Camera housing': EquipmentType.housing,
      // An arm is part of the rig in its own right (#1997), whatever it
      // carries.
      'Strobe arm': EquipmentType.armClamp,
      'Computer': EquipmentType.computer,
      'Dive Watch': EquipmentType.computer,
      'Transmitter': EquipmentType.transmitter,
      'Wetsuit': EquipmentType.wetsuit,
      'wet suit 5mm': EquipmentType.wetsuit,
      'Drysuit': EquipmentType.drysuit,
      'Dry Suit': EquipmentType.drysuit,
      'Rebreather': EquipmentType.rebreather,
      'CCR unit': EquipmentType.rebreather,
      'SCR': EquipmentType.rebreather,
      'JJ-CCR': EquipmentType.rebreather,
      'mCCR': EquipmentType.rebreather,
      'eCCR': EquipmentType.rebreather,
      'pSCR': EquipmentType.rebreather,
      'JJCCR': EquipmentType.rebreather,
      'Scrubber canister': EquipmentType.rebreather,
      // "scr" sits inside "prescription", which once made every prescription
      // mask a rebreather.
      'Prescription mask': EquipmentType.mask,
      'Tank': EquipmentType.tank,
      'Cylinder': EquipmentType.tank,
      'Weights': EquipmentType.weights,
      'Ballast': EquipmentType.weights,
      'Fins': EquipmentType.fins,
      'Mask': EquipmentType.mask,
      'Hood': EquipmentType.hood,
      'Gloves': EquipmentType.gloves,
      'Boots': EquipmentType.boots,
      'Light': EquipmentType.light,
      'Torch': EquipmentType.light,
      'Camera': EquipmentType.camera,
      'Strobe': EquipmentType.strobe,
      'SMB': EquipmentType.smb,
      'DSMB': EquipmentType.smb,
      'Reel': EquipmentType.reel,
      'Spool': EquipmentType.reel,
      'Knife': EquipmentType.knife,
      'Shears': EquipmentType.knife,
      'DPV': EquipmentType.dpv,
      'Scooter': EquipmentType.dpv,
      'Suex XJoy Scooter': EquipmentType.dpv,
      'Diver Propulsion Vehicle': EquipmentType.dpv,
      'Undersuit': EquipmentType.undersuit,
      'Santi BZ400 undergarment': EquipmentType.undersuit,
      'Base layer': EquipmentType.baselayer,
      'Baselayer': EquipmentType.baselayer,
      'Thermal top': EquipmentType.baselayer,
      'Thermal underwear': EquipmentType.baselayer,
      'Thermals': EquipmentType.baselayer,
      'Wicking base layer': EquipmentType.baselayer,
      // #1518 types. MacDive's field is free text, so these are the words
      // real libraries actually contain.
      'Rash Guard': EquipmentType.rashGuard,
      'Rashguard': EquipmentType.rashGuard,
      'Rash vest': EquipmentType.rashGuard,
      'Rashie': EquipmentType.rashGuard,
      'Lycra top': EquipmentType.rashGuard,
      'Snorkel': EquipmentType.snorkel,
      'Compass': EquipmentType.compass,
      'SPG': EquipmentType.instrument,
      'Depth Gauge': EquipmentType.instrument,
      'Bottom Timer': EquipmentType.instrument,
      'O2 Analyzer': EquipmentType.instrument,
      'Save-a-dive kit': EquipmentType.tool,
      'Torque wrench': EquipmentType.tool,
      'O-ring kit': EquipmentType.tool,
      // #1877 rig accessories, which divers had been filing under BCD.
      'Cam band': EquipmentType.tankBand,
      'Cam Bands': EquipmentType.tankBand,
      'Cam strap': EquipmentType.tankBand,
      'Tank band': EquipmentType.tankBand,
      'Tank strap': EquipmentType.tankBand,
      'Cylinder band': EquipmentType.tankBand,
      'Weight pocket': EquipmentType.weightPocket,
      'Weight pockets': EquipmentType.weightPocket,
      'Weight pouch': EquipmentType.weightPocket,
      'Trim pocket': EquipmentType.weightPocket,
      'Trim pouch': EquipmentType.weightPocket,
      'BCD weight pocket': EquipmentType.weightPocket,
      'Gear pocket': EquipmentType.gearPocket,
      'Thigh pocket': EquipmentType.gearPocket,
      'Utility pocket': EquipmentType.gearPocket,
      'Drysuit thigh pocket': EquipmentType.gearPocket,
      'Pocket': EquipmentType.gearPocket,
      // #1997 camera parts. Compound names win over the light, camera and
      // strobe words they contain.
      'Lens': EquipmentType.lens,
      'Wet lens': EquipmentType.lens,
      'Macro lens': EquipmentType.lens,
      'Diopter': EquipmentType.lens,
      'Port': EquipmentType.port,
      'Dome port': EquipmentType.port,
      'Flat ports': EquipmentType.port,
      'Tray': EquipmentType.trayHandle,
      'Camera tray': EquipmentType.trayHandle,
      'Ultralight tray': EquipmentType.trayHandle,
      'Tray handle': EquipmentType.trayHandle,
      'Pistol grip': EquipmentType.trayHandle,
      'Arm': EquipmentType.armClamp,
      'Arms': EquipmentType.armClamp,
      'Ball clamp': EquipmentType.armClamp,
      'Arm clamp': EquipmentType.armClamp,
      'Video light': EquipmentType.videoLight,
      'Video lights': EquipmentType.videoLight,
      'Video lamp': EquipmentType.videoLight,
      'Float arm': EquipmentType.floatArm,
      'Float collar': EquipmentType.floatArm,
      'Arm floats': EquipmentType.floatArm,
      'Buoyancy arm': EquipmentType.floatArm,
      // #2952 bags.
      'Gear bag': EquipmentType.bag,
      'Dive bag': EquipmentType.bag,
      'Mesh bag': EquipmentType.bag,
      'Dry bag': EquipmentType.bag,
      'Roller bag': EquipmentType.bag,
      'Catch bag': EquipmentType.bag,
      'Goodie bag': EquipmentType.bag,
      'Trash bag': EquipmentType.bag,
      'Bag': EquipmentType.bag,
      'Duffel': EquipmentType.bag,
      'Luggage': EquipmentType.bag,
      'Suitcase': EquipmentType.bag,
    };

    cases.forEach((input, expected) {
      test('maps "$input" to ${expected.name}', () {
        expect(MacDiveValueMapper.equipmentType(input), expected);
      });
    });

    test('reads socks, wet or dry, ahead of the suit they go with (#2900)', () {
      const socks = [
        'Socks',
        'Sock',
        'Neoprene socks',
        'Drysuit socks',
        'Dry suit socks',
        'Wetsuit socks',
        '3mm socks',
        'Thinsulate socks',
        'Undersuit socks',
        'Neoprensocken',
      ];
      for (final name in socks) {
        expect(
          MacDiveValueMapper.equipmentType(name),
          EquipmentType.socks,
          reason: name,
        );
      }
      // "Sock" inside another word is not a sock.
      expect(
        MacDiveValueMapper.equipmentType('Socket wrench'),
        isNot(EquipmentType.socks),
      );
      expect(
        MacDiveValueMapper.equipmentType('Windsock'),
        isNot(EquipmentType.socks),
      );
      // A bag named for what it holds is still a bag.
      expect(MacDiveValueMapper.equipmentType('Sock bag'), EquipmentType.bag);
    });

    test('reads shorts ahead of the suit they go over (#5548)', () {
      const shorts = [
        'Shorts',
        'Neoprene shorts',
        'Board shorts',
        'Boardshorts',
        'Tech shorts',
        'Drysuit shorts',
        'Wetsuit shorts',
        '1.5mm shorts',
        'Neosport 1.5mm Xspan Shorts',
        'Kurze Neoprenhose',
        'Badeshorts',
      ];
      for (final name in shorts) {
        expect(
          MacDiveValueMapper.equipmentType(name),
          EquipmentType.shorts,
          reason: name,
        );
      }
      // A shorty and a short john are wetsuit styles, not shorts.
      for (final name in ['Shorty', 'Shorty 3mm', 'Short john', 'Shortie']) {
        expect(
          MacDiveValueMapper.equipmentType(name),
          EquipmentType.wetsuit,
          reason: name,
        );
      }
      // A bare "Neoprenhose" also names long neoprene trousers.
      expect(
        MacDiveValueMapper.equipmentType('Neoprenhose'),
        isNot(EquipmentType.shorts),
      );
      // A bag named for what it holds is still a bag.
      expect(MacDiveValueMapper.equipmentType('Shorts bag'), EquipmentType.bag);
    });

    test('is case- and whitespace-insensitive', () {
      expect(
        MacDiveValueMapper.equipmentType('  WETSUIT  '),
        EquipmentType.wetsuit,
      );
    });

    test('a console computer stays a computer', () {
      // The instrument family matches "console", so it has to be tried after
      // the computer check or every console-mounted computer would import as
      // a gauge.
      expect(
        MacDiveValueMapper.equipmentType('Console Computer'),
        EquipmentType.computer,
      );
      expect(
        MacDiveValueMapper.equipmentType('Compass console'),
        EquipmentType.compass,
      );
    });

    test('camera words match whole words only (#1997)', () {
      // "Port" sits inside "transport" and "support", "arm" inside "alarm" and
      // "warm", and "float" inside "floating": none of those is a camera part.
      const notCameraParts = {
        'Transport case': EquipmentType.other,
        'Support strap': EquipmentType.other,
        'Alarm tool': EquipmentType.tool,
        // Forearm kit is not a camera arm.
        'Arm slate': EquipmentType.other,
        'Arm warmers': EquipmentType.other,
        'Floating reel': EquipmentType.reel,
        // A float on its own is a surface float, not a camera part.
        'Surface float': EquipmentType.other,
        'Dive flag float': EquipmentType.other,
        // A mask's lens is still the mask, which is checked first.
        'Prescription lens mask': EquipmentType.mask,
        // A plain dive light is not a video light.
        'Pocket light': EquipmentType.light,
      };
      notCameraParts.forEach((input, expected) {
        expect(
          MacDiveValueMapper.equipmentType(input),
          expected,
          reason: input,
        );
      });
    });

    test('a bare pocket or band word does not steal a whole item (#1877)', () {
      // Only a compound name ("weight pocket", "tank band") outranks the
      // item words; a bare "pocket" is weak evidence and waits below them.
      expect(
        MacDiveValueMapper.equipmentType('BCD w/ pockets'),
        EquipmentType.bcd,
      );
      expect(
        MacDiveValueMapper.equipmentType('Drysuit with pockets'),
        EquipmentType.drysuit,
      );
      // Soft lead sold to fill a pocket is still lead.
      expect(
        MacDiveValueMapper.equipmentType('Soft pocket weights'),
        EquipmentType.weights,
      );
      expect(
        MacDiveValueMapper.equipmentType('Tank - AL80'),
        EquipmentType.tank,
      );
      // "Pocket" is a size word on real products, so every specific item
      // word must win over it, not just the ones checked above the weights.
      const pocketSized = {
        'Pocket knife': EquipmentType.knife,
        'Pocket reel': EquipmentType.reel,
        'Pocket light': EquipmentType.light,
        'Pocket SMB': EquipmentType.smb,
        'Pocket tool': EquipmentType.tool,
      };
      pocketSized.forEach((input, expected) {
        expect(
          MacDiveValueMapper.equipmentType(input),
          expected,
          reason: input,
        );
      });
    });

    test('a prepaid card is a fill card, whatever it fills (#6093)', () {
      for (final name in [
        'Fill card',
        'Nitrox fill card',
        'Tank fill card',
        'Air card',
        'Gas card (Dive Shack)',
        'Punch card 10x',
        'Fillcard',
      ]) {
        expect(
          MacDiveValueMapper.equipmentType(name),
          EquipmentType.fillCard,
          reason: name,
        );
      }
      for (final name in ['SD card', 'Memory card', 'Certification card']) {
        expect(
          MacDiveValueMapper.equipmentType(name),
          isNot(EquipmentType.fillCard),
          reason: name,
        );
      }
    });

    test('a bag named for what it holds is a bag (#2952)', () {
      // The item words inside these names (reg, fin, wetsuit) would
      // otherwise claim the bag that carries them.
      const holders = {
        'Regulator bag': EquipmentType.bag,
        'Reg bag': EquipmentType.bag,
        'Fin bag': EquipmentType.bag,
        'Wetsuit bag': EquipmentType.bag,
        // A trailing note does not hand the bag back to what it holds.
        'Regulator bag (Apeks)': EquipmentType.bag,
        'Fin bag (large)': EquipmentType.bag,
        // ...even when the note itself names a joining word.
        'Regulator bag (with strap)': EquipmentType.bag,
      };
      holders.forEach((input, expected) {
        expect(
          MacDiveValueMapper.equipmentType(input),
          expected,
          reason: input,
        );
      });
    });

    test('a breathing bag is a counterlung, not luggage (#2952)', () {
      // A rebreather part with no type of its own: it stays Other rather
      // than being filed as a Bag or as the whole rebreather.
      for (final input in [
        'Breathing bag',
        'Breathing bags',
        'CCR breathing bag',
        'Breathing bag (left)',
      ]) {
        expect(
          MacDiveValueMapper.equipmentType(input),
          EquipmentType.other,
          reason: input,
        );
      }
    });

    test('a bare bag word does not steal a whole item (#2952)', () {
      // A lift bag is a lift device, so it files with the SMB rather than
      // with luggage, and a bag listed beside an item stays that item.
      expect(MacDiveValueMapper.equipmentType('Lift bag'), EquipmentType.smb);
      expect(MacDiveValueMapper.equipmentType('Liftbag'), EquipmentType.smb);
      expect(
        MacDiveValueMapper.equipmentType('Lift-bag 30kg'),
        EquipmentType.smb,
      );
      expect(MacDiveValueMapper.equipmentType('BCD w/ bag'), EquipmentType.bcd);
      expect(
        MacDiveValueMapper.equipmentType('Camera with bag'),
        EquipmentType.camera,
      );
    });

    test('a neoprene vest is a vest, not a hood or a suit (#3108)', () {
      const cases = {
        'Ice vest': EquipmentType.vest,
        '7mm ice vest': EquipmentType.vest,
        'Hooded vest': EquipmentType.vest,
        'Hood vest 5mm': EquipmentType.vest,
        'Hooded-vest': EquipmentType.vest,
        'Neoprene vest': EquipmentType.vest,
        'Core warmer': EquipmentType.vest,
        'Wetsuit hooded vest': EquipmentType.vest,
        'Eisweste': EquipmentType.vest,
        'Haubenweste 7mm': EquipmentType.vest,
        'Kopfhaubenweste': EquipmentType.vest,
        'Neoprenweste': EquipmentType.vest,
      };
      for (final MapEntry(key: input, value: expected) in cases.entries) {
        expect(
          MacDiveValueMapper.equipmentType(input),
          expected,
          reason: input,
        );
      }
    });

    test('a vest word that names another garment keeps its type (#3108)', () {
      // A rash vest is the warm-water top and a thermal vest a base layer;
      // a bare "vest" can mean a BCD, so it names nothing on its own.
      expect(
        MacDiveValueMapper.equipmentType('Rash vest'),
        EquipmentType.rashGuard,
      );
      expect(
        MacDiveValueMapper.equipmentType('Thermal vest'),
        EquipmentType.baselayer,
      );
      expect(MacDiveValueMapper.equipmentType('5mm hood'), EquipmentType.hood);
      expect(
        MacDiveValueMapper.equipmentType('7mm hooded wetsuit'),
        EquipmentType.wetsuit,
      );
      expect(
        MacDiveValueMapper.equipmentType('Vest'),
        isNot(EquipmentType.vest),
      );
      expect(
        MacDiveValueMapper.equipmentType('Ice vest bag'),
        EquipmentType.bag,
      );
    });

    test('the Shearwater brand is not read as shears (#2299)', () {
      // "shear" sits inside the brand name, so a substring rule filed every
      // Shearwater computer and transmitter under knife.
      const brandNamed = {
        'Shearwater Teric': EquipmentType.other,
        'Shearwater Perdix 2': EquipmentType.other,
        'Shearwater Petrel computer': EquipmentType.computer,
        'Shearwater Swift transmitter': EquipmentType.transmitter,
      };
      brandNamed.forEach((input, expected) {
        expect(
          MacDiveValueMapper.equipmentType(input),
          expected,
          reason: input,
        );
      });
      // The tool itself still reads as one, brand or no brand.
      const cutters = {
        'Shears': EquipmentType.knife,
        'Trauma shear': EquipmentType.knife,
        'EMT Shears': EquipmentType.knife,
        'Shearwater shears': EquipmentType.knife,
      };
      cutters.forEach((input, expected) {
        expect(
          MacDiveValueMapper.equipmentType(input),
          expected,
          reason: input,
        );
      });
    });

    test('an accessory word outranks "lycra" (#1518)', () {
      // Same trap main hit twice with "thermal": a fabric word sitting above
      // the accessory checks steals real product names. Lycra hoods and
      // gloves exist, so the rule waits below them.
      expect(
        MacDiveValueMapper.equipmentType('Lycra hood'),
        EquipmentType.hood,
      );
      expect(
        MacDiveValueMapper.equipmentType('Lycra gloves'),
        EquipmentType.gloves,
      );
      // A garment nothing else claims still reaches it.
      expect(
        MacDiveValueMapper.equipmentType('Lycra top'),
        EquipmentType.rashGuard,
      );
    });

    test('"trash" does not read as a rash guard', () {
      // "rash" is a substring of "trash", and a mesh trash bag is ordinary
      // kit on a cleanup dive, so the rule spells the garment out. Since
      // #2952 that bag files as a bag.
      expect(MacDiveValueMapper.equipmentType('Trash bag'), EquipmentType.bag);
      expect(
        MacDiveValueMapper.equipmentType('Trash collection hook'),
        EquipmentType.other,
      );
    });

    test('a rash guard beats the suit checks on its own words', () {
      // "skin suit" carries the word "suit" but neither suit check matches
      // it, so it must not fall through to Other.
      expect(
        MacDiveValueMapper.equipmentType('Skin suit'),
        EquipmentType.rashGuard,
      );
    });

    test('prefers the more specific suit', () {
      // "drysuit" contains no "wetsuit", but both contain "suit" - order
      // matters, so pin it.
      expect(
        MacDiveValueMapper.equipmentType('Drysuit'),
        EquipmentType.drysuit,
      );
      expect(
        MacDiveValueMapper.equipmentType('Wetsuit'),
        EquipmentType.wetsuit,
      );
    });

    test('prefers the layer over the suit it goes under (#1537)', () {
      // Both of these contain "suit", and the second contains "dry": the
      // layer checks have to run first or a diver's undergarments import as
      // duplicate suits.
      expect(
        MacDiveValueMapper.equipmentType('Thermal undersuit'),
        EquipmentType.undersuit,
      );
      expect(
        MacDiveValueMapper.equipmentType('Weezle Dry Undersuit'),
        EquipmentType.undersuit,
      );
    });

    test('"thermal" alone names a fabric, not a garment', () {
      // "Thermal" and "wicking" are printed on hoods, gloves and boots as
      // often as on tops, and the layer checks run before the accessory
      // ones, so a bare fabric word must not claim the label.
      expect(
        MacDiveValueMapper.equipmentType('Thermal hood'),
        EquipmentType.hood,
      );
      expect(
        MacDiveValueMapper.equipmentType('Fourth Element Thermal Gloves'),
        EquipmentType.gloves,
      );
      expect(
        MacDiveValueMapper.equipmentType('Thermal boots'),
        EquipmentType.boots,
      );
      // Socks have their own type since #2900, and still not a base layer.
      expect(
        MacDiveValueMapper.equipmentType('Thermal socks'),
        EquipmentType.socks,
      );
      // Same for the plural noun: it names the garment on its own, but an
      // accessory word next to it is the more specific signal.
      expect(
        MacDiveValueMapper.equipmentType('Thermals gloves'),
        EquipmentType.gloves,
      );
      expect(
        MacDiveValueMapper.equipmentType('Thermals hood'),
        EquipmentType.hood,
      );
      expect(
        MacDiveValueMapper.equipmentType('Fourth Element Thermals'),
        EquipmentType.baselayer,
      );
    });

    test('an explicit suit word beats the fabric guess', () {
      // The fabric rule sits below the suits, so a "thermal wetsuit top" is
      // still a wetsuit even though it carries a garment word too.
      expect(
        MacDiveValueMapper.equipmentType('Thermal wetsuit top'),
        EquipmentType.wetsuit,
      );
    });

    test('falls back to other for an unrecognised label', () {
      expect(
        MacDiveValueMapper.equipmentType('Lucky Hat'),
        EquipmentType.other,
      );
      expect(MacDiveValueMapper.equipmentType('Other'), EquipmentType.other);
    });

    test('returns null for empty input so the importer keeps its default', () {
      expect(MacDiveValueMapper.equipmentType(null), isNull);
      expect(MacDiveValueMapper.equipmentType(''), isNull);
      expect(MacDiveValueMapper.equipmentType('   '), isNull);
    });
  });
}
