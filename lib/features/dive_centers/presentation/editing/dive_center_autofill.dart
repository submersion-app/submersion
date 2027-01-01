import 'package:submersion/core/opening_hours/osm_opening_hours.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/domain/entities/osm_place.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_edit_fields.dart';
import 'package:submersion/shared/widgets/record_editing/edit_field.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// Filling a dive center's empty fields from a place found on
/// OpenStreetMap (issue #4663). It changes the sitting only; nothing is
/// stored until the diver saves.

const _addressCoordinatesKey = 'coordinatesFromAddress';
const _halfTypedKey = 'coordinatesHalfTyped';

/// Notes that [coordinates] were looked up from the address in this
/// sitting. That may be no more than the middle of a town, so a match
/// replaces them for as long as the center still has them. Null once the
/// diver picks a position, which may be that same one, confirmed.
void rememberAddressCoordinates(
  EditSession<DiveCenter> session,
  DiveCenterCoordinates? coordinates,
) => session.remember(_addressCoordinatesKey, coordinates);

/// Notes whether the Map card holds coordinates typed half way. The sitting
/// has no value for those, and a match must not write over them.
void rememberHalfTypedCoordinates(
  EditSession<DiveCenter> session,
  bool halfTyped,
) => session.remember(_halfTypedKey, halfTyped);

/// What one match filled in, and the way back.
class DiveCenterFill {
  const DiveCenterFill._(this._undos);

  final List<void Function()> _undos;

  /// How many details were filled, the coordinates counting as one.
  int get count => _undos.length;

  /// Puts back every field as it was, except those changed since.
  void undo() {
    for (final undo in _undos) {
      undo();
    }
  }
}

/// Fills the empty fields of [session] from [place]. The name is the
/// diver's own and is never one of them.
DiveCenterFill fillDiveCenterFrom(
  EditSession<DiveCenter> session,
  OsmPlace place,
) {
  final undos = <void Function()>[];

  void fill<V>(EditField<DiveCenter, V?> field, V? value) {
    if (value == null) return;
    final before = session.valueOf(field);
    final revisionBefore = session.fieldRevisionOf(field.id);
    session.set(field, value);
    final revision = session.fieldRevisionOf(field.id);
    // The very place the address lookup had found already.
    if (revision == revisionBefore) return;
    undos.add(() {
      if (session.fieldRevisionOf(field.id) != revision) return;
      if (field.id == diveCenterCoordinatesField.id && _halfTyped(session)) {
        return;
      }
      session.set(field, before);
    });
  }

  for (final (field, value) in [
    (diveCenterStreetField, place.street),
    (diveCenterCityField, place.city),
    (diveCenterStateProvinceField, place.stateProvince),
    (diveCenterPostalCodeField, place.postalCode),
    (diveCenterCountryField, place.country),
    (diveCenterPhoneField, place.phone),
    (diveCenterWhatsappField, place.whatsapp),
    (
      diveCenterEmailField,
      diveCenterEmailValid(place.email) ? place.email : null,
    ),
    (diveCenterWebsiteField, place.website),
  ]) {
    if (session.valueOf(field)?.trim().isEmpty ?? true) fill(field, value);
  }
  if (_takesCoordinates(session)) {
    fill(diveCenterCoordinatesField, _coordinatesOf(place));
  }
  // Read from the center, not the field: hours from a newer version that
  // show nothing here are still the center's, and are kept.
  if (session.working.openingHours == null) {
    fill(diveCenterOpeningHoursField, openingHoursFromOsm(place.openingHours));
  }
  return DiveCenterFill._(undos);
}

bool _halfTyped(EditSession<DiveCenter> session) =>
    session.recall<bool>(_halfTypedKey) ?? false;

bool _takesCoordinates(EditSession<DiveCenter> session) {
  if (_halfTyped(session)) return false;
  final current = session.valueOf(diveCenterCoordinatesField);
  return current == null ||
      current == session.recall<DiveCenterCoordinates>(_addressCoordinatesKey);
}

DiveCenterCoordinates? _coordinatesOf(OsmPlace place) =>
    switch ((place.latitude, place.longitude)) {
      (final latitude?, final longitude?) => (
        latitude: latitude,
        longitude: longitude,
      ),
      _ => null,
    };
