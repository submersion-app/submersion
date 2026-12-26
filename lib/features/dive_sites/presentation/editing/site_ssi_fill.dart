import 'package:submersion/core/services/geocoding/place_lookup.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/ssi_dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_location_rules.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_plain_fields.dart';
import 'package:submersion/shared/widgets/record_editing/edit_field.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// Filling a site's empty details from a dive site read on SSI's locator
/// (issue #5659). It changes the sitting only; nothing is stored until the
/// diver saves.

const _halfTypedKey = 'site.coordinates.halfTyped';

/// Notes whether the coordinate rows hold text that is neither blank nor a
/// position. The sitting has no value for that, and a fill must not write
/// over it.
void rememberSiteHalfTypedCoordinates(
  EditSession<DiveSite> session,
  bool halfTyped,
) => session.remember(_halfTypedKey, halfTyped);

bool _halfTyped(EditSession<DiveSite> session) =>
    session.recall<bool>(_halfTypedKey) ?? false;

/// Whether a fill would give the site its position: it has none, and none
/// is being typed.
bool siteTakesSsiPosition(EditSession<DiveSite> session) =>
    session.valueOf(siteLocationField) == null && !_halfTyped(session);

/// What one fill wrote, and the way back.
class SiteSsiFill {
  const SiteSsiFill._(
    this._undos, {
    required this.count,
    required this.filledPosition,
    required this.filledWebsite,
  });

  final List<void Function()> _undos;

  /// How many details were filled: the position counts as one, and a
  /// country with its code as one.
  final int count;

  /// Whether the site was given its position, which moves it.
  final bool filledPosition;

  /// Whether the site was given its website, which is on another card.
  final bool filledWebsite;

  /// Puts back every field as it was, except those changed since.
  void undo() {
    for (final undo in _undos) {
      undo();
    }
  }
}

/// A field as it stood before a fill, to tell afterwards whether the fill
/// wrote it.
class _Before<V> {
  _Before(this._session, this._field)
    : _value = _session.valueOf(_field),
      _revision = _session.fieldRevisionOf(_field.id);

  final EditSession<DiveSite> _session;
  final EditField<DiveSite, V> _field;
  final V _value;
  final int _revision;

  /// Whether the field was written since; when it was, adds the way back to
  /// [undos]. The way back leaves a field changed again since, and one
  /// [keep] holds on to.
  bool written(List<void Function()> undos, {bool Function()? keep}) {
    final revision = _session.fieldRevisionOf(_field.id);
    if (revision == _revision) return false;
    undos.add(() {
      if (_session.fieldRevisionOf(_field.id) != revision) return;
      if (keep?.call() ?? false) return;
      _session.set(_field, _value);
    });
    return true;
  }
}

/// Fills the empty details of [session] from [site]: its name, its
/// position and its website. [place] is what the app's own lookup found at
/// the site's position; its names are filled only together with the
/// position, since a position the site already has is the diver's and
/// [place] says nothing about it.
SiteSsiFill fillSiteFromSsi(
  EditSession<DiveSite> session,
  SsiDiveSite site, {
  PlaceLookup? place,
}) {
  final undos = <void Function()>[];
  var count = 0;

  final name = site.name;
  if (name != null && session.valueOf(siteNameField).trim().isEmpty) {
    final before = _Before(session, siteNameField);
    session.set(siteNameField, name);
    if (before.written(undos)) count++;
  }

  var filledPosition = false;
  final point = site.location;
  if (point != null && siteTakesSsiPosition(session)) {
    final position = _Before(session, siteLocationField);
    final country = _Before(session, siteCountryField);
    final countryCode = _Before(session, siteCountryCodeField);
    final others = [
      _Before(session, siteRegionField),
      _Before(session, siteCityField),
      _Before(session, siteBodyOfWaterField),
    ];
    final altitudeRevision = session.fieldRevisionOf(siteAltitudeField.id);
    moveSiteTo(session, point, place: place);
    filledPosition = position.written(
      undos,
      // Coordinates typed since stay: the rows show them, not the sitting.
      keep: () => _halfTyped(session),
    );
    if (filledPosition) {
      count++;
      // The altitude this position brought goes once the site is no longer
      // there: put back to none, or moved since by the diver, whose own
      // position stays. Left behind it would be another place's altitude,
      // and no later move would replace it: a move fills only an empty one.
      undos.add(() {
        if (session.valueOf(siteLocationField) == point) return;
        takeBackAltitudeFoundAt(session, point, since: altitudeRevision);
      });
    }
    if (country.written(undos)) count++;
    countryCode.written(undos);
    for (final other in others) {
      if (other.written(undos)) count++;
    }
  }

  var filledWebsite = false;
  if (session.valueOf(siteWebsiteField)?.trim().isEmpty ?? true) {
    final before = _Before(session, siteWebsiteField);
    session.set(siteWebsiteField, site.pageUrl.toString());
    filledWebsite = before.written(undos);
    if (filledWebsite) count++;
  }

  return SiteSsiFill._(
    undos,
    count: count,
    filledPosition: filledPosition,
    filledWebsite: filledWebsite,
  );
}
