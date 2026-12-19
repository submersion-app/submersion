import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/features/media/data/repositories/media_diver_dismissal_repository.dart';
import 'package:submersion/features/media/domain/entities/diver_dismissal.dart';

final mediaDiverDismissalRepositoryProvider =
    Provider<MediaDiverDismissalRepository>(
      (ref) => MediaDiverDismissalRepository(),
    );

/// The found divers not to be asked about on one photo (issue #5887), as
/// they change. Auto-disposed: one exists per photo shown.
final diverDismissalsProvider = StreamProvider.autoDispose
    .family<List<DiverDismissal>, String>(
      (ref, mediaId) =>
          ref.watch(mediaDiverDismissalRepositoryProvider).watch(mediaId),
    );
