import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';

/// A trip's site wish list, one site at a time, through the repository the
/// trip page saves it with. Planned and dived are read from the trip's dives
/// at the site, so the only thing written besides the site is the diver's
/// own tick. A trip wishes for a site once: adding it again answers the
/// wish it has.
class TripSiteWishWrites extends WritableEntry {
  TripSiteWishWrites(this._r);

  final RecordRepositories _r;

  @override
  String get name => 'trip_site_wishes';

  @override
  String get table => 'trip_site_wishes';

  @override
  ChildOf get parent => const ChildOf(entity: 'trips', field: 'trip_id');

  @override
  String get note =>
      'A site the diver wants to dive on the trip. checked_off is the '
      "diver's own tick; a logged dive at the site on the trip meets the "
      'wish without one. site_id is set when the wish is made.';

  @override
  final Map<String, FieldCodec> fields = const {
    'trip_id': FieldCodec.reference('trips'),
    'site_id': FieldCodec.reference('sites'),
    'checked_off': FieldCodec.flag(),
  };

  @override
  Set<String> get requiredOnCreate => const {'site_id'};

  @override
  Set<String> get createOnly => const {'site_id'};

  @override
  String? titleOf(Map<String, Object?> document) =>
      document['site_id'] as String?;

  @override
  Future<String> create(String diverId, Map<String, Object?> values) =>
      _r.siteWishes.createWish(
        tripId: values['trip_id']! as String,
        siteId: values['site_id']! as String,
        checkedOffAt: values['checked_off'] == true ? DateTime.now() : null,
      );

  @override
  Future<void> update(String id, String? ownerId, RecordUpdate update) async {
    if (update.values['checked_off'] case final bool checked) {
      final wish = await _r.siteWishes.getById(id);
      if (wish == null) _gone(id);
      if (wish.isCheckedOff == checked) return;
      await _r.siteWishes.updateCheckedOff(id, checked ? DateTime.now() : null);
    }
  }

  @override
  Future<void> delete(String id, String? ownerId) async {
    if (!await _r.siteWishes.deleteWish(id)) _gone(id);
  }

  Never _gone(String id) => throw AgentToolException(
    AgentToolErrorCode.writeRefused,
    'Site wish $id no longer exists.',
    details: {'id': id},
  );
}
