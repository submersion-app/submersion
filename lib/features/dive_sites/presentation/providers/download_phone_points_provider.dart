import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

/// Phone positions that stood for dives a download wrote but no own site lay
/// close to, by dive id (issue #5967). Held for the app session only and
/// never written to the dive: the summary's site review reads them to
/// suggest catalogue sites around those dives.
final downloadPhonePointsProvider = StateProvider<Map<String, GeoPoint>>(
  (ref) => const {},
);
