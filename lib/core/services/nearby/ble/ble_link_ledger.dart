/// Which devices have a link open with this one, in either direction, for a
/// platform where all links to a device share one Bluetooth connection
/// (issue #3732). Hanging up there ends every link to the device, so a
/// disconnect may have to wait until the last of them closes.
class BleLinkLedger {
  final _links = <String, int>{};
  final _held = <String>{};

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
}
