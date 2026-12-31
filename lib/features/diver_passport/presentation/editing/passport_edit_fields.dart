import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;

import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/diver_passport/presentation/editing/passport_card_ids.dart';
import 'package:submersion/shared/widgets/record_editing/edit_field.dart';

final String _header = PassportCardId.header.name;
final String _personal = PassportCardId.personalInfo.name;

String? _orNone(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

bool _sameText(String? a, String? b) => _orNone(a) == _orNone(b);

/// Required: a sitting with it blank cannot be saved.
final diverNameField = EditField<Diver, String>(
  id: 'name',
  cardId: _header,
  read: (d) => d.name,
  write: (d, v) => d.copyWith(name: v.trim()),
  equals: (a, b) => a.trim() == b.trim(),
);

/// Removing the photo leaves the legacy file path alone, as the profile
/// page does.
final diverPhotoField = EditField<Diver, Uint8List?>(
  id: 'photo',
  cardId: _header,
  read: (d) => d.photo,
  write: (d, v) => d.copyWith(photo: v),
  equals: listEquals,
);

/// Dives from before Submersion.
final diverPriorDivesField = EditField<Diver, int?>(
  id: 'priorDives',
  cardId: _header,
  read: (d) => d.priorDiveCount,
  write: (d, v) => d.copyWith(priorDiveCount: v),
);

/// The earlier bottom time is stored as one number of seconds and typed as
/// hours and minutes. Each writes its own part and keeps the other, and no
/// time at all is stored as none, so zero and none are the same here.
bool _samePart(int? a, int? b) => (a ?? 0) == (b ?? 0);

Diver _withPriorTime(Diver d, int seconds) =>
    d.copyWith(priorDiveTimeSeconds: seconds == 0 ? null : seconds);

final diverPriorHoursField = EditField<Diver, int?>(
  id: 'priorHours',
  cardId: _header,
  read: (d) => switch (d.priorDiveTimeSeconds) {
    null => null,
    final seconds => seconds ~/ Duration.secondsPerHour,
  },
  write: (d, v) => _withPriorTime(
    d,
    (v ?? 0) * Duration.secondsPerHour +
        (d.priorDiveTimeSeconds ?? 0) % Duration.secondsPerHour,
  ),
  equals: _samePart,
);

final diverPriorMinutesField = EditField<Diver, int?>(
  id: 'priorMinutes',
  cardId: _header,
  read: (d) => switch (d.priorDiveTimeSeconds) {
    null => null,
    final seconds =>
      seconds % Duration.secondsPerHour ~/ Duration.secondsPerMinute,
  },
  write: (d, v) {
    final seconds = d.priorDiveTimeSeconds ?? 0;
    final minutes = seconds % Duration.secondsPerHour;
    return _withPriorTime(
      d,
      seconds -
          minutes +
          (v ?? 0) * Duration.secondsPerMinute +
          minutes % Duration.secondsPerMinute,
    );
  },
  equals: _samePart,
);

final diverEmailField = EditField<Diver, String?>(
  id: 'email',
  cardId: _personal,
  read: (d) => d.email,
  write: (d, v) => d.copyWith(email: _orNone(v)),
  equals: _sameText,
);

final diverPhoneField = EditField<Diver, String?>(
  id: 'phone',
  cardId: _personal,
  read: (d) => d.phone,
  write: (d, v) => d.copyWith(phone: _orNone(v)),
  equals: _sameText,
);

final diverSocialHandleField = EditField<Diver, String?>(
  id: 'socialHandle',
  cardId: _personal,
  read: (d) => d.socialHandle,
  write: (d, v) => d.copyWith(socialHandle: _orNone(v)),
  equals: _sameText,
);

/// Whether [name] can be saved: not blank.
bool diverNameValid(String name) => name.trim().isNotEmpty;

/// Whether [email] can be saved: none, or what the profile's own personal
/// info form accepts, so an address stored there is never refused here.
bool diverEmailValid(String? email) {
  final text = email?.trim() ?? '';
  return text.isEmpty || (text.contains('@') && text.contains('.'));
}
