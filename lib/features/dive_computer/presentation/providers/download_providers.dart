import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/core/database/computer_serial_identity.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/screen_awake.dart';

import 'package:submersion/features/dive_computer/data/services/reparse_owner_settings.dart';
import 'package:submersion/features/dive_computer/domain/services/reported_model_relabel.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_computer/data/services/dive_import_service.dart';
import 'package:submersion/features/dive_computer/data/services/parsed_dive_mapper.dart';
import 'package:submersion/features/dive_computer/domain/entities/clock_sync.dart';
import 'package:submersion/features/dive_computer/domain/entities/device_model.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_computer/domain/services/first_sync_cutoff.dart';
import 'package:submersion/features/dive_computer/presentation/providers/clock_sync_providers.dart';
import 'package:submersion/features/dive_computer/presentation/providers/discovery_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/features/tank_presets/domain/services/default_tank_preset_resolver.dart';
import 'package:submersion/features/tank_presets/presentation/providers/tank_preset_providers.dart';
import 'package:submersion/features/transmitters/presentation/providers/transmitter_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';
import 'package:submersion/features/firmware/presentation/providers/firmware_recorder_provider.dart';
import 'package:submersion/features/dive_computer/presentation/providers/sidemount_stand_in_providers.dart';

/// Provider for the dive computer repository.
final diveComputerRepositoryProvider = Provider<DiveComputerRepository>((ref) {
  return DiveComputerRepository();
});

/// Provider for the dive import service.
final diveImportServiceProvider = Provider<DiveImportService>((ref) {
  final repository = ref.watch(diveComputerRepositoryProvider);
  final diveRepository = ref.watch(diveRepositoryProvider);
  return DiveImportService(
    repository: repository,
    diveRepository: diveRepository,
    // Read at import time, not provider build time, so a toggle flipped in
    // Settings applies to the very next download (issue #386).
    defaultTankPresetForImports: (diverId) =>
        loadDefaultTankPresetForDownloads(ref, diverId: diverId),
    transmitterMatcherForImports: (diverId) =>
        loadTransmitterMatcher(ref, diverId: diverId),
    omitUnusedOcGasesForImports: (diverId) =>
        loadOmitUnusedOcGasesForDownloads(ref, diverId: diverId),
    trimTankPressureAtSurfacingForImports: (diverId) =>
        loadTrimTankPressureAtSurfacingForDownloads(ref, diverId: diverId),
    tripForImports: ref.watch(importTripResolverProvider),
    standInStoredFix: (computerId, diveId, setting) => ref
        .read(sidemountStandInSweepProvider)
        .applyToDive(computerId, diveId, setting),
  );
});

/// The trip lookup a new imported dive is placed by (issue #3022), shared by
/// the dive computer download and the HealthKit import so both place a dive
/// the way [loadTripIdForDownload] does. Each call reads the trips afresh.
final importTripResolverProvider = Provider<ImportTripResolver>((ref) {
  return (diveStart, diverId) =>
      loadTripIdForDownload(ref, diveStart, diverId: diverId);
});

/// The id of the trip whose dates cover a downloaded dive starting at
/// [diveStart] (issue #3022), as a dive imported from a file joins one
/// (#2743), or null when none does.
///
/// Looked up among the trips the diver the download is filed under can see:
/// [diverId], or the active diver for null, empty or the active diver's own
/// id, read the same way as [loadDefaultTankPresetForDownloads]. The day is
/// compared, not the instant, by `TripRepository.findTripForDate`, and when
/// trips overlap the one that started last wins, the trip the dive editor
/// would suggest.
///
/// The day is read from the UTC components of [diveStart], as
/// `tripForDiveDate` does for a file import: the dive row stores the
/// instant and shows those components, so a start that arrives local-flagged
/// still joins the trip of the day the logbook shows it on.
@visibleForTesting
Future<String?> loadTripIdForDownload(
  Ref ref,
  DateTime diveStart, {
  String? diverId,
}) async {
  final owner = _isOtherDiver(ref, diverId)
      ? diverId
      : await ref.read(validatedCurrentDiverIdProvider.future);
  final trip = await ref
      .read(tripRepositoryProvider)
      .findTripForDate(diveStart.toUtc(), diverId: owner);
  return trip?.id;
}

const _loaderLog = LoggerService('DefaultTankPresetForDownloads');

