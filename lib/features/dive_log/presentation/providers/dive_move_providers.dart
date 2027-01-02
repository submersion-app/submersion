import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/services/dive_move_service.dart';

final diveMoveServiceProvider = Provider<DiveMoveService>(
  (ref) => DiveMoveService(),
);
