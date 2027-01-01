import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:submersion/features/seacraft_enc/domain/enc_console_connector.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_protocol.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_session.dart';

/// A scripted Seacraft ENC console: answers the commands [EncSession] sends
/// the way the real one does, in notifications of [mtu] bytes.
class FakeEncConsole implements EncTransport {
  FakeEncConsole(
    this.files, {
    this.mtu = 20,
    this.blockSize = 72,
    this.corruptBlock,
    this.silentAfterBlocks,
    this.listedSizes = const {},
    this.withChecksums = true,
  });

  /// The `DATA` folder: name to content.
  final Map<String, Uint8List> files;
  final int mtu;
  final int blockSize;

  /// The block (counted from 0) whose checksum is sent wrong.
  final int? corruptBlock;

  /// After this many blocks the console goes silent.
  final int? silentAfterBlocks;

  /// Sizes the listing reports instead of the real ones.
  final Map<String, int> listedSizes;

  /// Whether blocks carry `\n@<crc>`.
  final bool withChecksums;

  final commands = <String>[];
  final _out = StreamController<List<int>>(onCancel: () async {});
  List<Uint8List> _pending = const [];
  var _sent = 0;

  @override
  Stream<List<int>> get notifications => _out.stream;

  Future<void> disconnect() => _out.close();

  bool get disconnected => _out.isClosed;

  @override
  Future<void> write(Uint8List bytes) async {
    final command = ascii.decode(bytes).trimRight();
    commands.add(command);
    if (command == EncCommands.brk) {
      _pending = const [];
      return;
    }
    if (command == EncCommands.list) {
      final listing = StringBuffer('LST:\r\n');
      files.forEach(
        (name, data) =>
            listing.write('$name ${listedSizes[name] ?? data.length}\r\n'),
      );
      listing.write('.END\r\n');
      _emit(ascii.encode(listing.toString()));
      return;
    }
    final read = RegExp(r'^@RD (\d{3})#$').firstMatch(command);
    final readFile = RegExp(r'^@RBF DATA/(.+)#$').firstMatch(command);
    final name = read != null ? '${read.group(1)}.DAT' : readFile?.group(1);
    if (name != null) {
      final data = files[name] ?? Uint8List(0);
      _pending = [
        for (var o = 0; o < data.length; o += blockSize)
          Uint8List.sublistView(
            data,
            o,
            o + blockSize > data.length ? data.length : o + blockSize,
          ),
      ];
      _sent = 0;
      _emit(ascii.encode('!FB\r\n'));
      _sendBlock();
      return;
    }
    if (command == EncCommands.nextBlock) _sendBlock();
  }

  void _sendBlock() {
    if (silentAfterBlocks != null && _sent >= silentAfterBlocks!) return;
    if (_sent >= _pending.length) {
      _emit(ascii.encode('\r\n.END\r\n'));
      return;
    }
    final block = _pending[_sent];
    var crc = crc16CcittFalse(block);
    if (_sent == corruptBlock) crc ^= 0x0101;
    final checksum = withChecksums
        ? '\n@${crc.toRadixString(16).toUpperCase().padLeft(4, '0')}'
        : '';
    _sent++;
    _emit(ascii.encode(':${base64.encode(block)}$checksum\r\n'));
  }

  void _emit(List<int> bytes) {
    for (var o = 0; o < bytes.length; o += mtu) {
      final end = o + mtu > bytes.length ? bytes.length : o + mtu;
      final chunk = bytes.sublist(o, end);
      scheduleMicrotask(() {
        if (!_out.isClosed) _out.add(chunk);
      });
    }
  }
}

class FakeConnection extends FakeEncConsole implements EncConsoleConnection {
  FakeConnection(
    super.files, {
    super.corruptBlock,
    super.listedSizes,
    super.silentAfterBlocks,
  });

  bool closed = false;

  /// Drops the link at the next route read and fails that write the way a
  /// platform write does, not with [EncConnectionClosedException].
  bool dropOnNextRead = false;

  @override
  bool get isClosed => closed || disconnected;

  @override
  Future<void> write(Uint8List bytes) async {
    if (dropOnNextRead && ascii.decode(bytes).startsWith('@RD ')) {
      dropOnNextRead = false;
      unawaited(disconnect());
      throw StateError('write failed');
    }
    return super.write(bytes);
  }

  @override
  Future<void> close() async => closed = true;
}

class FakeConnector implements EncConsoleConnector {
  FakeConnector(this.connection, {this.state = EncBluetoothState.ready});

  /// The link the next [connect] hands out; a test swaps it to connect
  /// again.
  FakeConnection connection;
  final EncBluetoothState state;

  /// The running scan's sightings; every scan after the first gets its own.
  late StreamController<EncConsoleSighting> sightings = _newScan();
  bool _scanned = false;

  // An onCancel of its own: a cancel without one hands back a future of the
  // root zone, which a widget test's fake clock never completes.
  StreamController<EncConsoleSighting> _newScan() =>
      StreamController<EncConsoleSighting>(
        onCancel: () async {
          await stopGate?.future;
          activeScans--;
        },
      );

  /// When set, a scan's stop waits on it, as the radio's stop can take a
  /// while; a test completes it to let the stop finish.
  Completer<void>? stopGate;

  /// Scans started and not yet stopped, and the most there ever were.
  int activeScans = 0;
  int mostActiveScans = 0;
  bool failConnect = false;

  @override
  Future<EncBluetoothState> prepare() async => state;

  @override
  Stream<EncConsoleSighting> scan() {
    if (_scanned) sightings = _newScan();
    _scanned = true;
    activeScans++;
    if (activeScans > mostActiveScans) mostActiveScans = activeScans;
    return sightings.stream;
  }

  @override
  Future<EncConsoleConnection> connect(String deviceId) async {
    if (failConnect) throw StateError('no link');
    return connection;
  }
}