/// The default tank preset to fill downloaded cylinders with, or null when
/// the diver has not opted in ("Also apply to imported dives" off) or the
/// configured preset no longer exists.
///
/// [diverId] names the diver the dives are imported for (issue #2050); null,
/// empty or the active diver reads the live settings, and another diver reads
/// their saved settings (the defaults when they have none, and no preset when
/// they cannot be read: a download must not fail over a cylinder default).
///
/// [ignoreImportOptIn] resolves the preset whatever the opt-in says: a
/// re-parse uses it to recognise a cylinder an earlier download filled from
/// the preset (issue #3668).
@visibleForTesting
Future<TankPresetEntity?> loadDefaultTankPresetForDownloads(
  Ref ref, {
  String? diverId,
  bool ignoreImportOptIn = false,
}) async {
  final otherDiver = _isOtherDiver(ref, diverId);
  final settings = await _importSettingsFor(
    ref,
    diverId,
    fallbackNote: 'importing without a default tank',
  );
  if (settings == null) return null;
  if (!ignoreImportOptIn && !settings.applyDefaultTankToImports) return null;
  final resolver = DefaultTankPresetResolver(
    repository: ref.read(tankPresetRepositoryProvider),
  );
  // The preset is looked up among the same diver's own presets as the
  // settings that name it (#3593), so another diver's download gets their
  // cylinder, not the active diver's preset of the same name (#2050).
  return resolver.resolve(
    settings.defaultTankPreset,
    diverId: otherDiver
        ? diverId
        : await ref.read(validatedCurrentDiverIdProvider.future),
  );
}

/// The active diver's default tank preset whatever the import opt-in says, for
/// a re-parse to recognise a cylinder an earlier download filled from it
/// (issue #3668).
Future<TankPresetEntity?> loadDefaultTankPresetForCleanup(Ref ref) =>
    loadDefaultTankPresetForDownloads(ref, ignoreImportOptIn: true);

/// The settings a re-parse applies to a dive of [diverId], each read the way
/// a download reads it for the diver it imports for, so a re-parse from a
/// shared computer's page applies each dive owner's settings rather than the
/// active diver's.
Future<ReparseOwnerSettings> loadReparseOwnerSettings(
  Ref ref,
  String? diverId,
) async => ReparseOwnerSettings(
  trimTankPressureAtSurfacing:
      await loadTrimTankPressureAtSurfacingForDownloads(ref, diverId: diverId),
  omitUnusedOcGases: await loadOmitUnusedOcGasesForDownloads(
    ref,
    diverId: diverId,
  ),
  cleanupTankPresetLoader: () => loadDefaultTankPresetForDownloads(
    ref,
    diverId: diverId,
    ignoreImportOptIn: true,
  ),
  defaultTankPresetLoader: () =>
      loadDefaultTankPresetForDownloads(ref, diverId: diverId),
  transmitterMatcherLoader: () => loadTransmitterMatcher(ref, diverId: diverId),
);

/// Whether a rebreather download leaves out unused open-circuit gases (issue
/// #3668), from the settings of the diver the dives are imported for, read the
/// same way as [loadDefaultTankPresetForDownloads]. Off when another diver's
/// settings cannot be read: a download must not drop a cylinder on a guess.
@visibleForTesting
Future<bool> loadOmitUnusedOcGasesForDownloads(
  Ref ref, {
  String? diverId,
}) async {
  final settings = await _importSettingsFor(
    ref,
    diverId,
    fallbackNote: 'importing every gas',
  );
  return settings?.omitUnusedOcGases ?? false;
}

/// Whether an imported cylinder's end pressure, where it is derived from the
/// cylinder's pressure series, is read at surfacing (issue #5000): the "Tank
/// pressure at surfacing" setting of the diver the dives are imported for,
/// read the same way as [loadDefaultTankPresetForDownloads]. On, the
/// setting's default, when another diver's settings cannot be read.
@visibleForTesting
Future<bool> loadTrimTankPressureAtSurfacingForDownloads(
  Ref ref, {
  String? diverId,
}) async {
  final settings = await _importSettingsFor(
    ref,
    diverId,
    fallbackNote: 'reading end pressures at surfacing',
  );
  return settings?.trimTankPressureAtSurfacing ?? true;
}

