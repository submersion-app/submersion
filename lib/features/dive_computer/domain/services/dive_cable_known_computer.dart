import 'package:submersion/features/dive_computer/domain/entities/dive_computer_connection.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';

/// Where the app opens when a dive computer download cable is plugged in
/// (issue #5689).
const diveCableImportFallbackLocation = '/transfer?selected=computers';

/// The saved computer a plugged-in download cable most likely belongs to:
/// the one computer this device has downloaded from over USB. Null when
/// there is none, or several, so the diver picks one in the Dive Computers
/// section of Transfer.
///
/// A cable carries no identity of the computer on its other end (the same
/// FTDI cable serves many models), so only a single candidate counts.
/// [connections] are keyed by computer id, as
/// `allDiveComputerConnectionsProvider` gives them.
DiveComputer? diveCableKnownComputer({
  required List<DiveComputer> computers,
  required Map<String, List<DiveComputerConnection>> connections,
}) {
  final candidates = [
    for (final computer in computers)
      if (_usbConnectionHere(connections[computer.id] ?? const []) != null)
        computer,
  ];
  return candidates.length == 1 ? candidates.single : null;
}

/// A USB connection this device has used for a computer.
DiveComputerConnection? _usbConnectionHere(
  List<DiveComputerConnection> connections,
) {
  for (final c in connections) {
    if (c.kind == DiveComputerConnectionKind.usb && c.reachableHere) return c;
  }
  return null;
}
