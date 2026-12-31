import 'dart:async';

/// Code a view-only browser lets change its copy of the logbook.
enum TrustedWriter {
  /// Applying what the diver's other devices published.
  sync,

  /// Opening the app: the built-in lists.
  startup,

  /// Connecting to the diver's store, which records the account.
  connecting,

  /// Saving a result worked out for display, such as a safety review.
  computedResult,

  /// Choosing which diver to look at, kept on this browser only.
  activeDiver,
}

class _Trust {
  _Trust(this.writer);

  final TrustedWriter writer;
  bool active = true;
}

final _trustKey = Object();

/// Runs [body] as [writer], whose writes a view-only browser accepts.
///
/// Put it around the save alone, never around the loading of a page: every
/// write inside is let through. Only what [body] awaits is trusted. A timer
/// or a future it leaves running keeps its zone, so the trust itself ends
/// with the body.
Future<T> trustedWrites<T>(
  TrustedWriter writer,
  Future<T> Function() body,
) async {
  final trust = _Trust(writer);
  try {
    return await runZoned(body, zoneValues: {_trustKey: trust});
  } finally {
    trust.active = false;
  }
}

/// Whether the code asking runs inside [trustedWrites].
bool get writesAreTrusted {
  final trust = Zone.current[_trustKey];
  return trust is _Trust && trust.active;
}