/// Whether [diverId] names a diver other than the active one (issue #2050).
bool _isOtherDiver(Ref ref, String? diverId) =>
    diverId != null &&
    diverId.isNotEmpty &&
    diverId != ref.read(currentDiverIdProvider);

/// The settings of the diver dives are imported for: the live settings for
/// null, empty or the active diver, another diver's saved settings (the
/// defaults when they have none), or null when those cannot be read.
Future<AppSettings?> _importSettingsFor(
  Ref ref,
  String? diverId, {
  required String fallbackNote,
}) async {
  if (!_isOtherDiver(ref, diverId)) return ref.read(settingsProvider);
  try {
    return await ref
            .read(diverSettingsRepositoryProvider)
            .getSettingsForDiver(diverId!) ??
        const AppSettings();
  } catch (e, stackTrace) {
    _loaderLog.error(
      'Could not read the settings of $diverId; $fallbackNote',
      error: e,
      stackTrace: stackTrace,
    );
    return null;
  }
}

/// Stream provider for download events from the service.
final downloadEventsProvider = StreamProvider<pigeon.DownloadEvent>((ref) {
  final service = ref.watch(diveComputerServiceProvider);
  return service.downloadEvents;
});

/// State for the download process.
///
/// Tracks download phase, progress, downloaded dives, and device metadata.
/// Import/consolidation logic is handled by the unified import wizard via
/// [DiveComputerAdapter].
class DownloadState {
  final DownloadPhase phase;
  final DownloadProgress? progress;
  final List<DownloadedDive> downloadedDives;
  final String? errorMessage;
  final String? errorCode;
  final bool newDivesOnly;
  final String? serialNumber;
  final String? firmwareVersion;
  final DateTime? sinceCutoff;

  /// Outcome of the clock sync that ran after this download (issue #1216).
  /// Null until a completion event arrives; [ClockSyncStatus.notRequested]
  /// when the download completed without asking for one.
  final ClockSyncStatus? clockSyncStatus;

  /// The libdivecomputer product and model code the device reported about
  /// itself during this download, when they differ from the ones it was
  /// scanned as (issue #422). Null until a completion event carries them.
  final String? reportedProduct;
  final int? reportedModel;

  const DownloadState({
    this.phase = DownloadPhase.initializing,
    this.progress,
    this.downloadedDives = const [],
    this.errorMessage,
    this.errorCode,
    this.newDivesOnly = true,
    this.serialNumber,
    this.firmwareVersion,
    this.sinceCutoff,
    this.clockSyncStatus,
    this.reportedProduct,
    this.reportedModel,
  });

  DownloadState copyWith({
    DownloadPhase? phase,
    DownloadProgress? progress,
    List<DownloadedDive>? downloadedDives,
    String? errorMessage,
    String? errorCode,
    bool? newDivesOnly,
    String? serialNumber,
    String? firmwareVersion,
    DateTime? sinceCutoff,
    ClockSyncStatus? clockSyncStatus,
    String? reportedProduct,
    int? reportedModel,
    bool clearError = false,
    bool clearClockSyncStatus = false,
    bool clearReportedDevice = false,
  }) {
    return DownloadState(
      phase: phase ?? this.phase,
      progress: progress ?? this.progress,
      downloadedDives: downloadedDives ?? this.downloadedDives,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
      newDivesOnly: newDivesOnly ?? this.newDivesOnly,
      serialNumber: serialNumber ?? this.serialNumber,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
      sinceCutoff: sinceCutoff ?? this.sinceCutoff,
      clockSyncStatus: clearClockSyncStatus
          ? null
          : (clockSyncStatus ?? this.clockSyncStatus),
      reportedProduct: clearReportedDevice
          ? null
          : (reportedProduct ?? this.reportedProduct),
      reportedModel: clearReportedDevice
          ? null
          : (reportedModel ?? this.reportedModel),
    );
  }

  /// Whether download is in progress.
  bool get isDownloading =>
      phase == DownloadPhase.connecting ||
      phase == DownloadPhase.downloading ||
      phase == DownloadPhase.enumerating ||
      phase == DownloadPhase.pinRequired;

  /// Whether download completed successfully.
  bool get isComplete => phase == DownloadPhase.complete;

  /// Whether download was cancelled.
  bool get isCancelled => phase == DownloadPhase.cancelled;

  /// Whether there was an error.
  bool get hasError => phase == DownloadPhase.error || errorMessage != null;
}

