import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/marine_life/data/services/species_cover_adopter.dart';
import 'package:submersion/features/marine_life/presentation/providers/species_gallery_providers.dart';
import 'package:submersion/features/media/data/services/existing_media_matcher.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media/presentation/providers/species_media_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_enqueue_provider.dart';

/// Makes a picture from outside the app a species' cover (issue #5771).
final speciesCoverAdopterProvider = Provider<SpeciesCoverAdopter>(
  (ref) => SpeciesCoverAdopter(
    imports: ref.watch(mediaImportServiceProvider),
    media: ref.watch(mediaRepositoryProvider),
    matcher: ExistingMediaMatcher(DatabaseService.instance.database),
    tagging: ref.watch(speciesTaggingServiceProvider),
    covers: ref.watch(speciesCoverRepositoryProvider),
    enqueueUpload: ref.watch(mediaStoreEnqueueProvider),
  ),
);
