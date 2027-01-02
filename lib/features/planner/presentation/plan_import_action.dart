import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';
import 'package:submersion/features/demo_mode/presentation/demo_seal_guard.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/planner/data/services/plan_file_importer.dart';
import 'package:submersion/features/planner/presentation/providers/plan_repository_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_store.dart';
import 'package:submersion/l10n/l10n_extension.dart';

import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart'
    show planEngineConfigProvider;

/// Picks and imports a native `.subplan` document from any Saved plans
/// surface. The codec parses the whole document before writing it.
Future<void> pickAndImportSubplan(
  BuildContext context,
  WidgetRef ref, {
  bool closeCurrent = false,
  Uint8List? bytes,
}) async {
  if (!demoSealGuard(context, DemoSealedFeature.fileImport)) return;

  final messenger = ScaffoldMessenger.of(context);
  final l10n = context.l10n;
  final router = GoRouter.of(context);
  final navigator = Navigator.of(context);
  try {
    if (bytes == null) {
      final file = await FilePicker.pickFile(type: FileType.any);
      if (file == null) return;
      // Read through the picker handle: Android SAF and browser-backed
      // picks need not expose a local path.
      bytes = await file.readAsBytes();
    }
    if (!context.mounted) return;
    final planId = await importSubplanBytes(
      bytes: bytes,
      config: ref.read(planEngineConfigProvider),
      diverId: ref.read(currentDiverIdProvider),
      plans: ref.read(divePlanRepositoryProvider),
      series: ref.read(divePlanSeriesRepositoryProvider),
    );
    if (!context.mounted) return;
    if (closeCurrent) navigator.pop();
    router.push('/planning/dive-planner/$planId');
  } on FormatException catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.plannerCanvas_share_importFailed(e.message))),
    );
  } on FileSystemException catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.plannerCanvas_share_importFailed(e.message))),
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text(l10n.plannerCanvas_share_importFailed(e.toString())),
      ),
    );
  }
}
