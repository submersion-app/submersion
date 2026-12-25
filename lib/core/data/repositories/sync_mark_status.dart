/// The values of `sync_records.sync_status`.
abstract final class SyncMarkStatus {
  static const synced = 'synced';

  /// Changed here and not published yet. Until it is, another device's
  /// deletion or copy of the row is skipped when either side has no clock to
  /// order them by.
  static const pending = 'pending';

  /// The diver has a choice to make between two versions.
  static const conflict = 'conflict';

  /// To be published once more, unchanged. Unlike [pending] it does not keep
  /// another device's deletion or newer copy out.
  static const resend = 'resend';

  /// As [resend], once the pull is over and the row has a new clock.
  static const restamp = 'restamp';

  /// Not a row: `conflict_data` holds the key of one that is to be published
  /// once more when it arrives, in place of the deleted row `record_id`.
  static const awaited = 'awaited';

  /// What a publish sends whatever its clock.
  static const outgoing = [pending, resend];

  /// What is done with once a publish has gone out.
  static const doneWhenPublished = [pending, resend, restamp, awaited];
}
