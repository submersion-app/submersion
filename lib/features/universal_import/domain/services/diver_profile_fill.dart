/// What an imported logbook says about its own diver (#5944), cleaned for a
/// profile: each value trimmed, and a blank one or one of the wrong type
/// left out.
typedef DiverProfileValues = ({
  String? name,
  String? email,
  String? phone,
  String? bloodType,
  String? notes,
  int? birthYear,
  String? emergencyContactName,
  String? emergencyContactPhone,
});

/// Reads the diver profile an import carries under
/// `ImportPayload.diverProfileKey` (#5944).
///
/// Which of the values reach a profile is decided at write time, one column
/// at a time, by `ImportedDiverProfileWriter`: a value the profile holds by
/// then always stays, so importing a logbook never overwrites something the
/// diver entered or that sync brought in while the import ran.
abstract final class DiverProfileFill {
  /// The values [profile] offers, or null when it offers none. A value of
  /// the wrong type, or a blank one, is ignored: the profile comes out of a
  /// file someone else wrote.
  static DiverProfileValues? valuesOf(Map<String, dynamic> profile) {
    String? text(String key) {
      final value = profile[key];
      return value is String && value.trim().isNotEmpty ? value.trim() : null;
    }

    final birthYear = profile['birthYear'];
    final DiverProfileValues values = (
      name: text('name'),
      email: text('email'),
      phone: text('phone'),
      bloodType: text('bloodType'),
      notes: text('notes'),
      birthYear: birthYear is int ? birthYear : null,
      emergencyContactName: text('emergencyContactName'),
      emergencyContactPhone: text('emergencyContactPhone'),
    );
    final offered = [
      values.name,
      values.email,
      values.phone,
      values.bloodType,
      values.notes,
      values.birthYear,
      values.emergencyContactName,
      values.emergencyContactPhone,
    ];
    return offered.every((value) => value == null) ? null : values;
  }
}
