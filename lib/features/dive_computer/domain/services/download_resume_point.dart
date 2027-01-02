import 'package:submersion/features/dive_computer/domain/services/first_sync_cutoff.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';

/// Where a download resumes: the fingerprint and cutoff sent to the native
/// download, and a line saying so for the debug log (issue #5820).
typedef DownloadResumePoint = ({
  String? fingerprint,
  DateTime? cutoff,
  String logLine,
});

/// Works out where a download of [computer] resumes.
///
/// A stored fingerprint (from a completed prior download) always wins. With
/// none stored, a first-sync [sinceCutoff] goes to the native download, which
/// ends a newest-first transfer once its dives reach the cutoff (issue
/// #5820). Shearwater petrel-family devices deliver oldest-first, so for them
/// the cutoff is also synthesized into a timestamp-floor fingerprint (the
/// fork treats an unmatched fingerprint as a timestamp floor; other backends
/// never receive a synthesized value).
///
/// With [newDivesOnly] off ("Re-import all dives") the stored fingerprint is
/// ignored: the whole logbook transfers, or the dives after [sinceCutoff]
/// when the diver chose a date (issue #6420).
///
/// The log line names the computer record and the marker it held, so a full
/// download caused by an unmatched computer can be told from one that sent a
/// stale marker.
DownloadResumePoint resolveDownloadResumePoint({
  required DiveComputer? computer,
  required bool newDivesOnly,
  required DateTime? sinceCutoff,
  required String? vendor,
  required String? product,
}) {
  final saved = computer?.resumeMarker;
  var fingerprint = newDivesOnly ? saved : null;
  final cutoff = fingerprint == null ? sinceCutoff : null;
  if (cutoff != null &&
      supportsTimestampFingerprintFloor(vendor: vendor, product: product)) {
    fingerprint = synthesizeShearwaterFingerprint(cutoff);
  }

  final record = computer == null
      ? 'no saved computer matched before the download'
      : 'computer ${computer.id} has ${describeStoredMarker(computer)} saved';
  final sending = StringBuffer('sending ${fingerprint ?? 'none'}');
  if (!newDivesOnly) {
    sending.write(
      cutoff == null
          ? ', a full download was asked for'
          : ', a re-import from a date was asked for',
    );
  }
  if (cutoff != null) sending.write(', cutoff ${cutoff.toIso8601String()}');

  return (
    fingerprint: fingerprint,
    cutoff: cutoff,
    logLine: 'Fingerprint: $record; $sending',
  );
}

/// The marker [computer] holds, for a log line: its fingerprint, "none", or
/// "an empty marker" for the empty string a computer that reports no
/// fingerprints can hold (issue #5820).
String describeStoredMarker(DiveComputer computer) {
  final stored = computer.lastDiveFingerprint;
  if (stored == null) return 'none';
  return stored.isEmpty ? 'an empty marker' : stored;
}