/// Notifier for managing the download process.
///
/// Uses DiveComputerService to start downloads via libdivecomputer's
/// native platform backends. Listens to downloadEvents stream for
/// progress, dives, completion, and errors.
///
/// When a [DiveComputer] is provided to [startDownload], the notifier
/// persists device info (serial number, firmware version) on the computer
/// record when the download completes. Import and consolidation are handled
/// by the unified import wizard via [DiveComputerAdapter].
class DownloadNotifier extends StateNotifier<DownloadState> {
  static final LoggerService _log = LoggerService.forClass(DownloadNotifier);

  final pigeon.DiveComputerService _service;
  final DiveComputerRepository _repository;
  StreamSubscription<pigeon.DownloadEvent>? _downloadSubscription;

  /// Held for the length of a download so the idle timer cannot lock the
  /// screen and suspend the transfer mid-dive (issue #1646). Taken in
  /// [startDownload]; released on every path that ends the download, and in
  /// [dispose] as a backstop. Null when no download is running.
  ScreenAwakeHold? _screenAwake;

  // Stored for device info persistence after download completes.
  DiveComputer? _computer;
  DiscoveredDevice? _device;

  /// Reads the diver's surfacing-pressure preference at the moment a dive
  /// arrives (issue #1092). A getter rather than a value so a settings change
  /// never has to tear down a notifier with a download in flight; null means
  /// the default, on.
  final bool Function()? _trimTankPressureAtSurfacing;

  /// Whether a download should set the computer's clock afterwards, given
  /// the saved computer's id (null for a device not saved yet). A callback
  /// rather than a value so a switch flipped between downloads applies to
  /// the next one without rebuilding the notifier. Null means never
  /// (issue #1216).
  final bool Function(String? computerId)? _resolveClockSync;
  final FirmwareReport? _reportFirmware;

  DownloadNotifier({
    required pigeon.DiveComputerService service,
    required DiveComputerRepository repository,
    bool Function()? trimTankPressureAtSurfacing,
    bool Function(String? computerId)? resolveClockSync,
    FirmwareReport? reportFirmware,
  }) : _service = service,
       _repository = repository,
       _trimTankPressureAtSurfacing = trimTankPressureAtSurfacing,
       _resolveClockSync = resolveClockSync,
       _reportFirmware = reportFirmware,
       super(const DownloadState());

  /// Set whether to download new dives only.
  void setNewDivesOnly(bool value) {
    state = state.copyWith(newDivesOnly: value);
  }

  /// Set the first-sync cutoff. Dives at or before this time are excluded
  /// from the download for backends that support the timestamp floor.
  /// Cleared by [reset]; must be set after reset and before [startDownload],
  /// like the forceFullDownload flag.
  void setSinceCutoff(DateTime? value) {
    state = state.copyWith(sinceCutoff: value);
  }

  /// Start downloading dives from the selected device.
  ///
  /// When [computer] is provided, the notifier persists device info
  /// (serial number, firmware version) on the computer record when the
  /// download completes.
  Future<void> startDownload(
    DiscoveredDevice device, {
    DiveComputer? computer,
  }) async {
    DemoModeGate.instance.ensureNotDemo(DemoSealedFeature.diveComputerDownload);
    _computer = computer;
    _device = device;

    // Hold the screen awake for the whole transfer. If startDownload runs
    // again while a hold is already active, reuse it rather than stacking a
    // second one; each terminal path clears the field so the next run
    // acquires a fresh hold.
    _screenAwake ??= ScreenAwake.acquire();

    try {
      state = state.copyWith(
        phase: DownloadPhase.connecting,
        clearError: true,
        clearClockSyncStatus: true,
        downloadedDives: [],
        progress: DownloadProgress.connecting(),
      );

      _downloadSubscription?.cancel();
      _downloadSubscription = _service.downloadEvents.listen(_onDownloadEvent);

      // Determine fingerprint for incremental download. A stored fingerprint
      // (from a completed prior download) always wins. With none stored, a
      // first-sync cutoff is synthesized into a timestamp-floor fingerprint
      // for Shearwater petrel-family devices (the fork treats an unmatched
      // fingerprint as a timestamp floor; other backends never receive a
      // synthesized value).
      String? fingerprint;
      if (state.newDivesOnly) {
        fingerprint = _computer?.lastDiveFingerprint;
        final cutoff = state.sinceCutoff;
        final model = device.recognizedModel;
        if (fingerprint == null &&
            cutoff != null &&
            supportsTimestampFingerprintFloor(
              vendor: model?.manufacturer,
              product: model?.model,
            )) {
          fingerprint = synthesizeShearwaterFingerprint(cutoff);
        }
      }

      final syncClock = _resolveClockSync?.call(computer?.id) ?? false;
      await _service.startDownload(
        device.toPigeon(),
        fingerprint: fingerprint,
        syncClock: syncClock,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Download failed',
        category: LogCategory.libdc,
        error: e,
        stackTrace: stackTrace,
      );
      // Cancel the event subscription so stray events from the native side
      // cannot mutate state after a synchronous start failure.
      _downloadSubscription?.cancel();
      _downloadSubscription = null;
      _releaseScreenAwake();
      state = state.copyWith(
        phase: DownloadPhase.error,
        errorMessage: 'Download failed: $e',
      );
    }
  }

