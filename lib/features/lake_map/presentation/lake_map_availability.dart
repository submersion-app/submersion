import 'package:flutter/foundation.dart' show kIsWeb;

/// The 3D lake map is built behind a compile-time flag while it is new
/// (issue #5327): `flutter run --dart-define=LAKE_MAP=true`.
const lakeMapFlag = bool.fromEnvironment('LAKE_MAP');

/// Whether this build offers the 3D lake map at all. Never on the web: the
/// lake pack's release assets send no CORS headers. A native device without
/// Flutter GPU is told so by the page itself, when the renderer fails to
/// start.
bool get lakeMapOffered => lakeMapFlag && !kIsWeb;
