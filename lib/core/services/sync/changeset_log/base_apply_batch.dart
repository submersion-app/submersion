/// Rows one batch of a peer base apply may hold.
const int kBaseApplyBatchRows = 500;

/// Bytes of row JSON one batch of a peer base apply may hold (issue #5971).
///
/// The rows of most tables are a few hundred bytes, so a row count alone kept
/// a batch small. A packed series row is not: a dive's profile or a
/// cylinder's pressure curve is tens to hundreds of kilobytes of base64, and
/// those two tables are the last and the largest in a base. Five hundred of
/// them is hundreds of megabytes, held by the parse worker, copied to the UI
/// isolate, matched against the local copies of the same rows and sent on to
/// the database isolate, several times over. A phone with 3 GB of memory
/// stalled at 99% for good while merging these tables, while the same base
/// imported on a desktop; such a batch is the likely cause, though the stall
/// was not reproduced. Four mebibytes keeps a batch of large rows as small
/// as the export's blob page.
const int kBaseApplyBatchBytes = 4 << 20;

/// Collects the rows of a base apply into batches of at most [maxRows] rows
/// or [maxBytes] bytes of row JSON, whichever fills first.
///
/// A caller asks [wouldOverflow] before it adds a row and delivers the batch
/// first when it says so, so no batch runs past [maxBytes]. The one
/// exception is a row larger than [maxBytes] on its own: it is a batch of
/// one, since it still has to move or the apply never gets past it.
class BaseRowBatcher<T> {
  BaseRowBatcher({
    this.maxRows = kBaseApplyBatchRows,
    this.maxBytes = kBaseApplyBatchBytes,
  });

  final int maxRows;
  final int maxBytes;

  // A buffer filled in place on purpose: a batch grows row by row on the
  // apply's hot path, and [take] hands the list out whole and starts a new
  // one, so no caller ever sees it change.
  List<T> _rows = <T>[];
  int _bytes = 0;

  bool get isEmpty => _rows.isEmpty;

  bool get isFull => _rows.length >= maxRows || _bytes >= maxBytes;

  /// Whether a row [bytes] long would take this non-empty batch past
  /// [maxBytes]: deliver the batch before adding it.
  bool wouldOverflow(int bytes) =>
      _rows.isNotEmpty && _bytes + bytes > maxBytes;

  /// Adds [row], whose JSON is [bytes] long; true once the batch is full.
  bool add(T row, int bytes) {
    _rows.add(row);
    _bytes += bytes;
    return isFull;
  }

  /// The rows collected so far, leaving the batcher empty.
  List<T> take() {
    final rows = _rows;
    _rows = <T>[];
    _bytes = 0;
    return rows;
  }
}
