import 'dart:async';
import 'dart:typed_data';

import 'package:submersion/features/seacraft_enc/domain/enc_protocol.dart';

/// The link to the console: the serial characteristic's notifications and
/// writes. The Bluetooth implementation lives in the data layer; tests play
/// a scripted console.
abstract interface class EncTransport {
  /// Every notification the console sends, in order.
  Stream<List<int>> get notifications;

  /// Writes [bytes] to the console, waiting for the write to be accepted.
  Future<void> write(Uint8List bytes);
}

/// The console did not answer in time.
class EncTimeoutException extends EncProtocolException {
  const EncTimeoutException(super.message);
}

/// The link to the console went away.
class EncConnectionClosedException extends EncProtocolException {
  const EncConnectionClosedException() : super('connection closed');
}

/// A transfer was stopped by [EncSession.cancel].
class EncCancelledException implements Exception {
  const EncCancelledException();

  @override
  String toString() => 'EncCancelledException';
}

/// One file in the console's `DATA` folder.
class EncFileEntry {
  final String name;
  final int size;

  const EncFileEntry(this.name, this.size);

  /// A copy with the given fields replaced.
  EncFileEntry copyWith({String? name, int? size}) =>
      EncFileEntry(name ?? this.name, size ?? this.size);

  @override
  String toString() => 'EncFileEntry($name, $size)';
}

/// Talks to a Seacraft ENC console over an [EncTransport]: lists its files
/// and reads them (design spec 2026-12-09-seacraft-enc-ble-import-design.md,
/// "The console protocol", D11).
///
/// One command at a time: the console has a single conversation, so a
/// second call while one runs fails rather than interleave.
class EncSession {
  EncSession(
    this._transport, {
    this.lineTimeout = const Duration(seconds: 10),
    this.settleDelay = const Duration(milliseconds: 400),
  }) {
    _subscription = _transport.notifications.listen(
      _onNotification,
      onError: (Object e) => _fail(e),
      onDone: () => _fail(const EncConnectionClosedException()),
    );
  }

  final EncTransport _transport;

  /// How long the console may stay silent while an answer is due, and how
  /// long a write may wait for the link to accept it.
  final Duration lineTimeout;

  /// The pause after `@BRK#`, which the console does not answer, before the
  /// next command.
  final Duration settleDelay;

  final _framer = EncLineFramer();
  final _lines = <String>[];
  Completer<void>? _waiter;
  Object? _failure;
  late final StreamSubscription<List<int>> _subscription;
  bool _busy = false;
  bool _cancelled = false;
  bool _closed = false;

  /// Completes when the command that is running has ended, however it ended.
  Future<void>? _running;

  /// Completes when the last write handed to the link has ended, however it
  /// ended, also after [_send] stopped waiting for it.
  Future<void>? _writing;

  void _onNotification(List<int> chunk) {
    final lines = _framer.add(chunk);
    if (lines.isEmpty) return;
    _lines.addAll(lines);
    _wake();
  }

  void _fail(Object error) {
    _failure ??= error;
    _wake();
  }

  void _wake() {
    final waiter = _waiter;
    _waiter = null;
    if (waiter != null && !waiter.isCompleted) waiter.complete();
  }

  Future<String> _nextLine() async {
    while (_lines.isEmpty) {
      if (_cancelled) throw const EncCancelledException();
      final failure = _failure;
      if (failure != null) throw failure;
      final waiter = _waiter = Completer<void>();
      try {
        await waiter.future.timeout(lineTimeout);
      } on TimeoutException {
        throw const EncTimeoutException('the console did not answer');
      }
    }
    return _lines.removeAt(0);
  }

  /// Writes [command]. A write the link never accepts fails after
  /// [lineTimeout], as a silent console does: otherwise a half-dropped link
  /// would hold the transfer, its Stop and the disconnect forever.
  ///
  /// The timeout does not take back a write the link is still busy with, so
  /// the next write first waits for that one to end, as long again at most:
  /// the console takes one write at a time, and a reset sent beside a stuck
  /// block request would race it.
  Future<void> _send(String command) async {
    final failure = _failure;
    if (failure != null) throw failure;
    final earlier = _writing;
    if (earlier != null) {
      try {
        await earlier.timeout(lineTimeout);
      } on TimeoutException {
        throw const EncTimeoutException('the console did not take a command');
      }
    }
    final write = _transport.write(encodeEncCommand(command));
    // Settles however the write ends; its error, if any, is the caller's.
    _writing = write.then<void>((_) {}, onError: (Object _) {});
    try {
      await write.timeout(lineTimeout);
    } on TimeoutException {
      throw const EncTimeoutException('the console did not take a command');
    }
  }

