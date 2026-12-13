import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_computer/domain/entities/dive_computer_connection.dart';
import 'package:submersion/features/dive_computer/domain/services/dive_cable_known_computer.dart';
import 'package:submersion/features/dive_computer/presentation/providers/dive_computer_connection_providers.dart';
import 'package:submersion/features/dive_computer/presentation/navigation/dive_computer_location.dart';
import 'package:submersion/features/dive_computer/presentation/providers/download_providers.dart';
import 'package:submersion/features/dive_computer/presentation/services/dive_cable_attach_source.dart';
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
  if (container.read(isDownloadingProvider) ||
      container.read(importJobProvider).isRunning) {
    _log.info('Cable $cable plugged in during a download; staying put');
    return;
  }
  if (isDiveComputerTransferLocation(
    router.routeInformationProvider.value.uri,
  )) {
    return;
  }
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
  );
  if (computer == null) {
    _log.info('Cable $cable plugged in; opening the Dive Computers section');
    router.go(diveCableImportFallbackLocation);
    return;
  }
  final location = diveComputerLocation(computer);
  if (router.routeInformationProvider.value.uri.path == location) return;
  _log.info('Cable $cable plugged in; opening computer ${computer.id}');
  // A sub-page: back returns to wherever the diver was.
  router.push(location);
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
