import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/seacraft_enc/domain/enc_protocol.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_session.dart';

import 'fake_enc_console.dart';

/// A console whose link stops taking writes after [acceptedBlockRequests]
/// block requests: the write never completes, as on a half-dropped link.
class _StuckWriteConsole extends FakeEncConsole {
  _StuckWriteConsole(super.files, {required this.acceptedBlockRequests});

  final int acceptedBlockRequests;
  var _blockRequests = 0;

  @override
  Future<void> write(Uint8List bytes) {
    if (bytes.length == EncCommands.nextBlock.length &&
        ++_blockRequests > acceptedBlockRequests) {
      return Completer<void>().future;
    }
    return super.write(bytes);
  }
}

/// A console whose first block request is taken only after [delay], longer
/// than the session waits for it. It records any write sent while that one
/// is still in flight.
class _SlowWriteConsole extends FakeEncConsole {
  _SlowWriteConsole(super.files, {required this.delay});

  final Duration delay;
  var _slowSent = false;
  var _inFlight = false;
  final overlapping = <String>[];

  @override
  Future<void> write(Uint8List bytes) async {
    if (_inFlight) overlapping.add(String.fromCharCodes(bytes).trimRight());
    if (!_slowSent && bytes.length == EncCommands.nextBlock.length) {
      _slowSent = true;
      _inFlight = true;
      await Future<void>.delayed(delay);
      _inFlight = false;
    }
    return super.write(bytes);
  }
}

Uint8List _bytes(int length, [int seed = 0]) =>
    Uint8List.fromList(List.generate(length, (i) => (i * 7 + seed) & 0xFF));