  /// Drops anything left over from an earlier command.
  void _clear() {
    _framer.reset();
    _lines.clear();
  }

  Future<T> _run<T>(Future<T> Function() body) async {
    if (_closed) throw StateError('the session is closed');
    if (_busy) throw StateError('the console is busy with another command');
    _busy = true;
    final running = Completer<void>();
    _running = running.future;
    try {
      // A cancel that came between two commands stops this one: the caller
      // meant the transfer it was in the middle of.
      if (_cancelled) throw const EncCancelledException();
      return await body();
    } finally {
      _busy = false;
      _cancelled = false;
      _running = null;
      running.complete();
    }
  }

  /// Ends whatever the console was doing and waits for it to settle.
  Future<void> _reset() async {
    _clear();
    await _send(EncCommands.brk);
    await Future<void>.delayed(settleDelay);
    _clear();
  }

  /// The files in the console's `DATA` folder.
  Future<List<EncFileEntry>> list() => _run(() async {
    await _reset();
    await _send(EncCommands.list);
    final entries = <EncFileEntry>[];
    while (true) {
      final line = await _nextLine();
      if (line == '.END') break;
      if (line.isEmpty || line == 'LST:') continue;
      final entry = parseEncListingLine(line);
      if (entry == null) {
        throw EncProtocolException('unexpected listing line "$line"');
      }
      entries.add(EncFileEntry(entry.name, entry.size));
    }
    return List.unmodifiable(entries);
  });

  /// Route [number]'s recording, `<number>.DAT`.
  Future<Uint8List> readRoute(
    String number, {
    required int expectedSize,
    void Function(int received)? onProgress,
  }) => _read(EncCommands.readRoute(number), expectedSize, onProgress);

  /// Any file of the `DATA` folder, e.g. `013.LOC`.
  Future<Uint8List> readFile(
    String fileName, {
    required int expectedSize,
    void Function(int received)? onProgress,
  }) => _read(EncCommands.readFile(fileName), expectedSize, onProgress);

  Future<Uint8List> _read(
    String command,
    int expectedSize,
    void Function(int received)? onProgress,
  ) => _run(() async {
    final data = BytesBuilder(copy: false);
    try {
      // Every operation starts from a reset console, as the official app
      // does: after a listing the console would otherwise still be in it.
      await _reset();
      await _send(command);
      final first = await _nextLine();
      if (first != '!FB') {
        throw EncProtocolException('expected !FB, got "$first"');
      }
      while (true) {
        final line = await _nextLine();
        if (line == '.END') break;
        if (line.isEmpty) continue;
        final block = decodeEncBlock(line);
        data.add(block);
        if (data.length > expectedSize) {
          throw EncProtocolException(
            'received ${data.length} bytes, more than the listed $expectedSize',
          );
        }
        onProgress?.call(data.length);
        if (_cancelled) throw const EncCancelledException();
        await _send(EncCommands.nextBlock);
      }
      if (data.length != expectedSize) {
        throw EncProtocolException(
          'received ${data.length} bytes, the listing said $expectedSize',
        );
      }
    } catch (_) {
      await _quietReset();
      rethrow;
    }
    await _quietReset();
    return data.takeBytes();
  });

  /// [_reset] for after a transfer, where a failure to send it must not hide
  /// the transfer's own outcome.
  Future<void> _quietReset() async {
    if (_failure != null) return;
    try {
      await _reset();
    } catch (_) {
      // The link is gone or the console is stuck; the next command reports
      // that on its own.
    }
  }

  /// Stops the transfer that is running, after the block in flight, or,
  /// between two commands, the next one. That transfer then throws
  /// [EncCancelledException]; the one after runs as usual.
  void cancel() {
    _cancelled = true;
    _wake();
  }

  /// Stops the command that is running, waits for it to end (a transfer
  /// resets the console on its way out), resets the console once more and
  /// stops listening. One write at a time reaches the link: a reset sent
  /// while a cancelled transfer still sends its own would race it.
  Future<void> close() async {
    _closed = true;
    final running = _running;
    if (running != null) {
      cancel();
      await running;
    }
    await _quietReset();
    await dispose();
  }

  /// Stops listening to the transport. The session cannot be used after.
  Future<void> dispose() async {
    cancel();
    await _subscription.cancel();
  }
}
