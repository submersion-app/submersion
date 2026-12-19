import 'package:submersion/features/divers/domain/entities/diver.dart';

/// Fills the empty fields of a diver profile from what an imported logbook
/// knows about its diver (#5944).
///
/// A value the profile already holds always stays: the import only adds what
/// is missing, so importing a logbook can never overwrite something the
/// diver entered. Profile keys are those of `ImportPayload.diverProfileKey`.
abstract final class DiverProfileFill {
  /// [diver] with each empty field taken from [profile], or null when
  /// [profile] fills nothing. A value of the wrong type, or a blank one, is
  /// ignored: the profile comes out of a file someone else wrote.
  static Diver? fillEmpty(Diver diver, Map<String, dynamic> profile) {
    String? text(String key) {
      final value = profile[key];
      return value is String && value.trim().isNotEmpty ? value.trim() : null;
    }

    bool isEmpty(String? value) => value == null || value.trim().isEmpty;

    final name = isEmpty(diver.name) ? text('name') : null;
    final email = isEmpty(diver.email) ? text('email') : null;
    final phone = isEmpty(diver.phone) ? text('phone') : null;
    final bloodType = isEmpty(diver.bloodType) ? text('bloodType') : null;
    final notes = isEmpty(diver.notes) ? text('notes') : null;
    final birthYearValue = profile['birthYear'];
    final birthYear = diver.birthYear == null && birthYearValue is int
        ? birthYearValue
        : null;

    final contact = diver.emergencyContact;
    final contactName = isEmpty(contact.name)
        ? text('emergencyContactName')
        : null;
    final contactPhone = isEmpty(contact.phone)
        ? text('emergencyContactPhone')
        : null;
    final insuranceProvider = isEmpty(diver.insurance.provider)
        ? text('insuranceProvider')
        : null;

    final changes = [
      name,
      email,
      phone,
      bloodType,
      notes,
      birthYear,
      contactName,
      contactPhone,
      insuranceProvider,
    ];
    if (changes.every((c) => c == null)) return null;

    return diver.copyWith(
      name: name,
      email: email ?? diver.email,
      phone: phone ?? diver.phone,
      bloodType: bloodType ?? diver.bloodType,
      notes: notes,
      birthYear: birthYear ?? diver.birthYear,
      emergencyContact: contact.copyWith(
        name: contactName,
        phone: contactPhone,
      ),
      insurance: diver.insurance.copyWith(provider: insuranceProvider),
    );
  }
}
