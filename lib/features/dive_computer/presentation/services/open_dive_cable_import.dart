import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_computer/domain/entities/dive_computer_connection.dart';
import 'package:submersion/features/dive_computer/domain/services/dive_cable_known_computer.dart';
import 'package:submersion/features/dive_computer/presentation/providers/dive_computer_connection_providers.dart';
import 'package:submersion/features/dive_computer/presentation/navigation/dive_computer_location.dart';
import 'package:submersion/features/dive_computer/presentation/providers/download_providers.dart';
import 'package:submersion/features/dive_computer/presentation/services/dive_cable_attach_source.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/features/import_wizard/presentation/providers/import_job_provider.dart';

final _log = LoggerService.forClass(AttachedDiveCable);

/// Opens the import screen for a download cable that was just plugged in
/// (issue #5689): the page of the computer it most likely belongs to (see
/// [diveCableKnownComputer]), where the diver starts the download, or else
/// the Dive Computers section of Transfer. Nothing starts on its own.
///
/// A download or an import already under way keeps its screen: the cable is
/// most likely the one it is using, replugged.
Future<void> openDiveCableImport({
  required ProviderContainer container,
  required GoRouter router,
  required AttachedDiveCable cable,
}) async {
  // Asked again after the reads below: a download started meanwhile keeps
  // its screen too.
  bool busy() {
    if (!container.read(isDownloadingProvider) &&
        !container.read(importJobProvider).isRunning) {
      return false;
    }
    _log.info('Cable $cable plugged in during a download; staying put');
    return true;
  }

  if (busy()) return;
  // The page on screen, pushed pages included: the route information
  // provider reports only the page under them (go_router reflects pushes in
  // it only with optionURLReflectsImperativeAPIs, which the app leaves off).
  // An error page has no matches, and router.state would throw on it.
  Uri current() {
    final configuration = router.routerDelegate.currentConfiguration;
    return configuration.isEmpty ? configuration.uri : router.state.uri;
  }

  if (isDiveComputerTransferLocation(current())) return;
  final computers = await container.read(allDiveComputersProvider.future);
  Map<String, List<DiveComputerConnection>> connections;
  try {
    connections = await container.read(
      allDiveComputerConnectionsProvider.future,
    );
  } catch (e, stackTrace) {
    // Without them no computer is known to use USB here: the section opens.
    _log.warning(
      'Dive computer connections could not be read',
      error: e,
      stackTrace: stackTrace,
    );
    connections = const {};
  }
  final computer = diveCableKnownComputer(
    computers: computers,
    connections: connections,
    vendorId: cable.vendorId,
    productId: cable.productId,
  );
  if (busy()) return;
  final destination = diveCableDestination(
    current: current(),
    computers: computers,
    known: computer,
  );
  if (destination == null) {
    _log.info('Cable $cable plugged in; this page already serves it');
    return;
  }
  if (computer == null) {
    _log.info('Cable $cable plugged in; opening the Dive Computers section');
    router.go(destination);
    return;
  }
  _log.info('Cable $cable plugged in; opening computer ${computer.id}');
  // A sub-page: back returns to wherever the diver was.
  router.push(destination);
}

/// Where a plugged-in cable leads from [current]: the [known] computer's
/// page, or the Dive Computers section of Transfer when none is known. Null
/// to stay: the page is already that one, is one of the diver's computers
/// (with several to choose from, the diver chose), or is an import wizard
/// whose progress leaving would drop.
String? diveCableDestination({
  required Uri current,
  required List<DiveComputer> computers,
  required DiveComputer? known,
}) {
  if (isDiveComputerTransferLocation(current)) return null;
  if (current.path.startsWith('/transfer/')) return null;
  if (known != null) {
    return isDiveComputerPage(current, known)
        ? null
        : diveComputerLocation(known);
  }
  if (computers.any((c) => isDiveComputerPage(current, c))) return null;
  return diveCableImportFallbackLocation;
}

/// Whether [uri] shows [computer]'s page: its Equipment item, on a phone
/// (`/equipment/<item>`) or in the master-detail layout of a wider screen
/// (`/equipment?selected=<item>`), or the computer route that forwards there.
bool isDiveComputerPage(Uri uri, DiveComputer computer) {
  final path = uri.path;
  if (path == '/dive-computers/${computer.id}') return true;
  final item = computer.equipmentId;
  if (item == null) return false;
  return path == '/equipment/$item' ||
      (path == '/equipment' && uri.queryParameters['selected'] == item);
}

/// Whether [uri] is already a page a plugged-in cable would lead to, or one
/// that is using a dive computer: the discovery wizard and download pages.
bool isDiveComputerTransferLocation(Uri uri) {
  final path = uri.path;
  if (path == '/dive-computers/discover') return true;
  if (path.startsWith('/dive-computers/') && path.endsWith('/download')) {
    return true;
  }
  return path == '/transfer' && uri.queryParameters['selected'] == 'computers';
}
