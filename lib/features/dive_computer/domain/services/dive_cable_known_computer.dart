import 'package:submersion/features/dive_computer/domain/entities/dive_computer_connection.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';

/// Where the app opens when a dive computer download cable is plugged in
/// (issue #5689).
const diveCableImportFallbackLocation = '/transfer?selected=computers';

/// The saved computer a plugged-in download cable most likely belongs to:
/// the one computer this device has downloaded from over USB that the cable
/// can serve. Null when there is none, or several, so the diver picks one in
/// the Dive Computers section of Transfer.
///
/// A stock bridge chip carries no identity of the computer on its other end
/// (the same FTDI cable serves many makers), so only a single candidate
/// counts. A cable with reprogrammed ids ([vendorId], [productId]) names its
/// makers, and a computer of another maker is no candidate for it.
/// [connections] are keyed by computer id, as
/// `allDiveComputerConnectionsProvider` gives them.
DiveComputer? diveCableKnownComputer({
  required List<DiveComputer> computers,
  required Map<String, List<DiveComputerConnection>> connections,
  int? vendorId,
  int? productId,
}) {
  final makers = vendorId == null || productId == null
      ? null
      : diveCableMakers(vendorId, productId);
  final candidates = [
    for (final computer in computers)
      if (_usbConnectionHere(connections[computer.id] ?? const []) != null &&
          _cableServes(makers, computer))
        computer,
  ];
  return candidates.length == 1 ? candidates.single : null;
}

/// The makers whose computers a dive cable with reprogrammed ids serves
/// (the cables in the plugin's DiveCableIds.kt); null for a stock bridge
/// chip, which serves any. Each set is the vendors libdivecomputer's
/// descriptor table lists for the families the cable serves, written as
/// [_cableServes] normalises a manufacturer (letters only, lower case): the
/// Oceanic cable serves every computer Pelagic built, the Seiko cables the
/// Mares Nemo and Cressi Edy families (Tusa IQ-700) and the Zeagle N2iTiON3
/// family (Apeks Quantum X, Dive Rite NiTek Trio, Scubapro XTender 5).
Set<String>? diveCableMakers(int vendorId, int productId) =>
    switch ((vendorId, productId)) {
      (0x0403, 0xF460) => const {
        'oceanic',
        'aeris',
        'sherwood',
        'hollis',
        'genesis',
        'tusa',
        'aqualung',
        'apeks',
        'beuchat',
        'seemann',
        'subgear',
        'scubapro',
      },
      (0x0403, 0xF680) => const {'suunto'},
      (0x0403, 0x87D0) => const {'cressi'},
      (0x04B8, 0x0521) => const {'mares', 'cressi', 'tusa'},
      (0x04B8, 0x0522) => const {'zeagle', 'apeks', 'diverite', 'scubapro'},
      (0xFFFF, 0x0005) => const {'mares'},
      _ => null,
    };

/// Whether a cable of [makers] can serve [computer]: any cable when the
/// makers or the computer's manufacturer are unknown.
bool _cableServes(Set<String>? makers, DiveComputer computer) {
  if (makers == null) return true;
  final manufacturer = computer.manufacturer?.toLowerCase().replaceAll(
    RegExp(r'[^a-z]'),
    '',
  );
  if (manufacturer == null || manufacturer.isEmpty) return true;
  return makers.any(manufacturer.contains);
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
