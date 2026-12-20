import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:submersion/core/providers/provider.dart';

/// The 3D lake map is built behind a compile-time flag while it is new
/// (issue #5327): `flutter run --dart-define=LAKE_MAP=true`.
const lakeMapFlag = bool.fromEnvironment('LAKE_MAP');

/// Whether this build offers the 3D lake map at all. Never on the web: the
/// lake pack's release assets send no CORS headers. A native device without
/// Flutter GPU is told so by the page itself, when the renderer fails to
/// start.
bool get lakeMapOffered => lakeMapFlag && !kIsWeb;

/// [lakeMapOffered] for widgets that decide on it at runtime, so a test can
/// switch the lake map on without the compile-time flag.
final lakeMapOfferedProvider = Provider<bool>((ref) => lakeMapOffered);

/// Set once a lake view found that this device cannot draw it (no Flutter
/// GPU): from then on every view that would use the lake renderer keeps its
/// own, for the rest of the session.
final lakeRendererUnsupportedProvider = StateProvider<bool>((ref) => false);

/// Set when a lake view could load no terrain of the water with this id
/// (its tiles out of reach): a view with terrain of its own, the site's
/// seascape, shows that instead. Kept only while a view watches it, so the
/// lake is tried again the next time one opens.
final lakeTerrainUnavailableProvider = StateProvider.autoDispose
    .family<bool, String>((ref, waterId) => false);