  void _onDownloadEvent(pigeon.DownloadEvent event) {
    switch (event) {
      case pigeon.DownloadProgressEvent(:final progress):
        state = state.copyWith(
          phase: DownloadPhase.downloading,
          progress: DownloadProgress.downloading(
            progress.current,
            progress.total,
          ),
        );
      case pigeon.PinCodeRequestEvent():
        state = state.copyWith(phase: DownloadPhase.pinRequired);
      case pigeon.DiveDownloadedEvent(:final dive):
        final downloaded = parsedDiveToDownloaded(
          dive,
          trimAtSurfacing: _trimTankPressureAtSurfacing?.call() ?? true,
          // The same vendor the native download was started with.
          vendor: _device?.recognizedModel?.manufacturer,
        );
        state = state.copyWith(
          downloadedDives: [...state.downloadedDives, downloaded],
        );
      case pigeon.DownloadCompleteEvent(
        :final totalDives,
        :final serialNumber,
        :final firmwareVersion,
        :final clockSyncStatus,
        :final reportedProduct,
        :final reportedModel,
      ):
        // libdivecomputer reports a Shearwater serial in decimal; store the
        // hex the computer itself shows (issue #3106). Everything downstream
        // (the computer record, the dive snapshot, the data source) reads it
        // from here.
        // The saved computer names the family when the device descriptor
        // did not match and the download reported no product.
        final model = _device?.recognizedModel;
        final canonicalSerial = canonicalDownloadedSerial(
          vendor: model?.manufacturer ?? _computer?.manufacturer,
          product: reportedProduct ?? model?.model ?? _computer?.model,
          serial: serialNumber,
        );
        state = state.copyWith(
          phase: DownloadPhase.complete,
          progress: DownloadProgress.complete(totalDives),
          serialNumber: canonicalSerial,
          firmwareVersion: firmwareVersion,
          clockSyncStatus: ClockSyncStatus.fromWireName(clockSyncStatus),
          reportedProduct: reportedProduct,
          reportedModel: reportedModel,
          // Each completion describes its own download: one that reported
          // nothing must not inherit an earlier one's model (issue #422).
          clearReportedDevice: reportedProduct == null,
        );
        _downloadSubscription?.cancel();
        _downloadSubscription = null;
        _releaseScreenAwake();
        // Persist device info on the computer record.
        _persistDeviceInfo(canonicalSerial, firmwareVersion, reportedProduct);
      case pigeon.DownloadErrorEvent(:final error):
        _log.error(
          'Download failed (${error.code}): ${error.message}',
          category: LogCategory.libdc,
        );
        state = state.copyWith(
          phase: DownloadPhase.error,
          errorMessage: error.message,
          errorCode: error.code,
        );
        _downloadSubscription?.cancel();
        _downloadSubscription = null;
        _releaseScreenAwake();
    }
  }

