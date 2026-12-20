import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/features/media/data/repositories/media_diver_dismissal_repository.dart';
import 'package:submersion/features/media/domain/entities/diver_dismissal.dart';

final mediaDiverDismissalRepositoryProvider =
    Provider<MediaDiverDismissalRepository>(
      (ref) => MediaDiverDismissalRepository(),
    );

/// The found divers not to be asked about on one photo (issue #5887).
/// Ticks on every change to the table, as the people tag chips do.
/// Auto-disposed: one exists per photo shown.
final diverDismissalsProvider = FutureProvider.autoDispose
    .family<List<DiverDismissal>, String>((ref, mediaId) {
      final repository = ref.watch(mediaDiverDismissalRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchChanges());
      return repository.forMedia(mediaId);
    });
