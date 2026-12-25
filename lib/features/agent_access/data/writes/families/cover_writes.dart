import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/field_codec.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';

/// The document key of the photo that stands for a record (issue #5778).
const coverKey = 'cover_media_id';

/// The planner checks the photo exists and the profile may see it;
/// [coverProblem] checks it may stand for the record.
const coverCodec = FieldCodec.reference('media', nullable: true);

/// The records an agent chooses a cover for, each with the app's own rule
/// for what may stand for it, in words.
enum AgentCover {
  site(
    CoverOwner.site,
    'a photo or video on the site, or on a dive at the site',
  ),
  dive(CoverOwner.dive, 'a photo or video on the dive'),
  trip(
    CoverOwner.trip,
    'a photo or video on the trip, or on a dive of it or of its side trips',
  ),
  gear(null, 'an identification photo of the item, not a video');

  const AgentCover(this._owner, this.rule);

  /// The cover repository's name for the record; null for gear, whose
  /// photos have a repository of their own.
  final CoverOwner? _owner;
  final String rule;

  Future<bool> _takes(RecordRepositories r, String id, String mediaId) async =>
      await (switch (_owner) {
        final owner? => r.covers.coverFor(owner, id, mediaId),
        null => r.gearPhotos.coverFor(id, mediaId),
      }) !=
      null;

  Future<void> _set(RecordRepositories r, String id, String? mediaId) =>
      switch (_owner) {
        final owner? => r.covers.setCover(owner, id, mediaId),
        null => r.gearPhotos.setCover(id, mediaId),
      };
}

/// Why [check]'s cover may not stand for its record, or null when it may or
/// when the change chooses none.
Future<PlanBlock?> coverProblem(
  RecordRepositories r,
  AgentCover kind,
  WriteCheck check,
) async {
  final mediaId = check.values[coverKey] as String?;
  if (mediaId == null) return null;
  final id = check.id;
  if (check.kind == ChangeKind.create || id == null) {
    return const PlanBlock(
      BlockReason.notPermitted,
      '$coverKey: a new record has no photos yet. Choose its cover in an '
      'update.',
    );
  }
  if (await kind._takes(r, id, mediaId)) return null;
  return PlanBlock(
    BlockReason.invalidValue,
    '$coverKey: $mediaId cannot stand for this record; it takes '
    '${kind.rule}. A photo this set attaches first needs its cover chosen in '
    'a change set of its own.',
  );
}

/// Chooses or clears the cover [values] names, through the app's own cover
/// writer; nothing when they name none. Run it last, so the photo is judged
/// against the record as the change leaves it.
Future<void> writeCover(
  RecordRepositories r,
  AgentCover kind,
  String id,
  Map<String, Object?> values,
) async {
  if (!values.containsKey(coverKey)) return;
  final mediaId = values[coverKey] as String?;
  try {
    await kind._set(r, id, mediaId);
  } on ArgumentError {
    // An earlier change in the set took the photo off the record.
    throw AgentToolException(
      AgentToolErrorCode.writeRefused,
      '$coverKey: $mediaId can no longer stand for this record; it takes '
      '${kind.rule}.',
      details: {'id': id, coverKey: mediaId},
    );
  }
}

/// [values] for a record's own save, which leaves the cover alone: saving
/// the record for its cover would stamp every other field as edited.
Map<String, Object?> withoutCover(Map<String, Object?> values) => {
  for (final MapEntry(:key, :value) in values.entries)
    if (key != coverKey) key: value,
};