  /// Persist device info (serial number, firmware version) and the Bluetooth
  /// address the download actually used on the computer record after a
  /// successful download.
  ///
  /// The saved-computer flow may have picked the device by make and model
  /// alone (issue #1423), so a reported serial that disagrees with the stored
  /// one means another physical computer answered. Nothing from that unit
  /// belongs on this record: not its serial, firmware, or address.
  ///
  /// A device that named a different model than the one it was saved as is
  /// relabeled to it (issue #422), keeping a name the diver chose.
  Future<void> _persistDeviceInfo(
    String? reportedSerialNumber,
    String? reportedFirmwareVersion,
    String? reportedProduct,
  ) async {
    final computer = _computer;
    if (computer == null) return;

    // A backend that reports '' rather than null must not blank out values
    // stored by an earlier download.
    final serialNumber = _nonBlank(reportedSerialNumber);
    final firmwareVersion = _nonBlank(reportedFirmwareVersion);
    final storedSerial = _nonBlank(computer.serialNumber);
    if (storedSerial != null &&
        serialNumber != null &&
        !computerSerialsMatch(
          storedSerial,
          serialNumber,
          shearwater: shearwaterPair(
            manufacturerA: computer.manufacturer,
            modelA: computer.model,
            manufacturerB: _device?.recognizedModel?.manufacturer,
            modelB: _device?.recognizedModel?.model,
          ),
        )) {
      _log.warning(
        'Downloaded from ${_device?.name} (${_device?.address}) with serial '
        '$serialNumber, but ${computer.displayName} is serial $storedSerial; '
        'leaving its record untouched',
        category: LogCategory.bluetooth,
      );
      return;
    }

    try {
      final relabeled = relabelToReportedProduct(computer, reportedProduct);
      final address = _addressToRebind(computer);
      if (serialNumber == null &&
          firmwareVersion == null &&
          address == null &&
          identical(relabeled, computer)) {
        return;
      }
      // A digits-only report that matches a stored hex serial (the other
      // Shearwater radix) leaves the hex: rewriting it would churn the
      // synced value between the two spellings.
      final keepStored =
          storedSerial != null &&
          serialNumber != null &&
          isAllDigitsSerial(serialNumber) &&
          !isAllDigitsSerial(storedSerial);
      final updated = relabeled.copyWith(
        serialNumber: keepStored
            ? storedSerial
            : serialNumber ?? computer.serialNumber,
        firmwareVersion: firmwareVersion ?? computer.firmwareVersion,
        bluetoothAddress: address ?? computer.bluetoothAddress,
      );
      await _repository.updateComputer(updated);
      // Nothing awaits this method: it is fired from the completion event so
      // the UI is not held behind a write. A startDownload for another
      // computer can therefore land while the write is in flight, and
      // refreshing the field unconditionally would point it back at this
      // record, leaving the newer download to persist its serial and address
      // onto the wrong one. Only the call that still owns the field may
      // refresh it.
      if (identical(_computer, computer)) _computer = updated;
      // Firmware history (issue #5104), after the registration's own update,
      // which a failure here (logged below) never undoes.
      final report = _reportFirmware;
      if (report != null &&
          firmwareVersion != null &&
          updated.equipmentId != null) {
        await report(updated, firmwareVersion, computer.firmwareVersion);
      }
    } catch (e, stackTrace) {
      _log.error(
        'Device info persist failed for ${computer.displayName}',
        category: LogCategory.database,
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  static String? _nonBlank(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  /// The address to store for [computer] after downloading from [_device],
  /// or null when the stored one should stay.
  ///
  /// A stored Bluetooth address is host-local and can go stale (issue #1423:
  /// iOS mints a new CoreBluetooth identifier when the computer rotates its
  /// address), so a completed download is the moment to remember the address
  /// that worked. The caller has already confirmed the serial, or has none to
  /// compare.
  String? _addressToRebind(DiveComputer computer) {
    final device = _device;
    if (device == null) return null;
    final isBluetooth =
        device.connectionType == DeviceConnectionType.ble ||
        device.connectionType == DeviceConnectionType.bluetoothClassic;
    if (!isBluetooth) return null;

    final stored = computer.bluetoothAddress;
    if (stored != null && bluetoothAddressesMatch(stored, device.address)) {
      return null;
    }

    _log.info(
      'Rebinding ${computer.displayName} from address $stored to '
      '${device.address}',
      category: LogCategory.bluetooth,
    );
    return device.address;
  }

  /// Submit a PIN code for BLE authentication.
  ///
  /// Transitions back to connecting phase while the PIN is verified.
  Future<void> submitPinCode(String pin) async {
    state = state.copyWith(phase: DownloadPhase.connecting);
    await _service.submitPinCode(pin);
  }

  /// Cancel the current download.
  Future<void> cancelDownload() async {
    _downloadSubscription?.cancel();
    _downloadSubscription = null;
    // Keep the screen-awake hold through the platform round trip -- the UI is
    // still on the download screen until it returns -- but release it in a
    // finally so a throwing cancel can't strand the hold.
    try {
      await _service.cancelDownload();
      state = state.copyWith(phase: DownloadPhase.cancelled);
    } finally {
      _releaseScreenAwake();
    }
  }

  /// Reset the download state.
  void reset() {
    _downloadSubscription?.cancel();
    _downloadSubscription = null;
    _releaseScreenAwake();
    state = const DownloadState();
  }

  /// Drops the screen-awake hold if one is held. Idempotent, so every path
  /// that ends a download can call it without tracking which fired first.
  void _releaseScreenAwake() {
    _screenAwake?.release();
    _screenAwake = null;
  }

  @override
  void dispose() {
    _downloadSubscription?.cancel();
    _releaseScreenAwake();
    super.dispose();
  }
}

/// Provider for the download notifier.
final downloadNotifierProvider =
    StateNotifierProvider<DownloadNotifier, DownloadState>((ref) {
      final service = ref.watch(diveComputerServiceProvider);
      final repository = ref.watch(diveComputerRepositoryProvider);

      return DownloadNotifier(
        service: service,
        repository: repository,
        trimTankPressureAtSurfacing: () =>
            ref.read(settingsProvider).trimTankPressureAtSurfacing,
        // Read at download time, not provider build time, so a switch flipped
        // on the computers list applies to the very next download.
        resolveClockSync: (computerId) =>
            ref.read(clockSyncSettingsNotifierProvider).resolve(computerId),
        // Firmware history for a reported version (issue #5104).
        reportFirmware: ref.read(firmwareReportProvider),
      );
    });

/// Provider for checking if a download is in progress.
final isDownloadingProvider = Provider<bool>((ref) {
  final state = ref.watch(downloadNotifierProvider);
  return state.isDownloading;
});

/// Provider for the current download progress percentage.
final downloadPercentageProvider = Provider<double>((ref) {
  final state = ref.watch(downloadNotifierProvider);
  return state.progress?.percentage ?? 0.0;
});

/// Provider for dive IDs imported from a specific computer.
final computerDiveIdsProvider = FutureProvider.family<List<String>, String>((
  ref,
  computerId,
) async {
  final repository = ref.watch(diveComputerRepositoryProvider);
  // The dive DETAIL tick, not the computers tick: this query reads `dives` and
  // `dive_data_sources`, so the id list goes stale when a dive is deleted or a
  // download attributes a new source to one -- neither of which writes the
  // `dive_computers` registry the repository owns.
  ref.invalidateSelfWhen(
    ref.watch(diveRepositoryProvider).watchDiveDetailChanges(),
  );
  return repository.getDiveIdsForComputer(computerId);
});

/// Default first-sync cutoff: the newest dive in [diverId]'s log, the profile
/// the download is expected to go to (issue #2050).
///
/// Null when there is no such diver or the log is empty (no cutoff
/// prompt is shown then).
///
/// `autoDispose`: this is only ever watched by `DcAdapterDownloadStep` while
/// the cutoff prompt could apply, and only for as long as that step widget
/// stays mounted. Without `autoDispose` a plain `FutureProvider` caches its
/// first resolved value (e.g. `null` from an empty log) for the app's
/// lifetime, so a later cutoff-eligible reconnect (after an intervening file
/// import populates the log) would never re-fetch and the prompt would stay
/// stuck showing stale data until app restart. `autoDispose` tears the
/// provider down once its last listener unmounts, so the next watch always
/// re-fetches. The download step watches it continuously while it's on
/// screen, so there's no risk of a mid-session refetch under an active
/// listener.
// no-tick: autoDispose, and it seeds a DEFAULT the user then edits. It is
// re-fetched every time the step mounts, so a stale value cannot render; a tick
// would instead move the default under the user mid-download, since the
// download itself writes the dives this reads.
final firstSyncCutoffDefaultProvider = FutureProvider.autoDispose
    .family<DateTime?, String?>((ref, diverId) async {
      if (diverId == null || diverId.isEmpty) return null;
      final repository = ref.watch(diveRepositoryProvider);
      return repository.getNewestDiveDateTime(diverId: diverId);
    });
