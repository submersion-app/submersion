import 'package:submersion/core/util/phone_uri.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/emergency_tag/domain/entities/emergency_tag_choices.dart';
import 'package:submersion/features/emergency_tag/domain/entities/emergency_tag_info.dart';

/// Turns a diver's profile and their choices into what the emergency tag
/// carries (issue #5060).
abstract final class EmergencyTagBuilder {
  static final _lineBreak = RegExp(r'\r\n?|\n');

  /// A list bullet at the start of a line. Not "+", which starts a phone
  /// number ("+ 44 20 ...").
  static final _bullet = RegExp(r'^[-*\u2022](?:\s+|$)');

  /// [value] as the tag writes it: on one line, since the text record and
  /// the card give each item one line. A multiline value (medical notes are
  /// edited as Markdown) has its lines trimmed, list bullets dropped, blank
  /// lines skipped and the rest joined with "; ". Null when nothing is left.
  static String? _present(String? value) {
    if (value == null) return null;
    final lines = [
      for (final line in value.split(_lineBreak))
        if (line.trim().replaceFirst(_bullet, '').trim() case final kept
            when kept.isNotEmpty)
          kept,
    ];
    return lines.isEmpty ? null : lines.join('; ');
  }

  static EmergencyTagContact? _contact(EmergencyContact c) {
    final contact = EmergencyTagContact(
      name: _present(c.name),
      relation: _present(c.relation),
      phone: _present(c.phone),
    );
    return contact.name == null && contact.phone == null ? null : contact;
  }

  static bool _hasInsurance(DiverInsurance i) =>
      i.providerLabel != null ||
      i.policyLabel != null ||
      i.assistanceLine != null;

  /// The fields [diver] has something recorded for.
  static Set<EmergencyTagField> availableFields(Diver diver) => {
    if (diver.birthYear != null) EmergencyTagField.birthYear,
    if (_present(diver.allergies) != null) EmergencyTagField.allergies,
    if (_present(diver.medications) != null) EmergencyTagField.medications,
    if (_present(diver.bloodType) != null) EmergencyTagField.bloodType,
    if (_present(diver.medicalNotes) != null) EmergencyTagField.medicalNotes,
    if (_contact(diver.emergencyContact) != null) EmergencyTagField.contact1,
    if (_contact(diver.emergencyContact2) != null) EmergencyTagField.contact2,
    if (_hasInsurance(diver.insurance)) EmergencyTagField.insurance,
  };

  /// What the tag carries for [diver] under [choices], written on [written].
  static EmergencyTagInfo build(
    Diver diver,
    EmergencyTagChoices choices, {
    required DateTime written,
  }) {
    bool on(EmergencyTagField field) => choices.fields.contains(field);
    final insurance = on(EmergencyTagField.insurance) ? diver.insurance : null;
    return EmergencyTagInfo(
      name: _present(diver.name) ?? diver.name.trim(),
      birthYear: on(EmergencyTagField.birthYear) ? diver.birthYear : null,
      allergies: on(EmergencyTagField.allergies)
          ? _present(diver.allergies)
          : null,
      medications: on(EmergencyTagField.medications)
          ? _present(diver.medications)
          : null,
      bloodType: on(EmergencyTagField.bloodType)
          ? _present(diver.bloodType)
          : null,
      medicalNotes: on(EmergencyTagField.medicalNotes)
          ? _present(diver.medicalNotes)
          : null,
      contact1: on(EmergencyTagField.contact1)
          ? _contact(diver.emergencyContact)
          : null,
      contact2: on(EmergencyTagField.contact2)
          ? _contact(diver.emergencyContact2)
          : null,
      insurer: _present(insurance?.providerLabel),
      policy: _present(insurance?.policyLabel),
      assistanceLine: _present(insurance?.assistanceLine),
      written: written,
    );
  }

  static String? _number(Diver diver, EmergencyCallTarget target) =>
      switch (target) {
        EmergencyCallTarget.contact1 => _present(diver.emergencyContact.phone),
        EmergencyCallTarget.contact2 => _present(diver.emergencyContact2.phone),
        EmergencyCallTarget.insurer => diver.insurance.assistanceLine,
      };

  static final _directionMarks = RegExp(
    '[\u200e\u200f\u202a-\u202e\u2066-\u2069]',
  );

  /// Where a second number starts in a field that holds two.
  static final _nextNumber = RegExp('[/,;]');

  /// The call targets [diver] has a number for, in menu order.
  static List<EmergencyCallTarget> callTargets(Diver diver) => [
    for (final target in EmergencyCallTarget.values)
      if (dialable(_number(diver, target)) != null) target,
  ];

  /// [number] as a `tel:` link, by the rules every dialler in the app uses
  /// ([phoneUri]): a plus before the digits kept, a bracketed trunk 0 and an
  /// extension dropped, a label before the number skipped and a note after
  /// it ignored. Null when no digit is left. The invisible direction marks a
  /// copied number can carry are dropped first, and only the first of two
  /// numbers ("... / ...") is dialled.
  static String? dialable(String? number) {
    if (number == null) return null;
    final first = number
        .replaceAll(_directionMarks, '')
        .split(_nextNumber)
        .first;
    final path = phoneUri(first).path;
    return path.replaceAll('+', '').isEmpty ? null : 'tel:$path';
  }

  /// The `tel:` link a call tag dials for [target]; null when [diver] has no
  /// number there.
  static String? callUri(Diver diver, EmergencyCallTarget target) =>
      dialable(_number(diver, target));
}
