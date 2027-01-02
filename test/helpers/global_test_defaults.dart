import 'dart:io';

import 'package:google_fonts/google_fonts.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/festive/festive_calendar.dart';
import 'package:submersion/core/services/export/shared/file_export_utils.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/dive_log/data/services/derived_metrics_scheduler.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';
import 'package:submersion/features/species_id/data/engines/onnx/ffmpeg_presence.dart';
import 'package:submersion/features/species_id/data/engines/onnx/onnx_vision_engine.dart';

import 'blocked_network.dart';

/// The state every test file starts from.
///
/// `test/flutter_test_config.dart` applies it once per entrypoint, and a
/// generated bundle applies it again before each file it runs, because the
/// files in a bundle share one isolate (issue #2500). A test that changes one
/// of these calls this in its `tearDown`, so the next test starts from the
/// same place whichever file it is in.
///
/// The data-quality scan scheduler is fire-and-forget: import, save,
/// consolidation and repair flows call `scheduleQualityScan(...)`, which runs
/// a real scan against `DatabaseService.instance.database`. In widget and
/// adapter tests that is unwanted work that can leave pending async
/// operations, so it is off unless a test turns it on. The sensor summary
/// scheduler is off for the same reason.
///
/// `canShareFiles` reads the host platform, and it is false on Linux because
/// share_plus cannot put files on the sheet there. Left alone, every test that
/// runs an export would take the save-dialog fallback on Linux and the share
/// sheet everywhere else. It is pinned to the share sheet, which is what those
/// tests assert against.
///
/// Google Fonts runtime fetching is off. A widget test that renders the app
/// theme would otherwise start a font download that never finishes once the
/// test's fake clock stops, and a later test that waits for pending fonts
/// hangs (issue #2536). The family name is still on every TextStyle.
///
/// Demo mode is off, so no engine method refuses to run (issue #3708).
///
/// View only is off, so the database accepts writes (issue #4165).
///
/// Marine life identification follows the platform again, with no test's
/// override left over.
///
/// ONNX Runtime does not load for a vision engine that does not say how to
/// check for it. `flutter test` builds the library in for a Linux host and
/// not for a Mac, so on Linux every photo a viewer test opened was analysed
/// for real: the labels ring spun while that analysis waited on real IO,
/// and a pumpAndSettle that overlapped it timed out, in CI only.
///
/// No festival is on, whatever date the suite runs on.
///
/// Network access is limited to this machine (test/helpers/blocked_network.dart):
/// a request or socket to any other host fails with the URL or host, the same
/// way in a file run alone and in a bundle.
///
/// `Directory.systemTemp` is a directory of this test process alone
/// (test/helpers/private_system_temp.dart).
void applyGlobalTestDefaults() {
  FestiveCalendar.enabled = false;
  QualityScanScheduler.enabled = false;
  SensorSummaryScheduler.enabled = false;
  DerivedMetricsScheduler.enabled = false;
  debugCanShareFiles = true;
  GoogleFonts.config.allowRuntimeFetching = false;
  DemoModeGate.instance.debugActive = false;
  ViewOnlyMode.instance.debugActive = false;
  HttpOverrides.global = blockedNetworkHttpOverrides;
  IOOverrides.global = blockedNetworkIOOverrides;
  resetMarineLifeIdEnabled();
  resetDiverDetectionEnabled();
  resetLinuxFfmpegFound();
  debugLinuxFfmpegProbeOverride = () async => false;
  OnnxVisionEngine.debugLibraryLoadsOverride = false;
}
