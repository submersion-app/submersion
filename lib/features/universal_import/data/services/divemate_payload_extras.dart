import 'package:submersion/features/universal_import/data/services/divemate_raw_types.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_raw_types.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_reference_mapper.dart';

/// What a DiveMate logbook carries beyond its dives and their references,
/// mapped into the import payload (#5944): the logbook's own diver, and the
/// pictures attached to sites and gear.
///
/// Kept out of `DivingLogDiveMapper` so a Diving Log file never reaches this
/// code; its logbook carries none of these fields.
abstract final class DiveMatePayloadExtras {
  /// The diver profile, keyed by the diver fields the import fills when the
  /// profile has them empty (`DiverProfileFill`). Null when the file names
  /// nothing a profile holds.
  static Map<String, dynamic>? diverProfile(DivingLogLogbook book) {
    final p = book.diveMatePersonal;
    if (p == null) return null;
    final name = [p.firstName, p.lastName].whereType<String>().join(' ').trim();
    // Submersion keeps insurance as a document of its own, which a profile
    // fill does not write; the insurer goes into the notes instead (#5944).
    final notes = [
      ?p.comments,
      if (p.emergencyMessage case final message?) 'Emergency message: $message',
      if (p.diveInsurance case final insurance?) 'Dive insurance: $insurance',
    ].join('\n');
    final profile = <String, dynamic>{
      if (name.isNotEmpty) 'name': name,
      'email': ?p.email,
      'phone': p.mobile ?? p.phone,
      'birthYear': ?_year(p.birthdate),
      'bloodType': ?p.bloodGroup,
      'emergencyContactName': ?p.emergencyContact,
      'emergencyContactPhone': ?p.emergencyContactNumber,
      if (notes.isNotEmpty) 'notes': notes,
    }..removeWhere((_, value) => value == null);
    return profile.isEmpty ? null : profile;
  }

  /// One media entry per picture attached to a site or a piece of gear that
  /// the payload imports. Each names its owner by `_siteRef` or
  /// `_equipmentRef`, the owner's `uddfId`, where a dive photo names its
  /// dive by `_diveIndex`. A picture whose owner is not imported is left out:
  /// it would have nothing to attach to.
  static List<Map<String, dynamic>> ownerMedia(
    DivingLogLogbook book, {
    required Set<String> siteKeys,
    required Set<String> equipmentKeys,
  }) {
    final siteKeysByPlace = _siteKeysByPlace(book);
    return [
      for (final entry in book.picturesByPlaceId.entries)
        for (final siteKey in siteKeysByPlace[entry.key] ?? const <String>{})
          if (siteKeys.contains(siteKey))
            for (final picture in entry.value)
              _entry(picture, '_siteRef', siteKey),
      for (final entry in book.picturesByEquipmentId.entries)
        if ('divinglog_gear_${entry.key}' case final gearKey
            when equipmentKeys.contains(gearKey))
          for (final picture in entry.value)
            _entry(picture, '_equipmentRef', gearKey),
    ];
  }

  static Map<String, dynamic> _entry(
    DiveMateOwnerPicture picture,
    String refKey,
    String ref,
  ) => <String, dynamic>{
    'filename': picture.path,
    'caption': ?picture.description,
    refKey: ref,
  };

  /// Every site key the dives at each place were filed under, so a picture
  /// lands on each site those dives link: the dives at one place can split
  /// over several sites when their own city or country text differs. A
  /// place no dive visited falls back to the key
  /// [DivingLogReferenceMapper.siteKeyFor] gives the place alone.
  static Map<int, Set<String>> _siteKeysByPlace(DivingLogLogbook book) {
    final out = <int, Set<String>>{};
    for (final dive in book.dives) {
      final placeId = dive.placeId;
      if (placeId == null) continue;
      final key = DivingLogReferenceMapper.siteKeyFor(book, dive);
      if (key != null) (out[placeId] ??= <String>{}).add(key);
    }
    for (final placeId in book.picturesByPlaceId.keys) {
      if (out.containsKey(placeId)) continue;
      final key = DivingLogReferenceMapper.siteKeyFor(
        book,
        DivingLogRawDive(id: 0, placeId: placeId),
      );
      if (key != null) out[placeId] = {key};
    }
    return out;
  }

  /// The year of a `YYYY-MM-DD` birthdate; null for anything else.
  static int? _year(String? birthdate) {
    final match = RegExp(r'^(\d{4})-\d{2}-\d{2}').firstMatch(birthdate ?? '');
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    return year > 1900 ? year : null;
  }
}