void main() {
  final dat = _bytes(36 * 9);
  final loc = _bytes(16 * 5, 3);

  EncSession sessionFor(FakeEncConsole console) => EncSession(
    console,
    lineTimeout: const Duration(milliseconds: 200),
    settleDelay: Duration.zero,
  );

  test('lists the DATA folder', () async {
    final console = FakeEncConsole({
      '013.DAT': dat,
      '013.LOC': loc,
      'CFG.TXT': _bytes(3),
    });
    final session = sessionFor(console);

    final entries = await session.list();

    expect(entries.map((e) => (e.name, e.size)), [
      ('013.DAT', dat.length),
      ('013.LOC', loc.length),
      ('CFG.TXT', 3),
    ]);
    expect(console.commands, ['@BRK#', '@LST DATA #']);
    await session.dispose();
  });

  test('reads a route block by block with progress', () async {
    final console = FakeEncConsole({'013.DAT': dat});
    final session = sessionFor(console);
    final progress = <int>[];

    final data = await session.readRoute(
      '013',
      expectedSize: dat.length,
      onProgress: progress.add,
    );

    expect(data, dat);
    expect(progress, [72, 144, 216, 288, 324]);
    // The console is reset before the read as well as after it.
    expect(console.commands.take(2), ['@BRK#', '@RD 013#']);
    expect(console.commands.last, '@BRK#');
    await session.dispose();
  });

  test('resets the console between a listing and the next read', () async {
    final console = FakeEncConsole({'013.DAT': dat});
    final session = sessionFor(console);

    await session.list();
    await session.readRoute('013', expectedSize: dat.length);

    expect(console.commands.take(4), [
      '@BRK#',
      '@LST DATA #',
      '@BRK#',
      '@RD 013#',
    ]);
    await session.dispose();
  });

  test('reads any file, with blocks of another size', () async {
    final console = FakeEncConsole({'013.LOC': loc}, blockSize: 48, mtu: 155);
    final session = sessionFor(console);

    expect(await session.readFile('013.LOC', expectedSize: loc.length), loc);
    expect(console.commands.take(2), ['@BRK#', '@RBF DATA/013.LOC#']);
    await session.dispose();
  });

  test('accepts blocks without a checksum', () async {
    final console = FakeEncConsole({'013.DAT': dat}, withChecksums: false);
    final session = sessionFor(console);

    expect(await session.readRoute('013', expectedSize: dat.length), dat);
    await session.dispose();
  });

  test('fails the file on a checksum error and stops the console', () async {
    final console = FakeEncConsole({'013.DAT': dat}, corruptBlock: 2);
    final session = sessionFor(console);

    await expectLater(
      session.readRoute('013', expectedSize: dat.length),
      throwsA(isA<EncProtocolException>()),
    );
    expect(console.commands.last, '@BRK#');

    // The session stays usable for the next file.
    final again = FakeEncConsole({'013.DAT': dat});
    final next = sessionFor(again);
    expect(await next.readRoute('013', expectedSize: dat.length), dat);
    await session.dispose();
    await next.dispose();
  });

  test('fails when the console goes silent', () async {
    final console = FakeEncConsole({'013.DAT': dat}, silentAfterBlocks: 2);
    final session = sessionFor(console);

    await expectLater(
      session.readRoute('013', expectedSize: dat.length),
      throwsA(isA<EncTimeoutException>()),
    );
    await session.dispose();
  });

  test('fails when the link stops taking writes', () async {
    final console = _StuckWriteConsole({
      '013.DAT': dat,
    }, acceptedBlockRequests: 1);
    final session = sessionFor(console);

    await expectLater(
      session.readRoute('013', expectedSize: dat.length),
      throwsA(isA<EncTimeoutException>()),
    );
    await session.dispose();
  });

  test('sends no reset beside a write that timed out', () async {
    final console = _SlowWriteConsole({
      '013.DAT': dat,
    }, delay: const Duration(milliseconds: 300));
    final session = sessionFor(console);

    await expectLater(
      session.readRoute('013', expectedSize: dat.length),
      throwsA(isA<EncTimeoutException>()),
    );

    expect(console.overlapping, isEmpty);
    expect(console.commands.last, EncCommands.brk);
    await session.dispose();
  });

  test('fails when the file is shorter than listed', () async {
    final console = FakeEncConsole({'013.DAT': dat});
    final session = sessionFor(console);

    await expectLater(
      session.readRoute('013', expectedSize: dat.length + 36),
      throwsA(isA<EncProtocolException>()),
    );
    await session.dispose();
  });

  test('fails when the link drops', () async {
    final console = FakeEncConsole({'013.DAT': dat}, silentAfterBlocks: 1);
    final session = EncSession(
      console,
      lineTimeout: const Duration(seconds: 5),
      settleDelay: Duration.zero,
    );

    final read = session.readRoute('013', expectedSize: dat.length);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await console.disconnect();

    await expectLater(read, throwsA(isA<EncProtocolException>()));
    await session.dispose();
  });

  test('cancel stops a transfer and sends a break', () async {
    final console = FakeEncConsole({'013.DAT': dat});
    final session = sessionFor(console);

    final read = session.readRoute(
      '013',
      expectedSize: dat.length,
      onProgress: (received) {
        if (received >= 144) session.cancel();
      },
    );

    await expectLater(read, throwsA(isA<EncCancelledException>()));
    expect(console.commands.last, '@BRK#');
    await session.dispose();
  });

  test('close waits for the transfer to stop before it resets the console '
      'once more', () async {
    final console = FakeEncConsole({'013.DAT': dat});
    final session = sessionFor(console);
    final halfway = Completer<void>();
    var readEnded = false;

    final read = session
        .readRoute(
          '013',
          expectedSize: dat.length,
          onProgress: (received) {
            if (received >= 144 && !halfway.isCompleted) halfway.complete();
          },
        )
        .whenComplete(() => readEnded = true);
    unawaited(read.then((_) {}, onError: (_) {}));
    await halfway.future;

    await session.close();

    expect(readEnded, isTrue);
    await expectLater(read, throwsA(isA<EncCancelledException>()));
    final afterRead = console.commands.sublist(
      console.commands.lastIndexOf('@RD 013#'),
    );
    expect(afterRead.where((c) => c == '@BRK#'), hasLength(2));
    expect(afterRead.last, '@BRK#');
  });

  test('close resets an idle console and stops listening', () async {
    final console = FakeEncConsole({'013.DAT': dat});
    final session = sessionFor(console);

    await session.close();

    expect(console.commands, ['@BRK#']);
    await expectLater(
      session.readRoute('013', expectedSize: dat.length),
      throwsStateError,
    );
    expect(console.commands, ['@BRK#']);
  });

  test('a cancel between two reads stops the next one, and only that '
      'one', () async {
    final console = FakeEncConsole({'013.DAT': dat, '013.LOC': loc});
    final session = sessionFor(console);
    await session.readRoute('013', expectedSize: dat.length);

    // Between the route and its fixes, as the download page reads them.
    session.cancel();

    await expectLater(
      session.readFile('013.LOC', expectedSize: loc.length),
      throwsA(isA<EncCancelledException>()),
    );
    expect(await session.readFile('013.LOC', expectedSize: loc.length), loc);
    await session.dispose();
  });

  test('refuses a second command while one runs', () async {
    final console = FakeEncConsole({'013.DAT': dat});
    final session = sessionFor(console);

    final first = session.readRoute('013', expectedSize: dat.length);
    expect(() => session.list(), throwsStateError);
    await first;
    await session.dispose();
  });
}
