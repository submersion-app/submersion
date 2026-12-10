import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';

/// A browser has no release app on the same disk to keep apart from: each
/// origin already has its own storage. Nothing to install.
Future<DataIsolation?> installDataIsolation() async => null;
