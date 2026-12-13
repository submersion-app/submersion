import 'package:submersion/features/seacraft_enc/domain/enc_session.dart';

/// Whether Bluetooth can reach a console right now.
enum EncBluetoothState { ready, off, unauthorized, unsupported }

/// A console seen while scanning.
class EncConsoleSighting {
  final String deviceId;

  /// The advertised name, `SEACRAFT-<serial>`.
  final String name;

  const EncConsoleSighting({required this.deviceId, required this.name});

  /// A copy with the given fields replaced.
  EncConsoleSighting copyWith({String? deviceId, String? name}) =>
      EncConsoleSighting(
        deviceId: deviceId ?? this.deviceId,
        name: name ?? this.name,
      );
}

/// An open link to one console.
abstract interface class EncConsoleConnection implements EncTransport {
  /// True once the link dropped or [close] was called.
  bool get isClosed;

  /// Disconnects. Safe to call more than once.
  Future<void> close();
}

/// Finds and connects Seacraft ENC consoles. The Bluetooth implementation
/// lives in the data layer; the download page's tests replace it.
abstract interface class EncConsoleConnector {
  /// Asks for permission where the platform needs it and reports whether
  /// Bluetooth is on.
  Future<EncBluetoothState> prepare();

  /// Consoles in range, each reported once; cancelling the subscription
  /// stops the scan.
  Stream<EncConsoleSighting> scan();

  /// Connects [deviceId] and subscribes to its serial characteristic.
  Future<EncConsoleConnection> connect(String deviceId);
}
