import 'dart:async';

/// Which devices have a link open with this one, in either direction, for a
/// platform where all links to a device share one Bluetooth connection
/// (issue #3732). Hanging up there ends every link to the device, so a
/// disconnect may have to wait until the last of them closes.
class BleLinkLedger {
  final _links = <String, int>{};
  final _held = <String>{};
  final _disconnecting = <String, Future<void>>{};

  void opened(String id) =>
      _links.update(id.toLowerCase(), (n) => n + 1, ifAbsent: () => 1);

  void closed(String id) {
    final key = id.toLowerCase();
    final left = (_links[key] ?? 0) - 1;
    if (left > 0) {
      _links[key] = left;
    } else {
      _links.remove(key);
    }
  }

  bool hasLink(String id) => _links.containsKey(id.toLowerCase());

  /// No link to any device is open.
  bool get isEmpty => _links.isEmpty;

  /// Leaves the connection to [id] up for the links still using it.
  void holdDisconnect(String id) => _held.add(id.toLowerCase());

  /// The held disconnect is no longer due: the connection is gone, or a new
  /// link has it and will hang up itself.
  void releaseHold(String id) => _held.remove(id.toLowerCase());

  /// Whether a held disconnect is due now. True once, and only when no link
  /// to [id] is open.
  bool takeHeldDisconnect(String id) =>
      !hasLink(id) && _held.remove(id.toLowerCase());

  /// Keeps [disconnect], which ends the connection to [id], until it is
  /// through, and completes as it does.
  Future<void> disconnecting(String id, Future<void> disconnect) async {
    final key = id.toLowerCase();
    _disconnecting[key] = disconnect;
    try {
      await disconnect;
    } finally {
      if (identical(_disconnecting[key], disconnect)) {
        unawaited(_disconnecting.remove(key));
      }
    }
  }

  /// Waits for a disconnect from [id] that is still under way, for at most
  /// [within], and says whether none is left: until it is through the system
  /// takes the old connection for a usable one, and then ends it.
  Future<bool> disconnected(String id, {required Duration within}) async {
    final disconnect = _disconnecting[id.toLowerCase()];
    if (disconnect == null) return true;
    // Whoever asked for it hears why it failed. Here only its end counts.
    return disconnect
        .then((_) => true, onError: (Object _) => true)
        .timeout(within, onTimeout: () => false);
  }
}
