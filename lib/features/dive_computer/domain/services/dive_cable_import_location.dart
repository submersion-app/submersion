import 'package:submersion/features/dive_computer/domain/entities/dive_computer_connection.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';

/// Where the app opens when a dive computer download cable is plugged in
/// (issue #5689).
const diveCableImportFallbackLocation = '/transfer?selected=computers';

/// The page a plugged-in download cable opens: the download page of the one
/// saved computer this device has downloaded from over USB, with that USB
/// connection chosen; otherwise the Dive Computers section of Transfer, where
/// the diver picks one of several or adds a new computer.
///
/// A cable carries no identity of the computer on its other end (the same
/// FTDI cable serves many models), so only a single candidate is opened
/// directly. [connections] are keyed by computer id, as
/// `allDiveComputerConnectionsProvider` gives them.
String diveCableImportLocation({
  required List<DiveComputer> computers,
  required Map<String, List<DiveComputerConnection>> connections,
}) {
  final candidates = <({DiveComputer computer, DiveComputerConnection usb})>[];
  for (final computer in computers) {
    final usb = _usbConnectionHere(connections[computer.id] ?? const []);
    if (usb != null) candidates.add((computer: computer, usb: usb));
  }
  if (candidates.length != 1) return diveCableImportFallbackLocation;
  final only = candidates.single;
  final query = Uri(queryParameters: {'connection': only.usb.id}).query;
  return '/dive-computers/${only.computer.id}/download?$query';
}

/// The USB connection this device has used for a computer, the most
/// recently used one when there are several.
DiveComputerConnection? _usbConnectionHere(
  List<DiveComputerConnection> connections,
) {
  DiveComputerConnection? best;
  for (final c in connections) {
    if (c.kind != DiveComputerConnectionKind.usb || !c.reachableHere) continue;
    if (best == null || _usedLater(c, best)) best = c;
  }
  return best;
}

bool _usedLater(DiveComputerConnection a, DiveComputerConnection b) {
  final aAt = a.localLastUsedAt ?? a.lastUsedAt;
  final bAt = b.localLastUsedAt ?? b.lastUsedAt;
  return aAt.isAfter(bAt);
}
