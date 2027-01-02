import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/features/dive_log/data/services/bulk_primary_source_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';

/// Sets the primary data source of several dives at once (issue #6318).
final bulkPrimarySourceServiceProvider = Provider<BulkPrimarySourceService>(
  (ref) => BulkPrimarySourceService(ref.watch(diveRepositoryProvider)),
);
