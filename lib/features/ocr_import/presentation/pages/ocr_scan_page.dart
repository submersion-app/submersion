import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/files/image_file_picker.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';
import 'package:submersion/features/demo_mode/presentation/demo_seal_guard.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_prefill.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/ocr_import/domain/services/logbook_parser.dart';
import 'package:submersion/features/ocr_import/domain/services/unit_context.dart';
import 'package:submersion/features/ocr_import/presentation/controllers/scan_flow_controller.dart';
import 'package:submersion/features/ocr_import/presentation/providers/ocr_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Scan a paper logbook page: acquire a photo, run on-device OCR, and
/// open the dive edit form prefilled with whatever was extracted.
class OcrScanPage extends ConsumerStatefulWidget {
  const OcrScanPage({
    super.key,
    @visibleForTesting this.pickImageOverride,
    @visibleForTesting this.forceMobileLayout,
  });

  /// Test seam: replaces the platform image picker. Receives the source
  /// and returns a file path, or null when the user cancels.
  final Future<String?> Function(ImageSource source)? pickImageOverride;

  /// Test seam: forces the mobile (camera, gallery and file browser) or
  /// desktop (file picker only) layout regardless of the host platform.
  final bool? forceMobileLayout;

  @override
  ConsumerState<OcrScanPage> createState() => _OcrScanPageState();
}

final _log = LoggerService.forClass(OcrScanPage);

class _OcrScanPageState extends ConsumerState<OcrScanPage> {
  bool _processing = false;

  bool get _isMobile =>
      widget.forceMobileLayout ??
      (HostPlatform.isAndroid || HostPlatform.isIOS);

  Future<String?> _pick(ImageSource source) async {
    if (widget.pickImageOverride != null) {
      return widget.pickImageOverride!(source);
    }
    if (_isMobile) {
      final file = await ImagePicker().pickImage(source: source);
      return file?.path;
    }
    final result = await FilePicker.pickFile(type: FileType.image);
    return result?.path;
  }

  /// [_pick], with a denied camera (image_picker's camera_access_denied)
  /// explained instead of thrown. A library or file failure gets its own
  /// message: it is not a camera problem.
  Future<String?> _pickOrExplain(ImageSource source) async {
    try {
      return await _pick(source);
    } on PlatformException catch (e, stackTrace) {
      _log.error(
        'Could not pick a logbook photo',
        error: e,
        stackTrace: stackTrace,
      );
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              source == ImageSource.camera
                  ? context.l10n.common_camera_unavailable
                  : context.l10n.common_photo_pickFailed,
            ),
          ),
        );
      }
      return null;
    }
  }

  Future<void> _pickFromCamera() async {
    final path = await _pickOrExplain(ImageSource.camera);
    // The page may have closed while the picker was open.
    if (path != null && mounted) await _process(path);
  }

  Future<void> _pickFromGallery() async {
    final path = await _pickOrExplain(ImageSource.gallery);
    // The page may have closed while the picker was open.
    if (path != null && mounted) await _process(path);
  }

  /// A phone's file browser: its gallery is the system photo picker, which
  /// cannot reach a scan saved to Downloads, Drive or the Files app
  /// (issue #5790).
  Future<void> _pickFromFiles() async {
    // The seal explained, not reported as a picker failure.
    if (!demoSealGuard(context, DemoSealedFeature.mediaImport)) return;
    String? path;
    try {
      // The native recognizer reads no TIFF on Android.
      path = await pickImageFilePath(extensions: kPlatformImageFileExtensions);
    } on Object catch (e, stackTrace) {
      _log.error(
        'Could not pick a logbook file',
        error: e,
        stackTrace: stackTrace,
      );
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(context.l10n.common_photo_pickFailed)),
        );
      }
    }
    // The page may have closed while the file browser was open.
    if (path != null && mounted) await _process(path);
  }

  Future<void> _process(String photoPath) async {
    setState(() => _processing = true);
    try {
      final bytes = await File(photoPath).readAsBytes();
      final sites = await ref.read(sitesProvider.future);
      final settings = ref.read(settingsProvider);
      final locale = WidgetsBinding.instance.platformDispatcher.locale;
      final controller = ScanFlowController(
        engine: ref.read(ocrEngineProvider),
        parser: LogbookParser(),
        existingSites: sites,
        fallbackUnits: UnitDefaults(
          depthFeet: settings.depthUnit == DepthUnit.feet,
          pressurePsi: settings.pressureUnit == PressureUnit.psi,
          tempFahrenheit:
              settings.temperatureUnit == TemperatureUnit.fahrenheit,
          weightLbs: settings.weightUnit == WeightUnit.pounds,
        ),
        preferDayFirst: locale.countryCode != 'US',
      );
      final prefill = await controller.process(bytes, photoPath);
      if (!mounted) return;
      if (_isEmptyBeyondPhoto(prefill)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.ocrImport_scanPage_nothingRead)),
        );
      }
      context.pushReplacement('/dives/new', extra: prefill);
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  bool _isEmptyBeyondPhoto(DivePrefill p) =>
      p.diveNumber == null &&
      p.dateTime == null &&
      p.durationMinutes == null &&
      p.maxDepthMeters == null &&
      p.waterTempCelsius == null &&
      p.airTempCelsius == null &&
      p.rating == null &&
      p.notes == null &&
      p.site == null &&
      p.startPressureBar == null &&
      p.endPressureBar == null &&
      p.o2Percent == null &&
      p.cylinderVolumeLiters == null &&
      p.weightKg == null;

  @override
  Widget build(BuildContext context) {
    final availability = ref.watch(ocrAvailabilityProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.diveLog_listPage_bottomSheet_scanPaperLog),
      ),
      body: Center(
        child: switch ((availability.value ?? true, _processing)) {
          (false, _) => Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              context.l10n.ocrImport_scanPage_engineMissing,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
          (_, true) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(context.l10n.ocrImport_scanPage_processing),
            ],
          ),
          _ => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.document_scanner_outlined,
                size: 64,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 24),
              if (_isMobile) ...[
                FilledButton.icon(
                  onPressed: _pickFromCamera,
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: Text(context.l10n.ocrImport_scanPage_takePhoto),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _pickFromGallery,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: Text(context.l10n.ocrImport_scanPage_pickPhoto),
                ),
                const SizedBox(height: Spacing.s12),
                OutlinedButton.icon(
                  onPressed: _pickFromFiles,
                  icon: const Icon(Icons.folder_open),
                  label: Text(context.l10n.ocrImport_scanPage_pickFile),
                ),
              ] else
                FilledButton.icon(
                  onPressed: _pickFromGallery,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: Text(context.l10n.ocrImport_scanPage_pickPhoto),
                ),
            ],
          ),
        },
      ),
    );
  }
}
