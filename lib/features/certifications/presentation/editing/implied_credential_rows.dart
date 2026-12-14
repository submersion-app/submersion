import 'package:submersion/core/constants/vdst_cmas_equivalents.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';

/// The editor's own implied recognition (issue #5735): the credential row it
/// added for the primary row's level, and whether it has stopped managing
/// one in this sitting.
typedef ImpliedCredentialState = ({
  /// The row the editor added, as it added it; null when it has none.
  CertificationCredential? autoAdded,

  /// True once the diver has changed or removed the added row. The editor
  /// then leaves the rows alone for the rest of the sitting.
  bool stopped,
});

/// The initial state: nothing added, still managing.
const ImpliedCredentialState kImpliedCredentialInitial = (
  autoAdded: null,
  stopped: false,
);

/// [rows] with the recognition the primary row's level implies kept in step
/// with it (issue #5735), and the editor's new state.
///
/// - A level that implies a credential adds it as a new row, unless a row
///   after the first already has that credential's agency: a row the diver
///   added is theirs, and never changed.
/// - A later level updates the row the editor added, if it is unchanged,
///   and a level that implies nothing removes it.
/// - Once the diver changes or removes the added row, the editor stops: it
///   never changes a row the diver edited, and never adds one back.
({List<CertificationCredential> rows, ImpliedCredentialState state})
applyImpliedCredential(
  List<CertificationCredential> rows,
  ImpliedCredentialState state,
) {
  final unchanged = (rows: rows, state: state);
  if (state.stopped || rows.isEmpty) return unchanged;
  final implied = impliedCredentialOf(rows.first);
  final autoAdded = state.autoAdded;
  if (autoAdded != null) {
    final at = rows.indexOf(autoAdded, 1);
    if (at < 0) {
      return (rows: rows, state: (autoAdded: null, stopped: true));
    }
    if (implied == autoAdded) return unchanged;
    return (
      rows: [
        for (var i = 0; i < rows.length; i++)
          if (i != at) rows[i] else ?implied,
      ],
      state: (autoAdded: implied, stopped: false),
    );
  }
  if (implied == null) return unchanged;
  if (rows.skip(1).any((r) => r.agency == implied.agency)) return unchanged;
  return (
    rows: [...rows, implied],
    state: (autoAdded: implied, stopped: false),
  );
}
