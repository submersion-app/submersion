import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

final _log = LoggerService.forClass(DiveCenterRepository);

/// What a delete of some dive centers leaves behind, for its confirmation.
typedef DiveCenterDeleteUsage = ({int dives, int photos});

/// How many dives a delete of [centerIds] would leave without a center (a
/// center delete keeps them, with the center cleared, issue #1952), and how
/// many photos it unlinks (issue #1744).
///
/// The counts only inform the confirmation, so a failed read opens it
/// without one rather than blocking the delete.
Future<DiveCenterDeleteUsage> readDiveCenterDeleteUsage(
  WidgetRef ref,
  List<String> centerIds,
) async {
  final repository = ref.read(diveCenterRepositoryProvider);
  Future<int> count(String what, Future<int> Function() read) async {
    try {
      return await read();
    } catch (e, stackTrace) {
      _log.warning(
        'Could not count the $what a dive center delete unlinks',
        error: e,
        stackTrace: stackTrace,
      );
      return 0;
    }
  }

  return (
    dives: await count('dives', () => repository.getLinkedDiveCount(centerIds)),
    photos: await count(
      'photos',
      () => repository.getLinkedPhotoCount(centerIds),
    ),
  );
}

/// [body], then a paragraph for each kind of thing [usage] says the delete
/// leaves behind: dives without their center, photos unlinked.
String withDiveCenterDeleteUsage(
  AppLocalizations l10n,
  String body,
  DiveCenterDeleteUsage usage,
) => [
  body,
  if (usage.dives > 0) l10n.diveCenters_dialog_deleteDivesKept(usage.dives),
  if (usage.photos > 0)
    l10n.diveCenters_dialog_deletePhotosUnlinked(usage.photos),
].join('\n\n');
