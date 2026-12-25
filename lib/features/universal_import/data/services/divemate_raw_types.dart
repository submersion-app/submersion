/// The `Logbook` columns only DiveMate writes (#3110), kept apart from the
/// Diving Log fields so a Diving Log file never carries them.
///
/// Values are the source's: codes and free text exactly as stored.
/// `DiveMateValues` reads them.
class DiveMateDiveExtras {
  /// 1 salt, 2 fresh, 0 unset.
  final int? water;

  /// 1 to 5 stars, 0 unrated.
  final int? rating;

  /// Free text: a level word or a distance.
  final String? visibility;

  /// Free text, such as `leichte Strömung`.
  final String? current;
  final String? waves;
  final String? weather;

  /// 1 shore, 2 boat, 0 unset.
  final int? entry;
  final String? boat;

  /// `H:MM`, or `0:0-1` when unknown.
  final String? surfaceInterval;

  /// `EquipWeight`: the weight of the gear worn on the dive, in kg (#5944).
  final double? equipmentWeightKg;

  /// `Deco`: 1 when DiveMate marked the dive a decompression dive (#5944).
  final int? deco;

  const DiveMateDiveExtras({
    this.water,
    this.rating,
    this.visibility,
    this.current,
    this.waves,
    this.weather,
    this.entry,
    this.boat,
    this.surfaceInterval,
    this.equipmentWeightKg,
    this.deco,
  });
}

/// The `Tank` columns only DiveMate writes.
class DiveMateTankExtras {
  /// The cylinder's gear name, such as `80cuft Alu`.
  final String? name;

  /// 1 aluminium, 2 steel.
  final int? material;

  /// 4 sidemount, 1 open circuit, 0 unset.
  final int? supplyType;

  /// 3 deco, 4 stage, 0 or null bottom gas.
  final int? divePhase;

  /// Seconds the cylinder was breathed.
  final int? breathingSeconds;

  const DiveMateTankExtras({
    this.name,
    this.material,
    this.supplyType,
    this.divePhase,
    this.breathingSeconds,
  });
}

/// DiveMate's `Personal` row: the diver who keeps the logbook (#5944).
///
/// Only the fields a Submersion diver profile can hold; the postal address
/// and web page have no place there.
class DiveMatePersonal {
  final String? firstName;
  final String? lastName;
  final String? email;
  final String? mobile;
  final String? phone;

  /// `YYYY-MM-DD` as DiveMate writes it.
  final String? birthdate;
  final String? bloodGroup;
  final String? comments;
  final String? emergencyContact;
  final String? emergencyContactNumber;
  final String? emergencyMessage;

  /// The insurer's name, such as `DAN Europe`.
  final String? diveInsurance;

  const DiveMatePersonal({
    this.firstName,
    this.lastName,
    this.email,
    this.mobile,
    this.phone,
    this.birthdate,
    this.bloodGroup,
    this.comments,
    this.emergencyContact,
    this.emergencyContactNumber,
    this.emergencyMessage,
    this.diveInsurance,
  });
}

/// A `Pictures` row DiveMate attached to a site or a piece of gear rather
/// than a dive (#5944). The path is as DiveMate recorded it on the phone.
class DiveMateOwnerPicture {
  final String path;
  final String? description;

  const DiveMateOwnerPicture({required this.path, this.description});
}
