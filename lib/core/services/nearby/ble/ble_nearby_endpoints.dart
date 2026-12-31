part of 'ble_nearby_carrier.dart';

/// This device as the central: writes to the peer's inbox, reads its
/// outbox whenever the doorbell rings or the poll comes round.
class _CentralEnd implements NearbyEndpoint {
  _CentralEnd(
    this.transportId, {
    required this.mtu,
    required this.withoutResponse,
    required void Function() onDropped,
    required Future<void> Function() hangUp,
  }) : _onDropped = onDropped,
       _hangUp = hangUp {
    _doorbellSub = UniversalBle.characteristicValueStream(
      transportId,
      nearbyDoorbellUuid,
    ).listen((_) => _pump());
    _poll = Timer.periodic(const Duration(milliseconds: 250), (_) => _pump());
  }

  @override
  final String transportId;
  final int mtu;
  final bool withoutResponse;

  /// The link ended, whichever side ended it; may run more than once.
  final void Function() _onDropped;

  /// Lets go of the Bluetooth connection. Never throws.
  final Future<void> Function() _hangUp;
  final _inbound = StreamController<Uint8List>();
  late final StreamSubscription<Uint8List> _doorbellSub;
  late final Timer _poll;
  bool _closed = false;
  bool _pumping = false;
  bool _again = false;

  @override
  bool get isInitiator => true;

  @override
  Stream<Uint8List> get inbound => _inbound.stream;

  /// Reads the outbox until the peer has nothing waiting. A doorbell that
  /// rings mid-pump runs one more round instead of a second pump.
  Future<void> _pump() async {
    if (_closed) return;
    if (_pumping) {
      _again = true;
      return;
    }
    _pumping = true;
    try {
      do {
        _again = false;
        while (!_closed) {
          final chunk = await UniversalBle.read(
            transportId,
            nearbyServiceUuid,
            nearbyOutboxUuid,
          );
          if (chunk.isEmpty) break;
          _inbound.add(chunk);
        }
      } while (_again && !_closed);
    } on Object {
      _drop();
    } finally {
      _pumping = false;
    }
  }

  @override
  Future<void> send(Uint8List bytes) async {
    if (_closed) throw const NearbyLinkClosed();
    try {
      for (final chunk in BleChunker.split(bytes, mtu)) {
        await UniversalBle.write(
          transportId,
          nearbyServiceUuid,
          nearbyInboxUuid,
          chunk,
          withoutResponse: withoutResponse,
        );
      }
    } on Object {
      _drop();
      throw const NearbyLinkClosed();
    }
  }

  void _drop() {
    if (_closed) return;
    _closed = true;
    _poll.cancel();
    _doorbellSub.cancel();
    _inbound.close();
    _onDropped();
  }

  @override
  Future<void> close() async {
    _drop();
    await _hangUp();
  }
}

/// A central connected to this device: its inbox writes are the inbound
/// stream, and what this device sends waits in an outbox for its reads.
class _PeripheralEnd implements NearbyEndpoint {
  _PeripheralEnd(this.transportId, {required void Function() onClosed})
    : _onClosed = onClosed;

  @override
  final String transportId;
  final void Function() _onClosed;
  final _inbound = StreamController<Uint8List>();
  final _outbox = BleOutbox();
  int readLength = 19;
  bool _closed = false;

  /// [close] is waiting for the outbox to drain: nothing more is queued,
  /// or a send loop still running (the next base part) would refill it.
  bool _closing = false;

  static final _appleSlices =
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  @override
  bool get isInitiator => false;

  @override
  Stream<Uint8List> get inbound => _inbound.stream;

  void feed(Uint8List value) {
    if (!_closed) _inbound.add(Uint8List.fromList(value));
  }

  Uint8List answerRead(int offset) => _outbox.read(
    offset: offset,
    maxLength: readLength,
    platformSlices: _appleSlices,
  );

  @override
  Future<void> send(Uint8List bytes) async {
    if (_closed || _closing) throw const NearbyLinkClosed();
    final ring = _outbox.isEmpty;
    final queued = _outbox.enqueue(bytes);
    if (ring) unawaited(_ringDoorbell());
    await queued;
  }

  /// Tells the central bytes are waiting. Best effort: a doorbell the
  /// platform drops is covered by the central's poll.
  Future<void> _ringDoorbell() async {
    try {
      await UniversalBlePeripheral.updateCharacteristicValue(
        characteristicId: nearbyDoorbellUuid,
        value: Uint8List.fromList(const [1]),
        deviceId: transportId,
      );
    } on Object {
      // Queue full or the central is gone; the poll carries on.
    }
  }

  void drop() {
    if (_closed) return;
    _closed = true;
    _outbox.close();
    _inbound.close();
    _onClosed();
  }

  /// A peripheral cannot hang up on a central; it stops listening, and the
  /// central's own close (after its `bye`) ends the connection. What is
  /// still queued (a refusal, a `bye`) is the central's only sign the
  /// session is over, so it gets [drainTimeout] to read it first.
  @override
  Future<void> close() async {
    if (_closed || _closing) return;
    _closing = true;
    await _outbox.drained.timeout(drainTimeout, onTimeout: () {});
    drop();
  }

  static const drainTimeout = Duration(seconds: 3);
}
