import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/sync/changeset_log/base_apply_batch.dart';

/// Issue #5971: a base apply batch closes on rows or on bytes, whichever
/// fills first, so a run of large series rows never builds a batch of
/// hundreds of megabytes.
void main() {
  test('closes at the row bound when rows are small', () {
    final batcher = BaseRowBatcher<int>(maxRows: 3, maxBytes: 1000);
    expect(batcher.add(1, 10), isFalse);
    expect(batcher.add(2, 10), isFalse);
    expect(batcher.add(3, 10), isTrue);
    expect(batcher.take(), [1, 2, 3]);
    expect(batcher.isEmpty, isTrue);
  });

  test('closes at the byte bound long before the row bound', () {
    final batcher = BaseRowBatcher<int>(maxRows: 500, maxBytes: 100);
    expect(batcher.add(1, 40), isFalse);
    expect(batcher.add(2, 40), isFalse);
    // The row that crosses the bound closes the batch it joined.
    expect(batcher.add(3, 40), isTrue);
    expect(batcher.take(), [1, 2, 3]);
  });

  test('a row larger than the byte bound is a batch of its own', () {
    final batcher = BaseRowBatcher<int>(maxRows: 500, maxBytes: 100);
    expect(batcher.wouldOverflow(5000), isFalse, reason: 'empty batch');
    expect(batcher.add(1, 5000), isTrue);
    expect(batcher.take(), [1]);
  });

  test('a row that would overflow a non-empty batch is flagged before it '
      'joins, so the pending rows go out on their own', () {
    final batcher = BaseRowBatcher<int>(maxRows: 500, maxBytes: 100);
    batcher.add(1, 60);
    expect(batcher.wouldOverflow(40), isFalse, reason: 'exactly at the bound');
    expect(batcher.wouldOverflow(41), isTrue);
    // An oversized row never rides along with pending rows.
    expect(batcher.wouldOverflow(5000), isTrue);
    expect(batcher.take(), [1]);
    expect(batcher.add(2, 5000), isTrue);
    expect(batcher.take(), [2]);
  });

  test('take resets the byte count as well as the rows', () {
    final batcher = BaseRowBatcher<int>(maxRows: 500, maxBytes: 100);
    batcher.add(1, 90);
    batcher.take();
    expect(batcher.add(2, 90), isFalse);
    expect(batcher.take(), [2]);
  });

  test('the defaults bound a batch at 500 rows and 4 MiB', () {
    expect(kBaseApplyBatchRows, 500);
    expect(kBaseApplyBatchBytes, 4 * 1024 * 1024);
    final batcher = BaseRowBatcher<int>();
    expect(batcher.maxRows, kBaseApplyBatchRows);
    expect(batcher.maxBytes, kBaseApplyBatchBytes);
  });
}
